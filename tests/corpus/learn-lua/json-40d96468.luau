local items = {}
setmetatable(items, lljson.array_mt)

for i = 1, 5 do
    table.insert(items, {
        id = i,
        value = "Item " .. i
    })
end

lljson.encode(items)
-- '[{"id":1,"value":"Item 1"},{"id":2,"value":"Item 2"},...]'
