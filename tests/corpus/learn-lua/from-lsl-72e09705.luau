LLEvents:on("touch_start", function(events: {DetectedEvent})
    for i, event in events do
        local name: string = event:getName()
        local key: uuid = event:getKey()
        ll.Say(0, `{name} touched me!`)
    end
end)
