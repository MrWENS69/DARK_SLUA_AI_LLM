local handlers = {}

-- Register multiple handlers and keep track of them
handlers.touch = LLEvents:on("touch_start", function(detected: {DetectedEvent})
    ll.Say(0, "Touched!")
end)

handlers.listen = LLEvents:on("listen", function(channel: number, name: string, id: string, msg: string)
    ll.Say(0, "Heard: " .. msg)
end)

-- Later, clean up all handlers
for event, handler in pairs(handlers) do
    LLEvents:off(event, handler)
end
