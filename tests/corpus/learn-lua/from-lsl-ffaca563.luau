LLEvents:on("touch_start", function(events: {DetectedEvent})
    ll.Say(0, "Touched!")
end)

LLEvents:on("collision_start", function(events: {DetectedEvent})
    ll.Say(0, "Collision!")
end)
