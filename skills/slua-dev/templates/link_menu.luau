--!strict
-- Link protocol, the menu: it shows a dialog and sends the choice to link_core.luau, which owns
-- the state. The protocol, the same numbers in both scripts:
--   num 100  menu -> core   str = "open" | "close" | "status", id = the user
--   num 200  core -> menu   str = the text to show the user, id = the user

local MSG_COMMAND = 100
local MSG_STATUS = 200
local TIMEOUT = 60 -- seconds an unanswered dialog keeps its listener

local channel = 0
local handle: number? = nil
local user: uuid? = nil

local function close()
    if handle then
        ll.ListenRemove(handle)
    end
    handle = nil
    user = nil
end

local function expire()
    close()
end

local function open(avatar: uuid)
    close()
    LLTimers:off(expire)
    -- a private, negative channel: nobody types on it by accident
    channel = -2000000 - math.random(1000000)
    handle = ll.Listen(channel, "", avatar, "")
    user = avatar
    ll.Dialog(avatar, "Door control", { "open", "close", "status" }, channel)
    LLTimers:once(TIMEOUT, expire)
end

LLEvents:on("touch_start", function(events: { DetectedEvent })
    open(events[1]:getKey())
end)

LLEvents:on("listen", function(heard: number, _name: string, id: uuid, message: string)
    if heard ~= channel or id ~= user then
        return
    end
    close()
    LLTimers:off(expire)
    ll.MessageLinked(LINK_SET, MSG_COMMAND, message, id)
end)

LLEvents:on("link_message", function(_sender: number, num: number, text: string, id: string)
    if num == MSG_STATUS then
        ll.RegionSayTo(uuid(id) or NULL_KEY, PUBLIC_CHANNEL, text)
    end
end)

LLEvents:on("on_rez", function(_start_param: number)
    ll.ResetScript()
end)
