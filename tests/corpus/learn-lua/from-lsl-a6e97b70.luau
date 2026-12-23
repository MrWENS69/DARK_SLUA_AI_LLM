local msg: string = `Hello World`
local name: string = "Alice"
local greeting: string = `Hi {name}!`

local len: number = #msg  -- or string.len(msg)
local sub: string = string.sub(msg, 1, 5)  -- "Hello" (1-based!)
