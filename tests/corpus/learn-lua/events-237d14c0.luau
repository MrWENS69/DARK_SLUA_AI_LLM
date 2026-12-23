-- First handler
LLEvents:on("touch_start", function(detected: {DetectedEvent})
    ll.Say(0, "Handler 1")
end)

-- Second handler
LLEvents:on("touch_start", function(detected: {DetectedEvent})
    ll.Say(0, "Handler 2")
end)

-- Third handler
LLEvents:on("touch_start", function(detected: {DetectedEvent})
    ll.Say(0, "Handler 3")
end)

-- When touched, you'll see:
-- "Handler 1"
-- "Handler 2"
-- "Handler 3"
