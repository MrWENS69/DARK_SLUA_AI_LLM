local success, result = pcall(lljson.decode, json_string)

if success then
    ll.Say(0, "Parsed successfully")
    -- Use result
else
    ll.Say(0, "Parse error: " .. result)
end
