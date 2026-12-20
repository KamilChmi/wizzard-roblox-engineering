--!strict
local Scheduler = require("../src/elevator/Scheduler")
local queue = Scheduler.new(6)

assert(queue:request(4))
assert(queue:request(2))
assert(queue:request(6, true))

local interrupted = assert(queue:dispatch())
print(string.format("Dispatch %d -> floor %d", interrupted.id, interrupted.floor))
assert(queue:recover(interrupted, "retry"))

while true do
    local trip = queue:dispatch()
    if trip == nil then
        break
    end
    -- An integration would supply an observed arrival, not the requested floor.
    local simulatedArrival = trip.floor
    assert(queue:complete(trip, simulatedArrival))
    print(string.format("Arrived at floor %d (dispatch %d)", simulatedArrival, trip.id))
end
