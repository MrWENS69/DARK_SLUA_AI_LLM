local health = 100

LLTimers:every(1.0, function(scheduled_time, interval)
    health = health - 1

    if health <= 0 then
        ll.Say(0, "Health depleted!")
        -- Timer continues running
    end

    if health % 10 == 0 then
        ll.Say(0, "Health: " .. health)
    end
end)
