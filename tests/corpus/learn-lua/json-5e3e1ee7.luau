local data = {
    name = "Alice",
    age = 30,
    active = true
}

local json = lljson.encode(data)
-- json = '{"name":"Alice","age":30,"active":true}'

ll.Say(0, json)
