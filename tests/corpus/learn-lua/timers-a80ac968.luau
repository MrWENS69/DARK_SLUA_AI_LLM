local handler = LLTimers:every(0.1, function(scheduled_time, interval)
    ll.Say(0, "Timer fires every 0.1 seconds")
end)
