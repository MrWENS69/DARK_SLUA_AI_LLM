-- ✗ This causes an infinite loop with link_message
LLEvents:on("link_message", function(sender: number, num: number, str: string, id: string)
    ll.MessageLinked(LINK_THIS, 0, "response", "")  -- Triggers another link_message!
end)

-- ✓ This is safe - objects can't hear their own chat
LLEvents:on("listen", function(channel: number, name: string, id: string, msg: string)
    ll.Say(0, msg)  -- Won't trigger this handler again
end)
