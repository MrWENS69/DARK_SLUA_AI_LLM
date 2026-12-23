local count = 10

local countdown = LLTimers:every(1.0, function()
    ll.Say(0, tostring(count))
    count = count - 1

    if count <= 0 then
        ll.Say(0, "Blast off!")
        LLTimers:off(countdown)
    end
end)
