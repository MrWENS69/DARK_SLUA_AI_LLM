-- Passes a touch on to the other prims, and says what it receives.
LLEvents:on("touch_start", function(events)
    ll.MessageLinked(LINK_ALL_OTHERS, 7, "ping", "")
end)

LLEvents:on("link_message", function(sender, num, str, id)
    print(`from {sender}: {num} {str}`)
end)
