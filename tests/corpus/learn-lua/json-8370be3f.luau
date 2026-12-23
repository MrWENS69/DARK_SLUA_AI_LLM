local request_data = {
    action = "update",
    user_id = "12345",
    values = {
        score = 100,
        level = 5
    }
}

local json = lljson.encode(request_data)
ll.OwnerSay(`Request data: {json}`)
