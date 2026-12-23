--!strict
-- Link protocol, the core: it owns the state and answers the commands of the other scripts of
-- the object. Pair it with link_menu.luau. The protocol, the same numbers in both scripts:
--   num 100  menu -> core   str = "open" | "close" | "status", id = the user
--   num 200  core -> menu   str = the text to show the user, id = the user

local MSG_COMMAND = 100
local MSG_STATUS = 200

local isOpen = false

local function statusText(): string
    return if isOpen then "The door is open" else "The door is closed"
end

LLEvents:on("link_message", function(_sender: number, num: number, command: string, user: string)
    if num ~= MSG_COMMAND then
        return -- a message of another protocol: every script of the object receives them all
    end
    if command == "open" then
        isOpen = true
    elseif command == "close" then
        isOpen = false
    elseif command ~= "status" then
        ll.MessageLinked(LINK_SET, MSG_STATUS, `Unknown command {command}`, user)
        return
    end
    ll.MessageLinked(LINK_SET, MSG_STATUS, statusText(), user)
end)

LLEvents:on("on_rez", function(_start_param: number)
    ll.ResetScript()
end)
