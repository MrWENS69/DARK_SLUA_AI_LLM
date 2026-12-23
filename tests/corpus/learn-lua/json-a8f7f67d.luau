function safeJsonDecode(json_string, default_value)
    local success, result = pcall(lljson.decode, json_string)

    if success then
        return result
    else
        ll.OwnerSay("JSON parse error: " .. result)
        return default_value
    end
end

-- Usage
local data = safeJsonDecode(response_body, {})
