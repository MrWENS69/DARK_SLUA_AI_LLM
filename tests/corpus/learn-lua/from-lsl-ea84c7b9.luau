local items: {number} = {10, 20, 30, 40}

-- 1-based indexing (critical difference)
local first: number = items[1]  -- 10
local second: number = items[2]  -- 20

-- Table operations
table.insert(items, 50)  -- Append
local len: number = #items
