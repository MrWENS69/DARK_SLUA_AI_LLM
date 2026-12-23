-- ✗ nil omits the key
local data = {key = nil}
lljson.encode(data)  -- '{}'

-- ✓ Use lljson.null for explicit null
local data = {key = lljson.null}
lljson.encode(data)  -- '{"key":null}'
