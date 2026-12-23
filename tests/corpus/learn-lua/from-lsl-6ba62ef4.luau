-- Script-level variables (no 'local') are global
health = 100
playerName = "Alice"

function myFunction()
    -- Use 'local' for function-scoped variables
    local temp: number = 5
    health = 50  -- Modifies global
end
