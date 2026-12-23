LLEvents:on("touch_start", function(detected: {DetectedEvent})
    local success, err = pcall(function()
        -- Code that might error
        if math.random() > 0.5 then
            error("Random error!")
        end
        ll.Say(0, "Success!")
    end)

    if not success then
        ll.OwnerSay(`Error occurred: {err}`)
    end
end)
