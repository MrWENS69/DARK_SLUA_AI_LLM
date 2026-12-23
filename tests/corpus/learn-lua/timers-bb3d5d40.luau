-- ✗ Can't stop this timer later
LLTimers:every(1.0, function()
    ll.Say(0, "Tick")
end)

-- ✓ Store the handler
local handler = LLTimers:every(1.0, function()
    ll.Say(0, "Tick")
end)
