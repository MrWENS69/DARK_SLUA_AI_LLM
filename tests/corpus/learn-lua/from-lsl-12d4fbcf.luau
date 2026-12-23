local counter: number = 0

LLTimers:every(1.0, function()
    counter += 1
    ll.Say(0, `Count: {counter}`)
end)
