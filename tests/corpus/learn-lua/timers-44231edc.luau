-- ✗ Excessive processing for most use cases
LLTimers:every(0.01, function()
    -- This fires 100 times per second!
end)

-- ✓ Use reasonable intervals
LLTimers:every(0.1, function()
    -- 10 times per second is usually enough
end)
