-- ✗ Don't mix numeric and string keys
local bad = {
    [1] = "one",
    name = "test"
}
lljson.encode(bad)  -- Error

-- ✓ Use consistent key types
local array = {" one", "two"}  -- Numeric indices only
lljson.encode(array)  -- '["one","two"]'

local object = {first = "one", second = "two"}  -- String keys only
lljson.encode(object)  -- '{"first":"one","second":"two"}'
