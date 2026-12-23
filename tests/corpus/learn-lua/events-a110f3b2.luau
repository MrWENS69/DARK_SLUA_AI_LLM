LLEvents:on("touch_start", function(detected: {DetectedEvent})
    -- detected is a table (array) of DetectedEvent objects
    for i = 1, #detected do
        if detected[i].valid then
            ll.Say(0, `Touched by: {detected[i]:getName()}`)
        end
    end
end)
