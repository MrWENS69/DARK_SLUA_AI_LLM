local handler = LLEvents:on("touch_start", function(detected: {DetectedEvent})
    ll.Say(0, "Touched!")
end)

-- Later, remove the handler
LLEvents:off("touch_start", handler)
