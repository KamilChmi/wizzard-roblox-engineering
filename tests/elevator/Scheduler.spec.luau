--!strict
local Scheduler = require("../../src/elevator/Scheduler")
type SchedulerAPI = Scheduler.Scheduler
type Trip = Scheduler.Trip

local passed, failed = 0, 0
local function test(name: string, run: () -> ())
    local ok, err = pcall(function(): boolean
        run()
        return true
    end)
    if ok then
        passed += 1
        print("PASS " .. name)
    else
        failed += 1
        print("FAIL " .. name .. ": " .. tostring(err))
    end
end

local function eq(actual: any, expected: any)
    assert(actual == expected, "expected " .. tostring(expected) .. ", got " .. tostring(actual))
end

local function take(q: SchedulerAPI, floor: number, priority: boolean?): Trip
    local trip, status = q:dispatch()
    eq(status, "dispatched")
    local handle = assert(trip)
    eq(handle.floor, floor)
    if priority ~= nil then eq(handle.priority, priority) end
    return handle
end

local function arrive(q: SchedulerAPI, floor: number, priority: boolean?)
    local t = take(q, floor, priority)
    local ok, status = q:complete(t, floor)
    eq(ok, true)
    eq(status, "completed")
end

local function lanes(q: SchedulerAPI, priority: string, normal: string)
    local s = q:snapshot()
    eq(table.concat(s.priority, ","), priority)
    eq(table.concat(s.normal, ","), normal)
end

test("constructor rejects invalid bounds", function()
    local values: { unknown } = {0, -4, 1.5, "4", false, math.huge, 0/0, 9007199254740992, {}}
    for _, value in values do
        eq(pcall(Scheduler.new, value), false)
        eq(pcall(Scheduler.new, 4, value), false)
    end
    eq(pcall(Scheduler.new, nil), false)
    eq(Scheduler.new(4):snapshot().maxOutstanding, 64)
end)

test("empty dispatch and completion are safe", function()
    local q = Scheduler.new(6)
    local t, status = q:dispatch()
    eq(t, nil)
    eq(status, "empty")
    local done, completion = q:complete(nil, 1)
    eq(done, false)
    eq(completion, "no_active")
    local recover, recovery = q:recover(nil, "retry")
    eq(recover, false)
    eq(recovery, "no_active")
    lanes(q, "", "")
end)

test("normal destinations are FIFO rather than sorted by floor", function()
    local q = Scheduler.new(8)
    for _, floor in {8, 2, 4, 1} do assert(q:request(floor)) end
    for _, floor in {8, 2, 4, 1} do arrive(q, floor, false) end
    eq(q:dispatch(), nil)
end)

test("priority runs first with stable FIFO order per lane", function()
    local q = Scheduler.new(8)
    assert(q:request(4))
    assert(q:request(8, true))
    assert(q:request(1, true))
    assert(q:request(2, false))
    lanes(q, "8,1", "4,2")
    arrive(q, 8, true)
    arrive(q, 1, true)
    arrive(q, 4, false)
    arrive(q, 2, false)
end)

test("promotion moves one normal request to the priority tail", function()
    local q = Scheduler.new(6)
    assert(q:request(3))
    assert(q:request(4))
    assert(q:request(1))
    assert(q:request(2, true))
    local ok, status = q:request(4, true)
    eq(ok, true)
    eq(status, "promoted")
    lanes(q, "2,4", "3,1")
    for _, floor in {2, 4, 3, 1} do arrive(q, floor) end
end)

test("duplicates do not reorder either lane", function()
    local q = Scheduler.new(7)
    assert(q:request(2))
    assert(q:request(5, true))
    assert(q:request(7, true))
    for _, floor in {2, 5, 7} do
        local ok, status = q:request(floor)
        eq(ok, false)
        eq(status, "already_queued")
    end
    local ok, status = q:request(7, true)
    eq(ok, false)
    eq(status, "already_queued")
    lanes(q, "5,7", "2")
end)

test("in-flight destination cannot be queued or preempted", function()
    local q = Scheduler.new(8)
    assert(q:request(3))
    local t = take(q, 3)
    assert(q:request(5, true))
    local ok, status = q:request(3, true)
    eq(ok, false)
    eq(status, "already_active")
    local busyTrip, busyStatus = q:dispatch()
    eq(busyTrip, nil)
    eq(busyStatus, "busy")
    eq(q:snapshot().active, t)
    assert(q:complete(t, 3))
    arrive(q, 5, true)
end)

test("invalid requests are rejected without changing the state", function()
    local q = Scheduler.new(5)
    assert(q:request(2))
    local active = take(q, 2)
    assert(q:request(5))
    local floors: { unknown } = {0, -1, 6, 1.25, "2", true, {}, math.huge, -math.huge, 0/0}
    for _, floor in floors do
        local ok, status = q:request(floor)
        eq(ok, false)
        eq(status, "invalid_floor")
    end
    local okNil, statusNil = q:request(nil)
    eq(okNil, false)
    eq(statusNil, "invalid_floor")
    local priorities: { unknown } = {0, 1, {}, "yes"}
    for _, priority in priorities do
        local ok, status = q:request(4, priority)
        eq(ok, false)
        eq(status, "invalid_priority")
    end
    eq(q:snapshot().active, active)
    lanes(q, "", "5")
end)

