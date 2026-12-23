local canExecute = true

LLEvents:on("touch_start", function(detected)
    if not canExecute then
        ll.Say(0, "Please wait...")
        return
    end

    -- Execute action
    ll.Say(0, "Action executed!")

    -- Disable and re-enable after delay
    canExecute = false
    LLTimers:once(1.0, function()
        canExecute = true
    end)
end)
