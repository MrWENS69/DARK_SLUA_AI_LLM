local handler = LLTimers:once(2.0, function(scheduled_time)
    ll.Say(0, "This fires once after 2 seconds")
end)
