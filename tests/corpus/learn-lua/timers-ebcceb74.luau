local active = true
local handler

handler = LLTimers:every(1.0, function()
    if not active then
        return  -- Skip execution but keep timer running
    end

    ll.Say(0, "Active tick")
end)

-- Later, pause without removing timer
active = false

-- Resume
active = true
