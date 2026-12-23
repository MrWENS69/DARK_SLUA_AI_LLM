-- First, set up a listener
ll.Listen(0, "", NULL_KEY, "")

-- Then handle the messages
LLEvents:on("listen", function(channel: number, name: string, id: string, message: string)
    ll.Say(0, `{name} said on channel {channel}: {message}`)
end)
