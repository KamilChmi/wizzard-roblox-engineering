--!strict
-- Standalone scheduling demonstration with synthetic floors and no engine dependencies.

export type Trip = { id: number, floor: number, priority: boolean }
export type Snapshot = {
    floorCount: number,
    maxOutstanding: number,
    priority: { number },
    normal: { number },
    active: Trip?,
}
export type RequestStatus = "queued" | "promoted" | "invalid_floor" | "invalid_priority"
    | "already_active" | "already_queued" | "queue_full"
export type DispatchStatus = "dispatched" | "busy" | "empty" | "trip_limit"
export type CompleteStatus = "completed" | "no_active" | "stale_trip" | "invalid_floor" | "wrong_floor"
export type RecoveryStatus = "retried" | "dropped" | "no_active" | "stale_trip" | "invalid_mode"
export type Scheduler = {
    request: (self: Scheduler, floor: unknown, priority: unknown?) -> (boolean, RequestStatus),
    dispatch: (self: Scheduler) -> (Trip?, DispatchStatus),
    complete: (self: Scheduler, trip: unknown, observedFloor: unknown) -> (boolean, CompleteStatus),
    recover: (self: Scheduler, trip: unknown, mode: unknown) -> (boolean, RecoveryStatus),
    reset: (self: Scheduler) -> (),
    snapshot: (self: Scheduler) -> Snapshot,
}

type Lane = "priority" | "normal"
local MAX_SAFE_INTEGER = 9007199254740991
local DEFAULT_CAPACITY = 64

local function validInteger(value: unknown, ceiling: number): number?
    if type(value) == "number" and value >= 1 and value <= ceiling and value % 1 == 0 then
        return value
    end
    return nil
end

local function new(floorCount: unknown, maxOutstanding: unknown?): Scheduler
    local floors = assert(validInteger(floorCount, MAX_SAFE_INTEGER), "floorCount must be a positive safe integer")
    local capacity = if maxOutstanding == nil then DEFAULT_CAPACITY
        else assert(validInteger(maxOutstanding, MAX_SAFE_INTEGER), "maxOutstanding must be a positive safe integer")
    local priorityQueue: { number } = {}
    local normalQueue: { number } = {}
    local queued: { [number]: Lane } = {}
    local active: Trip? = nil
    local lastId = 0

    local function request(_: Scheduler, requestedFloor: unknown, priority: unknown?): (boolean, RequestStatus)
        local floor = validInteger(requestedFloor, floors)
        if floor == nil then
            return false, "invalid_floor"
        end
        if priority ~= nil and type(priority) ~= "boolean" then
            return false, "invalid_priority"
        end
        if active and active.floor == floor then
            return false, "already_active"
        end
        local lane = queued[floor]
        if lane == "normal" and priority == true then
            local index = assert(table.find(normalQueue, floor), "normal queue index invariant")
            table.remove(normalQueue, index)
            table.insert(priorityQueue, floor)
            queued[floor] = "priority"
            return true, "promoted"
        end
        if lane ~= nil then
            return false, "already_queued"
        end
        local activeCount = if active == nil then 0 else 1
        if #priorityQueue + #normalQueue + activeCount >= capacity then
            return false, "queue_full"
        end
        if priority == true then
            table.insert(priorityQueue, floor)
            queued[floor] = "priority"
        else
            table.insert(normalQueue, floor)
            queued[floor] = "normal"
        end
        return true, "queued"
    end

    local function dispatch(_: Scheduler): (Trip?, DispatchStatus)
        if active ~= nil then
            return nil, "busy"
        end
        local priority = #priorityQueue > 0
        local queue = if priority then priorityQueue else normalQueue
        local floor = queue[1]
        if floor == nil then
            return nil, "empty"
        end
        if lastId >= MAX_SAFE_INTEGER then
            return nil, "trip_limit"
        end
        table.remove(queue, 1)
        queued[floor] = nil
        lastId += 1
        local trip: Trip = table.freeze({ id = lastId, floor = floor, priority = priority })
        active = trip
        return trip, "dispatched"
    end

    local function complete(_: Scheduler, trip: unknown, observedFloor: unknown): (boolean, CompleteStatus)
        local current = active
        if current == nil then
            return false, "no_active"
        end
        if trip ~= current then
            return false, "stale_trip"
        end
        local floor = validInteger(observedFloor, floors)
        if floor == nil then
            return false, "invalid_floor"
        end
        if floor ~= current.floor then
            return false, "wrong_floor"
        end
        active = nil
        return true, "completed"
    end

    local function recover(_: Scheduler, trip: unknown, mode: unknown): (boolean, RecoveryStatus)
        local current = active
        if current == nil then
            return false, "no_active"
        end
        if trip ~= current then
            return false, "stale_trip"
        end
        if mode == "retry" then
            if current.priority then
                table.insert(priorityQueue, 1, current.floor)
                queued[current.floor] = "priority"
            else
                table.insert(normalQueue, 1, current.floor)
                queued[current.floor] = "normal"
            end
            active = nil
            return true, "retried"
        end
        if mode == "drop" then
            active = nil
            return true, "dropped"
        end
        return false, "invalid_mode"
    end

    local function reset(_: Scheduler)
        table.clear(priorityQueue)
        table.clear(normalQueue)
        table.clear(queued)
        active = nil
        -- Keep lastId so recorded dispatches remain distinguishable after a reset.
    end

    local function snapshot(_: Scheduler): Snapshot
        return {
            floorCount = floors,
            maxOutstanding = capacity,
            priority = table.clone(priorityQueue),
            normal = table.clone(normalQueue),
            active = active,
        }
    end

    return table.freeze({
        request = request,
        dispatch = dispatch,
        complete = complete,
        recover = recover,
        reset = reset,
        snapshot = snapshot,
    })
end

return table.freeze({ new = new })
