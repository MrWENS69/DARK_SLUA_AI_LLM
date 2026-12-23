LLEvents:on("touch_start", function(detected: {DetectedEvent})
    -- Add another handler during event processing
    LLEvents:on("touch_start", function(det)
        ll.Say(0, "New handler - won't run until next touch")
    end)
end)
