local kept = {}
LLEvents:on("touch_start", function(events)
    for index = 1, 1000000 do
        kept[index] = string.rep("x", 100) .. index
    end
end)
