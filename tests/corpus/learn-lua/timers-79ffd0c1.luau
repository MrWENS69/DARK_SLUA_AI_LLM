-- If this timer is delayed by 10 seconds, it won't fire 100 times rapidly
-- Instead, it fires once and resumes normal scheduling
LLTimers:every(0.1, function()
    ll.Say(0, "Protected from catch-up spam")
end)
