local data = {
    users = {
        {name = "Alice", scores = {95, 87, 92}},
        {name = "Bob", scores = {78, 85, 90}},
    },
    timestamp = 1234567890,
    metadata = {
        version = "1.0",
        verified = true
    }
}

local json = lljson.encode(data)
local decoded = lljson.decode(json)

-- Access nested values
ll.Say(0, decoded.users[1].name)        -- "Alice"
ll.Say(0, decoded.users[1].scores[2])   -- 87
