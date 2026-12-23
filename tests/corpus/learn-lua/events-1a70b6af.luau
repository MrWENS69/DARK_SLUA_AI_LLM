local enabled = true

LLEvents:on("touch_start", function(detected: {DetectedEvent})
    if not enabled then
        return
    end

    ll.Say(0, "Event is enabled")
end)

-- Later, disable without removing the handler
enabled = false
