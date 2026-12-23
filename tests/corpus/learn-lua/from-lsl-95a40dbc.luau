-- Always use type annotations
function calculateDamage(base: number, mult: number): number
    return base * mult
end

-- Multiple return values
function getStats(): (number, number, string)
    return 100, 50, "Healthy"
end

local health: number, mana: number, status: string = getStats()
