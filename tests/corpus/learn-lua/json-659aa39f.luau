function createResponse(success, message, data)
    local response = {
        success = success,
        message = message,
        timestamp = os.time()
    }

    if data then
        response.data = data
    else
        response.data = lljson.null
    end

    return lljson.encode(response)
end

-- Usage
local json = createResponse(true, "Operation completed", {
    items_processed = 42
})

ll.Say(0, json)
-- '{"success":true,"message":"Operation completed","timestamp":1234567890,"data":{"items_processed":42}}'
