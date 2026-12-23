-- Register a touch_start event handler
LLEvents:on("touch_start", function(detected: {DetectedEvent})
    ll.Say(0, `Touched by {detected[1]:getName()}`)
end)
