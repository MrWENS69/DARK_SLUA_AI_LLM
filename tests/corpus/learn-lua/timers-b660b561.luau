function attemptAction(maxRetries)
    local retries = 0

    local function tryAction()
        local success = math.random() > 0.7  -- Simulate success/failure

        if success then
            ll.Say(0, "Action succeeded!")
        else
            retries = retries + 1
            if retries < maxRetries then
                ll.Say(0, "Attempt " .. retries .. " failed, retrying in 1 second...")
                LLTimers:once(1.0, tryAction)
            else
                ll.Say(0, "Max retries reached, giving up")
            end
        end
    end

    tryAction()
end

attemptAction(3)  -- Try up to 3 times
