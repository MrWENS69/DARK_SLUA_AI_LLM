LLEvents:on("touch_start", function(detected: {DetectedEvent})
    ll.Say(0, `Touch started by {detected[1]:getName()}`)
end)

LLEvents:on("touch", function(detected: {DetectedEvent})
    ll.Say(0, "Touching...")
end)

LLEvents:on("touch_end", function(detected: {DetectedEvent})
    ll.Say(0, "Touch ended")
end)
