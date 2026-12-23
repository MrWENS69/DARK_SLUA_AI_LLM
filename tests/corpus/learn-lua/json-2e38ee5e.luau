-- Mixed numeric and string keys aren't allowed
local bad = {
    [1] = "one",
    name = "test"  -- Error: can't mix array and object keys
}
lljson.encode(bad)  -- Raises error
