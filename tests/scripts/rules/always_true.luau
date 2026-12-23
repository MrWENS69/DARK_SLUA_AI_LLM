-- LSL tests that are always true in Lua: only nil and false are false.
local owner = ll.GetOwner()

if ll.GetAgentInfo(owner) then -- $[W4004]
    print("always")
end

if bit32.band(ll.GetAgentInfo(owner), AGENT_FLYING) then -- $[W4004]
    print("always, flying or not")
end

if ll.GetObjectDesc() then -- $[W4004]
    print("always, empty or not")
end

if ll.GetOwnerKey(owner) then -- $[W4004]
    print("always, NULL_KEY or not")
end

while not ll.GetInventoryNumber(INVENTORY_NOTECARD) do -- $[W4004]
    break
end

local label = if ll.GetVel() then "moving" else "still" -- $[W4004]

if ll.GetLinkNumber() and ll.GetNumberOfPrims() then -- $[W4004] $[W4004]
    print(label)
end

-- what was meant
if bit32.btest(ll.GetAgentInfo(owner), AGENT_FLYING) then
    print("flying")
end
if ll.GetObjectDesc() ~= "" and ll.GetOwnerKey(owner).istruthy then
    print("described")
end
-- nil when not found: a real test
if ll.SubStringIndex("haystack", "needle") then
    print("found")
end
-- a literal says what it means
while 1 do
    break
end
-- a variable or a table field can be nil whatever its type says
local counts: { number } = { 1, 2 }
local cached: string = ll.GetObjectName()
if counts[3] or cached then
    print("no claim is made here")
end
if #counts then -- $[W4004]
    print("but the length is a number")
end
