-- A timer set for no time at all: it fires as often as the simulator allows.
local count = 0
LLTimers:every(0, function()
    count += 1
end)

LLEvents:on("touch_start", function(events)
    print(count)
end)
