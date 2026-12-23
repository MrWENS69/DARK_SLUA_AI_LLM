-- ll functions count from 1 in SLua: index 0 raises "passed 0 when a 1-based index was expected".
local items = { "a", "b", "c" }
print(ll.GetSubString("hello", 0, 2)) -- $[E1104]
print(ll.DeleteSubString("hello", 0, 0)) -- $[E1104] $[E1104]
print(ll.GetInventoryName(INVENTORY_NOTECARD, 0)) -- $[E1104]
print(ll.GetNotecardLine("config", 0)) -- $[E1104]
print(ll.List2String(items, 0)) -- $[E1104] $[W3022]
print(ll.GetSubString("hello", 1, -1), ll.GetInventoryName(INVENTORY_NOTECARD, 1))

-- llcompat keeps the indexes of LSL
print(llcompat.GetSubString("hello", 0, 2)) -- $[W3022]

-- arrays themselves start at 1 too
print(items[0]) -- $[W4005]
print(items[1])

for i = 0, #items - 1 do -- $[W4005]
    print(items[i])
end

-- shifting the index by hand is fine
for i = 0, #items - 1 do
    print(items[i + 1])
end

local parts = ll.ParseString2List("a,b", { "," }, {})
print(parts[0]) -- $[W4005]

-- a table that is not an array may well have a key 0
local sparse = { [0] = "zero", [5] = "five" }
print(sparse[0])
