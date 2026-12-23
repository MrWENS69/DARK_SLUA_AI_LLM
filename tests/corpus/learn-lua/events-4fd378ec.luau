LLEvents:on("listen", function(channel: number, name: string, id: string, msg: string)
    ll.Say(0, name .. " said: " .. msg)
end)
