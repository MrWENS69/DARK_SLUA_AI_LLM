local json = '{"name":"Bob","score":100,"verified":false}'
local data = lljson.decode(json)

ll.Say(0, data.name)      -- "Bob"
ll.Say(0, data.score)     -- 100
ll.Say(0, data.verified)  -- false
