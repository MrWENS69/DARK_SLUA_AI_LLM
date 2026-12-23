LLEvents:on("touch_start", function(events: {DetectedEvent})
    ll.Say(0, `Touched by {events[1]:getName()}`)
end)
