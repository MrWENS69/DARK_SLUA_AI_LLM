-- A script sluaint has nothing to say about: the idioms of the official SLua guide.
local clickCount: number = 0
local owner: uuid = ll.GetOwner()

local function greet(name: string): string
    return `Hello {name}!`
end

ll.Say(PUBLIC_CHANNEL, greet("world"))
ll.Listen(7, "", NULL_KEY, "")

LLEvents:on("touch_start", function(events: {DetectedEvent})
    clickCount += 1
    for _, event in events do
        ll.RegionSayTo(event:getKey(), PUBLIC_CHANNEL, `Click {clickCount}`)
    end
end)

LLEvents:on("listen", function(channel: number, name: string, id: uuid, message: string)
    if id == owner and message == "reset" then
        clickCount = 0
        print(`{name} reset the counter on channel {channel}`)
    end
end)

LLTimers:every(60, function()
    ll.SetText(`{clickCount} clicks`, vector(1, 1, 1), 1)
end)
