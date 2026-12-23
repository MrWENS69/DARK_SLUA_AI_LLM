local data = {10, 20, 30}
setmetatable(data, lljson.array_mt)
lljson.encode(data)  -- '[10,20,30]'

-- Useful for guaranteeing array encoding even if table becomes empty
local items = {}
setmetatable(items, lljson.array_mt)
lljson.encode(items)  -- '[]' (array, not object)
