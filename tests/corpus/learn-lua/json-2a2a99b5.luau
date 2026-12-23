-- Decoding Unicode escapes
local data = lljson.decode('"\\u0048\\u0065\\u006C\\u006C\\u006F"')
-- data = "Hello"

-- Encoding Unicode characters
lljson.encode("Hello 世界")  -- Properly encoded UTF-8
