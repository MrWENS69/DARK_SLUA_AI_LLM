--!strict
-- A dialog menu, one conversation per avatar: the listener is opened for the toucher only and
-- removed on the answer or after a timeout, so that idle menus cost nothing.

local TIMEOUT = 30 -- seconds an unanswered menu stays open
local COLORS: { [string]: vector } = {
    Red = vector(1, 0, 0),
    Green = vector(0, 1, 0),
    Blue = vector(0, 0, 1),
}

type Session = { handle: number, expire: () -> () }
local sessions: { [string]: Session } = {}

local function close(avatar: uuid)
    local session = sessions[tostring(avatar)]
    if session then
        ll.ListenRemove(session.handle)
        LLTimers:off(session.expire)
        sessions[tostring(avatar)] = nil
    end
end

local function open(avatar: uuid)
    close(avatar)
    -- a private, negative channel: nobody types on it by accident
    local channel = -1 - math.random(0x7FFFFFF)
    local buttons: { string } = {}
    for name in COLORS do
        table.insert(buttons, name)
    end
    table.sort(buttons)
    local function expire()
        close(avatar)
    end
    sessions[tostring(avatar)] = { handle = ll.Listen(channel, "", avatar, ""), expire = expire }
    LLTimers:once(TIMEOUT, expire)
    ll.Dialog(avatar, "Pick a color", buttons, channel)
end

LLEvents:on("touch_start", function(events: { DetectedEvent })
    for _, event in events do
        open(event:getKey())
    end
end)

LLEvents:on("listen", function(_channel: number, _name: string, id: uuid, message: string)
    if not sessions[tostring(id)] then
        return
    end
    close(id)
    local color = COLORS[message]
    if color then
        ll.SetColor(color, ALL_SIDES)
    end
end)
