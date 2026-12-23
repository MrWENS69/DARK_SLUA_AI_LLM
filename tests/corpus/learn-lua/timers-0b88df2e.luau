local handler = LLTimers:every(1.0, function()
    ll.Say(0, "Tick")
end)

-- Later, stop the timer
local success = LLTimers:off(handler)
