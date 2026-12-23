LLEvents:on("collision_start", function(detected: {DetectedEvent})
    ll.Say(0, `Collision with {detected[1]:getName()}`)
end)

LLEvents:on("collision", function(detected: {DetectedEvent})
    ll.Say(0, "Colliding...")
end)

LLEvents:on("collision_end", function(detected: {DetectedEvent})
    ll.Say(0, "Collision ended")
end)
