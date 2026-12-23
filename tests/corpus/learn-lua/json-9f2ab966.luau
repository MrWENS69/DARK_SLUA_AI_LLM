local t = {}
t.self = t  -- Circular reference
lljson.encode(t)  -- Raises error when recursion limit exceeded
