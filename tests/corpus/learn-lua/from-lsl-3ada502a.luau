-- Instead of brackets and quotes, use dot notation
local player = {
    name = "Alice",
    health = 100,
    position = vector(10, 20, 30)
}

ll.Say(0, player.name)  -- "Alice"
player.health = 50  -- Update
