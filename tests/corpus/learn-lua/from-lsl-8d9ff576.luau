ll.Listen(0, "", NULL_KEY, "")

LLEvents:on("listen", function(channel: number, name: string, id: string, message: string)
    ll.Say(0, `{name} said: {message}`)
end)
