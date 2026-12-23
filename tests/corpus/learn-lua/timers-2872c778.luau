local debounceTimer

function onActivity()
    -- Cancel pending timer
    if debounceTimer then
        LLTimers:off(debounceTimer)
    end

    -- Schedule new action
    debounceTimer = LLTimers:once(2.0, function()
        ll.Say(0, "Activity stopped for 2 seconds")
        debounceTimer = nil
    end)
end

-- Call this whenever activity occurs
LLEvents:on("touch_start", function(detected)
    onActivity()
end)
