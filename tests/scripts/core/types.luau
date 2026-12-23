-- What the type checker finds with the official definitions.
ll.Say("0", "channel as a string") -- $[W2001]
ll.Say(0) -- $[W2002]
ll.Say(0, "one", "two") -- $[W2002]
local owner: number = ll.GetOwner() -- $[W2001]
local position: vector = ll.GetPos()
local name: string = ll.GetObjectName()
ll.SetPos(name) -- $[W2001]

-- may be nil: ll.SubStringIndex gives nil when the pattern is not there
local index: number? = ll.SubStringIndex("abc", "c")
local nextIndex: number = index + 1 -- $[W2001]

type Settings = { volume: number }
local function load(): Settings?
    return nil
end
local settings: Settings? = load()
print(settings.volume) -- $[W2004]

-- a string where a uuid is expected is converted by SLua: not reported
ll.Listen(0, "", "", "")
LLEvents:on("listen", print)
ll.RegionSayTo("00000000-0000-0000-0000-000000000000", 0, "hello")

-- vector, quaternion and uuid are constructors: wrong arguments are said as such
local spot = vector(tonumber("1"), 2, 3) -- $[W2001]
local turn = quaternion(1, 2, 3) -- $[W2001]

local unknownType: Colour = nil -- $[W2012]
print(owner, position, nextIndex, unknownType, spot, turn)
