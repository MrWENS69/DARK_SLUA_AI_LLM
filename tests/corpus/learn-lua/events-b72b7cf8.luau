-- This will only respond to the first touch
LLEvents:once("touch_start", function(detected: {DetectedEvent})
    ll.Say(0, "First touch detected!")
end)
