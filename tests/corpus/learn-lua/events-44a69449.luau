-- ✗ Creating new handlers repeatedly without cleanup
LLEvents:on("touch_start", function(detected: {DetectedEvent})
    -- This creates a new listen handler on each touch!
    LLEvents:on("listen", function(channel, name, id, msg)
        ll.Say(0, `Heard: {msg}`)
    end)
end)

-- ✓ Store and reuse or remove handlers
local listenHandler = LLEvents:on("listen", function(channel, name, id, msg)
    ll.Say(0, `Heard: {msg}`)
end)
