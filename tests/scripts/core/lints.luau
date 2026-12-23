-- The Luau lints, with their Luau names in the reports.
local unused = 1 -- $[W3007]

local function never() -- $[W3008]
end

local value = 2
do
    local value = 3 -- $[W3004]
    print(value)
end

local function early()
    do
        return 1
    end
    print("never") -- $[W3012]
end

local data = { a = 1, a = 2 } -- $[W3019]
local text = ll.List2Json(JSON_ARRAY, { 1, 2 }) -- $[W3022]
print(value, early(), data, text, string.format("%z", 1)) -- $[W3018]
