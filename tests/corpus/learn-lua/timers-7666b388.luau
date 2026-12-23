-- Fast update for smooth animations
LLTimers:every(0.05, function()
    -- Update animation frame
end)

-- Medium update for game logic
LLTimers:every(0.5, function()
    -- Check game state
end)

-- Slow update for housekeeping
LLTimers:every(5.0, function()
    -- Clean up old data
end)

-- One-time delayed action
LLTimers:once(10.0, function()
    -- Do something after 10 seconds
end)
