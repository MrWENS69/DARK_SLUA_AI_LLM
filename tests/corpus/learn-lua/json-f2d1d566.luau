-- Script 1: Encode and send
local message = {
    event = "player_joined",
    player = {
        name = "Alice",
        position = vector(10, 20, 30)
    }
}

ll.MessageLinked(LINK_THIS, 0, lljson.encode(message), "")

-- Script 2: Receive and decode
LLEvents:on("link_message", function(sender, num, str, id)
    local success, data = pcall(lljson.decode, str)

    if success then
        ll.Say(0, data.event .. ": " .. data.player.name)
    end
end)
