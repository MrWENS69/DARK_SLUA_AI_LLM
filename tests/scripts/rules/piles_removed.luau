-- W4010 says nothing in a script that removes handlers: the one that adds may be gone already.
local first
first = LLEvents:on("touch_start", function()
    LLEvents:off("touch_start", first)
    LLTimers:every(5, function() end)
end)
