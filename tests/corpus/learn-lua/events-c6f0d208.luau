local handler2

local handler1 = LLEvents:on("touch_start", function(detected: {DetectedEvent})
    ll.Say(0, "Handler 1 - removing handler 2")
    LLEvents:off("touch_start", handler2)
end)

handler2 = LLEvents:on("touch_start", function(detected: {DetectedEvent})
    ll.Say(0, "Handler 2 - might not run if handler 1 removes me")
end)
