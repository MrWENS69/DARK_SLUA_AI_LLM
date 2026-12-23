-- Keeps the names of the last 10 visitors who touched the prim. When the
-- owner touches it, it says how much memory it uses and its limit.

local guests = {}

LLEvents:on("touch_start", function(events)
    local event = events[1]
    if event:getKey() == ll.GetOwner() then
        ll.OwnerSay(`{ll.GetUsedMemory()} of {ll.GetMemoryLimit()}`)
        return
    end
    local name = event:getName()
    if not table.find(guests, name) then
        table.insert(guests, name)
        if #guests > 10 then
            table.remove(guests, 1)
        end
    end
end)
