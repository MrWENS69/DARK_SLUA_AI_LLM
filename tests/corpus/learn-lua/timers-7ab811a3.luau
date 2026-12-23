local timers = {}

function startTimer(name, interval, callback)
    -- Stop existing timer with this name
    if timers[name] then
        LLTimers:off(timers[name])
    end

    -- Create and store new timer
    timers[name] = LLTimers:every(interval, callback)
end

function stopTimer(name)
    if timers[name] then
        LLTimers:off(timers[name])
        timers[name] = nil
    end
end

function stopAllTimers()
    for name, handler in pairs(timers) do
        LLTimers:off(handler)
    end
    timers = {}
end

-- Usage
startTimer("health", 1.0, function()
    ll.Say(0, "Health tick")
end)

startTimer("animation", 0.05, function()
    -- Update animation
end)

-- Later
stopTimer("health")
stopAllTimers()
