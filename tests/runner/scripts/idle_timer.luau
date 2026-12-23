-- A ported script: a handler for the timer event, and no timer until it is touched.
LLEvents:on("timer", function()
    print(`timer at {ll.GetTime()}`)
    llcompat.SetTimerEvent(0)
end)

LLEvents:on("touch_start", function(events)
    llcompat.SetTimerEvent(2.5)
end)
