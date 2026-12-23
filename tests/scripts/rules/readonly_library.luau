-- The tables of the library are read-only: writing one of their fields always raises an error.
ll.Euler2Rot = function(v) -- $[E1108]
    return quaternion(0, 0, 0, v.x)
end
ll.Mine = 1 -- $[E1108]
ll["Say"] = nil -- $[E1108]
function ll.Other() -- $[E1108]
end
function string.trim(text: string) -- $[E1108]
    return text
end
math.pi += 1 -- $[E1108]
lljson.null = nil -- $[E1108]
_G.count = 1 -- $[E1108]

-- A table of the script's own that stands in front of the library takes new fields.
local my = setmetatable({}, { __index = ll }) :: any
my.Mine = 1
function my.Other()
end
print(my.Mine, my.Other)

do
    local ll = {} :: any -- a local of the same name is no library
    ll.Mine = 2
    print(ll.Mine)
end

-- What is added only when it is missing may never be assigned in-world.
if not ll.Rot2Euler then
    ll.Rot2Euler = function(r)
        return vector(0, 0, r.z)
    end
end

-- Handlers are fields of LLEvents, which is no table.
function LLEvents.touch_start(events)
    print(#events)
end
