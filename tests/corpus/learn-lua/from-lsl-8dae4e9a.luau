local isOpen: boolean = false
local closedPos: vector = ll.GetPos()
local openPos: vector = closedPos + vector(0, 0, 2)

LLEvents:on("touch_start", function(events: {DetectedEvent})
    if isOpen then
        ll.SetPos(closedPos)
        isOpen = false
    else
        ll.SetPos(openPos)
        isOpen = true
    end
end)
