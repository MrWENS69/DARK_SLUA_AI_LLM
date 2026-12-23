--!strict
-- A door that opens when a member of its group, or its owner, touches it, and closes by itself.
-- Put the script in the door prim of a linked object; the door turns around its own Z axis.

local OPEN_ANGLE = 90 -- degrees
local CLOSE_AFTER = 10 -- seconds, 0 to leave it open

local closedRotation: quaternion = ll.GetLocalRot()
local isOpen = false
local setOpen: (open: boolean) -> ()

local function closeLater()
    setOpen(false)
end

setOpen = function(open: boolean)
    if open == isOpen then
        return
    end
    isOpen = open
    local turn = ll.Euler2Rot(vector(0, 0, math.rad(OPEN_ANGLE)))
    ll.SetLocalRot(if open then turn * closedRotation else closedRotation)
    LLTimers:off(closeLater) -- does nothing when no closing is pending
    if open and CLOSE_AFTER > 0 then
        LLTimers:once(CLOSE_AFTER, closeLater)
    end
end

LLEvents:on("touch_start", function(events: { DetectedEvent })
    for _, event in events do
        -- a handler receives the touches themselves: ask each one who it is
        if event:getKey() == ll.GetOwner() or event:getGroup() then
            setOpen(not isOpen)
            return
        end
    end
    ll.RegionSayTo(events[1]:getKey(), PUBLIC_CHANNEL, "This door is for group members.")
end)
