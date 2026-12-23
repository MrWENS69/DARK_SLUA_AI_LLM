local timeoutTimer

function startOperation()
    ll.Say(0, "Operation started")

    timeoutTimer = LLTimers:once(5.0, function()
        ll.Say(0, "Operation timed out!")
        timeoutTimer = nil
    end)
end

function completeOperation()
    if timeoutTimer then
        LLTimers:off(timeoutTimer)
        timeoutTimer = nil
        ll.Say(0, "Operation completed successfully")
    end
end

-- Start operation
startOperation()

-- If this is called within 5 seconds, no timeout
LLEvents:on("touch_start", function(detected)
    completeOperation()
end)
