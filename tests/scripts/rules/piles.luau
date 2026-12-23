-- W4010: a handler that a handler adds each time; W4011: a link message to oneself.
LLEvents:on("touch_start", function(events)
    ll.Say(0, `{#events} touch(es)`)
    LLEvents:on("listen", function(_, _, _, message) -- $[W4010]
        print(message)
    end)
    LLTimers:every(5, function() -- $[W4010]
        print("tick")
        LLTimers:every(1, function() end) -- $[W4010]
    end)
    LLTimers:once(1, function()
        LLTimers:every(1, function() end)
    end)
    if #events > 1 then
        LLTimers:every(2, function() end)
    end
end)

local started = false
function LLEvents.changed(change)
    if started then
        return
    end
    started = true
    LLTimers:every(5, function() end)
end

-- the answer to a request that may be made once
LLEvents:on("run_time_permissions", function()
    LLTimers:every(5, function() end)
end)

LLEvents:on("link_message", function(_, number, text)
    ll.MessageLinked(LINK_ALL_OTHERS, number, text, "")
    ll.MessageLinked(LINK_SET, number, text, "") -- $[W4011]
end)
LLEvents:on("link_message", function(_, number)
    if number == 1 then
        ll.MessageLinked(LINK_THIS, 2, "", "")
    end
end)
LLEvents:on("link_message", function(_, number)
    if number ~= 1 then
        return
    end
    ll.MessageLinked(LINK_THIS, 2, "", "")
end)
