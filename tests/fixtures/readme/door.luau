-- ported from LSL by an assistant in a hurry
integer_open = FALSE

function touch_start(num_detected)
    llSay(0, "Touched by " .. ll.DetectedName(0))
    ll.SetTimerEvent(10.0)
end

LLEvents:on("touch_strat", function(events)
    if ll.GetAgentInfo(events[1]:getKey()) then
        ll.HTTPRequest("https://example.com/log", { methd = "POST" }, "")
    end
end)
