-- Basic types
local count: number = 0
local name: string = "Alice"
local active: boolean = true

-- SL types
local pos: vector = vector(10, 20, 30)
local rot: rotation = rotation(0, 0, 0, 1)
local id: string = "uuid-here"

-- Tables/arrays
local scores: {number} = {95, 87, 92}
local names: {string} = {"Alice", "Bob"}

-- Custom types
type Player = {
    name: string,
    health: number,
    position: vector
}

local player: Player = {
    name = "Alice",
    health = 100,
    position = vector(0, 0, 0)
}

-- Function types (always use!)
function heal(player: Player, amount: number): Player
    player.health = player.health + amount
    return player
end
