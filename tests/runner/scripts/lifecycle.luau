-- Resets itself, sleeps, dies: what a script does to itself.
local started = ll.GetTime()
print("started")

LLEvents:on("touch_start", function(events)
    ll.ResetScript()
    print("never printed")
end)

LLEvents:on("listen", function(channel, name, id, message)
    if message == "sleep" then
        ll.Sleep(30)
        print(`slept {math.floor(ll.GetTime() - started)}`)
    elseif message == "die" then
        ll.Die()
    end
end)

ll.Listen(7, "", NULL_KEY, "")
