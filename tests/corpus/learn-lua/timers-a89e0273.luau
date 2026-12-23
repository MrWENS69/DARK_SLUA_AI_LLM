-- ✗ Creates new timer on each touch, never cleans up old ones
LLEvents:on("touch_start", function(detected)
    LLTimers:every(1.0, function()
        ll.Say(0, "Timer tick")
    end)
end)

-- ✓ Manage timer lifecycle properly
local handler

LLEvents:on("touch_start", function(detected)
    if handler then
        LLTimers:off(handler)
    end
    handler = LLTimers:every(1.0, function()
        ll.Say(0, "Timer tick")
    end)
end)