test("the first and highest safe floors are accepted without a dense map", function()
    local max = 9007199254740991
    local q = Scheduler.new(max, 2)
    assert(q:request(1))
    assert(q:request(max))
    arrive(q, 1)
    arrive(q, max)
    local ok, errorCode = q:request(max + 1)
    eq(ok, false)
    eq(errorCode, "invalid_floor")
end)

test("wrong or invalid arrival preserves the active trip", function()
    local q = Scheduler.new(8)
    assert(q:request(4))
    local t = take(q, 4)
    local ok, status = q:complete(t, 5)
    eq(ok, false)
    eq(status, "wrong_floor")
    local invalid, invalidStatus = q:complete(t, "4")
    eq(invalid, false)
    eq(invalidStatus, "invalid_floor")
    eq(q:snapshot().active, t)
    assert(q:complete(t, 4))
end)

test("repeated floors use separate trips and reject stale handles", function()
    local q = Scheduler.new(6)
    assert(q:request(5))
    local first = take(q, 5)
    assert(q:complete(first, 5))
    assert(q:request(5))
    local second = take(q, 5)
    eq(second.id, first.id + 1)
    local ok, status = q:complete(first, 5)
    eq(ok, false)
    eq(status, "stale_trip")
    eq(q:snapshot().active, second)
    assert(q:complete(second, 5))
end)

test("copied and foreign handles cannot confirm arrival", function()
    local a, b = Scheduler.new(3), Scheduler.new(3)
    assert(a:request(2))
    assert(b:request(2))
    local ta, tb = take(a, 2), take(b, 2)
    eq(ta.id, tb.id)
    local foreign, foreignStatus = b:complete(ta, 2)
    eq(foreign, false)
    eq(foreignStatus, "stale_trip")
    local copy, copyStatus = b:complete(table.clone(tb), 2)
    eq(copy, false)
    eq(copyStatus, "stale_trip")
    assert(a:complete(ta, 2))
    assert(b:complete(tb, 2))
end)

test("reset clears all work and invalidates outstanding callbacks", function()
    local q = Scheduler.new(7)
    assert(q:request(4))
    local before = take(q, 4)
    assert(q:request(5, true))
    assert(q:request(7))
    q:reset()
    q:reset()
    lanes(q, "", "")
    eq(q:snapshot().active, nil)
    assert(q:request(4, true))
    local after = take(q, 4, true)
    eq(after.id, before.id + 1)
    local ok, status = q:complete(before, 4)
    eq(ok, false)
    eq(status, "stale_trip")
    assert(q:complete(after, 4))
end)

test("normal retry retains the normal head but does not bypass priority", function()
    local q = Scheduler.new(5, 3)
    assert(q:request(2))
    local old = take(q, 2)
    assert(q:request(5))
    assert(q:request(4, true))
    local ok, status = q:recover(old, "retry")
    eq(ok, true)
    eq(status, "retried")
    lanes(q, "4", "2,5")
    arrive(q, 4, true)
    local nextTrip = take(q, 2, false)
    assert(nextTrip.id > old.id)
    local stale, staleStatus = q:recover(old, "drop")
    eq(stale, false)
    eq(staleStatus, "stale_trip")
    assert(q:complete(nextTrip, 2))
    arrive(q, 5, false)
end)

test("priority retry retains the priority head, then resumes FIFO", function()
    local q = Scheduler.new(5)
    assert(q:request(1, true))
    local old = take(q, 1, true)
    assert(q:request(5, true))
    assert(q:request(2, true))
    assert(q:recover(old, "retry"))
    lanes(q, "1,5,2", "")
    for _, floor in {1, 5, 2} do arrive(q, floor, true) end
end)

test("invalid recovery leaves work intact; drop removes only the active trip", function()
    local q = Scheduler.new(4)
    assert(q:request(1))
    local t = take(q, 1)
    assert(q:request(3))
    local bad, badStatus = q:recover(t, "rety")
    eq(bad, false)
    eq(badStatus, "invalid_mode")
    eq(q:snapshot().active, t)
    local ok, status = q:recover(t, "drop")
    eq(ok, true)
    eq(status, "dropped")
    assert(q:request(1))
    arrive(q, 3)
    arrive(q, 1)
end)

test("capacity bounds waiting and active work; promotion does not consume space", function()
    local q = Scheduler.new(7, 3)
    assert(q:request(1))
    local active = take(q, 1)
    assert(q:request(2))
    assert(q:request(3))
    local ok, status = q:request(4, true)
    eq(ok, false)
    eq(status, "queue_full")
    assert(q:request(3, true))
    lanes(q, "3", "2")
    assert(q:recover(active, "retry"))
    lanes(q, "3", "1,2")
    arrive(q, 3, true)
    assert(q:request(4))
    for _, floor in {1, 2, 4} do arrive(q, floor) end
end)

