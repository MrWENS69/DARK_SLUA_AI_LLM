--!strict
-- With --!strict on its first line a script asks for full type checking: locals without an
-- annotation keep the type of their value instead of becoming `any`.
local index = ll.SubStringIndex("abc", "c")
print(index + 1) -- $[W2001]

local count = 0 -- $[W3007]
count = "many" -- $[W2001]

local function double(n: number)
    return n * 2
end
print(double("4")) -- $[W2001]
