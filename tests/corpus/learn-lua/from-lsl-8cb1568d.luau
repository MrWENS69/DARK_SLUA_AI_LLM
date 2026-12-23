-- Dictionary/map
local playerData: {[string]: number} = {
    ["Alice"] = 100,
    ["Bob"] = 85,
    ["Charlie"] = 92
}

-- Access values by key
local aliceScore: number = playerData["Alice"]  -- 100

-- Add/update entries
playerData["Diana"] = 88
playerData["Alice"] = 105  -- Update

-- Check if key exists
if playerData["Unknown"] ~= nil then
    ll.Say(0, "Found!")
end

-- Iterate over key-value pairs
for name: string, score: number in playerData do
    ll.Say(0, `{name}: {score}`)
end
