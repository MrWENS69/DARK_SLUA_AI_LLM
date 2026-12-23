-- Counts the hours, and one odd moment.
local hours = 0
LLTimers:every(3600, function()
    hours += 1
end)
LLTimers:once(0.125, function()
    print(`once at {ll.GetTime()}`)
end)

LLEvents:on("touch_start", function(events)
    print(`{hours} hours`)
end)
