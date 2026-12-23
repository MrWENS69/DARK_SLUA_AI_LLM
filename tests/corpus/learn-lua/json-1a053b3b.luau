-- Encoding null
local data = {
    value = lljson.null
}
lljson.encode(data)  -- '{"value":null}'

-- Top-level nil also becomes null
lljson.encode(nil)   -- "null"

-- But table keys with nil are omitted
local obj = {
    present = "here",
    missing = nil  -- This key won't appear in JSON
}
lljson.encode(obj)  -- '{"present":"here"}'

-- Use lljson.null to explicitly include null values
local obj2 = {
    present = "here",
    nullable = lljson.null
}
lljson.encode(obj2)  -- '{"present":"here","nullable":null}'
