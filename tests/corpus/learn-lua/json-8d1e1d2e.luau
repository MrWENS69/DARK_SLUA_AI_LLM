local sparse = {}
sparse[1] = "first"
sparse[4] = "fourth"

lljson.encode(sparse)  -- '["first",null,null,"fourth"]'
