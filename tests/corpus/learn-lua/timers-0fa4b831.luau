local timer1, timer2

timer1 = LLTimers:every(1.0, function()
    ll.Say(0, "Timer 1 stopping timer 2")
    LLTimers:off(timer2)
end)

timer2 = LLTimers:every(0.5, function()
    ll.Say(0, "Timer 2 tick")
end)
