function touch_start(total)
    llSay(0, "Touched by " .. ll.DetectedName(0))
    ll.SetTimerEvent(10)
end
