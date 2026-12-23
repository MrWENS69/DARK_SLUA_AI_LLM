local data = {
    10, 20, 30,  -- Indices 1, 2, 3
    name = "Alice",  -- String key
    active = true    -- String key
}

ll.Say(0, `First: {data[1]}`)  -- 10
ll.Say(0, `Name: {data.name}`)  -- "Alice"
