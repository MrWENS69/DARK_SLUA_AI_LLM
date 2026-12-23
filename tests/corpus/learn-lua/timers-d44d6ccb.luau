local handler

handler = LLTimers:every(1.0, function()
    ll.Say(0, "Firing once, then stopping")
    LLTimers:off(handler)
end)
