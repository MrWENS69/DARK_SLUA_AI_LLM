-- The handler of a touch, collision, sensor or damage event receives the detected entities
-- themselves, in a table: LSL passed how many there were.
LLEvents:on("touch_start", function(num_detected)
    for i = 0, num_detected - 1 do -- $[W4007]
        print(ll.DetectedKey(i)) -- $[W3022]
    end
end)

function LLEvents.collision_start(count)
    if count > 1 then -- $[W4007]
        print("crowded")
    end
end

LLEvents:on("sensor", function(events)
    for index, event in events do
        print(index, event:getName(), #events)
    end
end)
ll.Sensor("", NULL_KEY, AGENT, 10, PI)

-- not a multi-event: its parameter is a number
LLEvents:on("on_rez", function(start)
    print(start + 1)
end)
