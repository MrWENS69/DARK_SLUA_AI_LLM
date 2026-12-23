function delayedSay(message, delay)
    LLTimers:once(delay, function()
        ll.Say(0, message)
    end)
end

delayedSay("Hello in 2 seconds", 2.0)
delayedSay("Hello in 5 seconds", 5.0)
