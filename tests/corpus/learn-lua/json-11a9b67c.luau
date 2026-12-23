local response_json = `{"success": true, "message": "Update complete"}`
local success, data = pcall(lljson.decode, response_json)

if success then
    ll.Say(0, `Response: {data.message}`)
else
    ll.Say(0, "Failed to parse JSON response")
end
