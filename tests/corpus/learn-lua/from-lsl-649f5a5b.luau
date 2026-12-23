local clickCount: number = 0

ll.Say(0, "Ready!")

LLEvents:on("touch_start", function(events: {DetectedEvent})
    clickCount += 1
    ll.Say(0, `Clicked {clickCount} times`)

    if clickCount >= 5 then
        ll.Say(0, "Done counting!")
    end
end)
