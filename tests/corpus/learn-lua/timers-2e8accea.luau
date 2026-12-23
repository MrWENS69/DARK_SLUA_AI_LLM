-- In Lua, these all run independently
LLTimers:every(1.0, function() ll.Say(0, "Timer 1") end)
LLTimers:every(2.0, function() ll.Say(0, "Timer 2") end)
LLTimers:every(5.0, function() ll.Say(0, "Timer 3") end)
