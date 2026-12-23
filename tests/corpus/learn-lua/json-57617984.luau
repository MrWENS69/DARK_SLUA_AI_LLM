local empty = {}
setmetatable(empty, lljson.array_mt)
lljson.encode(empty)  -- '[]'
