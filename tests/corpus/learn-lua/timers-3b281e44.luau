LLTimers:every(1.0, function(scheduled_time, interval)
    local current_time = os.clock()
    local delay = current_time - scheduled_time

    ll.Say(0, "Scheduled: " .. scheduled_time)
    ll.Say(0, "Interval: " .. interval)
    ll.Say(0, "Actual delay: " .. delay)
end)
