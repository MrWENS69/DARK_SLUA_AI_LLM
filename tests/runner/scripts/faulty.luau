-- Fails when it is touched: 0 is no index in SLua.
LLEvents:on("touch_start", function(events)
    print(ll.GetSubString("abc", 0, 1))
end)