test("one floor and one outstanding slot can retry and cycle", function()
    local q = Scheduler.new(1, 1)
    for _ = 1, 100 do
        assert(q:request(1))
        local t = take(q, 1)
        assert(q:recover(t, "retry"))
        arrive(q, 1)
    end
    eq(q:dispatch(), nil)
end)

test("detached snapshots and immutable trips protect scheduler state", function()
    local q = Scheduler.new(3)
    assert(q:request(3, true))
    assert(q:request(2))
    local s = q:snapshot()
    s.priority[1] = 100
    table.clear(s.normal)
    lanes(q, "3", "2")
    local t = take(q, 3)
    local function mutate() t.floor = 1 end
    eq(pcall(mutate), false)
    q:snapshot().active = nil
    eq(q:snapshot().active, t)
    assert(q:complete(t, 3))
end)

test("mixed 2048-floor stress preserves priority and normal insertion order", function()
    local count = 2048
    local q = Scheduler.new(count, count)
    for floor = count, 1, -1 do
        assert(q:request(floor, floor % 2 == 0))
    end
    for floor = count, 2, -2 do arrive(q, floor, true) end
    for floor = count - 1, 1, -2 do arrive(q, floor, false) end
    eq(q:dispatch(), nil)
end)

test("seeded model comparison over 5000 mixed operations", function()
    local floors, capacity = 27, 11
    local q = Scheduler.new(floors, capacity)
    local pending: { { floor: number, priority: boolean } } = {}
    local inFlight: Trip? = nil
    local stale: Trip? = nil
    local lastId = 0
    local seed = 12057
    local function rand(limit: number): number
        seed = (48271 * seed) % 2147483647
        return seed % limit + 1
    end
    local function place(floor: number, priority: boolean, frontOfLane: boolean)
        local index = #pending + 1
        for i, v in pending do
            if (priority and not v.priority) or (frontOfLane and priority == v.priority) then
                index = i
                break
            end
        end
        table.insert(pending, index, { floor = floor, priority = priority })
    end
    for _ = 1, 5000 do
        local operation = rand(100)
        if operation <= 52 then
            local floor = rand(floors + 2) - 1
            local priority = rand(3) == 1
            local ok, status = q:request(floor, priority)
            if floor < 1 or floor > floors then
                eq(ok, false)
                eq(status, "invalid_floor")
            elseif inFlight and inFlight.floor == floor then
                eq(ok, false)
                eq(status, "already_active")
            else
                local found = 0
                for i, v in pending do
                    if v.floor == floor then
                        found = i
                        break
                    end
                end
                if found > 0 then
                    if priority and not pending[found].priority then
                        table.remove(pending, found)
                        place(floor, true, false)
                        eq(ok, true)
                        eq(status, "promoted")
                    else
                        eq(ok, false)
                        eq(status, "already_queued")
                    end
                elseif #pending + (if inFlight then 1 else 0) >= capacity then
                    eq(ok, false)
                    eq(status, "queue_full")
                else
                    place(floor, priority, false)
                    eq(ok, true)
                    eq(status, "queued")
                end
            end
        elseif operation <= 72 then
            local trip, status = q:dispatch()
            if inFlight then
                eq(trip, nil)
                eq(status, "busy")
            elseif #pending == 0 then
                eq(trip, nil)
                eq(status, "empty")
            else
                local want = assert(table.remove(pending, 1))
                local got = assert(trip)
                lastId += 1
                eq(status, "dispatched")
                eq(got.floor, want.floor)
                eq(got.priority, want.priority)
                eq(got.id, lastId)
                inFlight = got
            end
        elseif operation <= 84 and inFlight then
            assert(q:complete(inFlight, inFlight.floor))
            stale, inFlight = inFlight, nil
        elseif operation <= 95 and inFlight then
            local retry = rand(2) == 1
            assert(q:recover(inFlight, if retry then "retry" else "drop"))
            if retry then place(inFlight.floor, inFlight.priority, true) end
            stale, inFlight = inFlight, nil
        elseif operation == 100 then
            q:reset()
            table.clear(pending)
            stale, inFlight = inFlight or stale, nil
        end
        if stale and inFlight then
            local done, reason = q:complete(stale, inFlight.floor)
            eq(done, false)
            eq(reason, "stale_trip")
        end
        local s = q:snapshot()
        eq(s.active, inFlight)
        eq(#s.priority + #s.normal, #pending)
        for i, want in pending do
            local floor = if i <= #s.priority then s.priority[i] else s.normal[i - #s.priority]
            eq(floor, want.floor)
            eq(i <= #s.priority, want.priority)
        end
    end
end)

print(string.format("%d passed; %d failed", passed, failed))
assert(failed == 0, "elevator scheduler regression")
