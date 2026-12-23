-- A ported script: the LSL timer, through llcompat.
local ticks = 0
LLEvents:on("timer", function()
    ticks += 1
    print(`tick {ticks}`)
    if ticks == 3 then
        llcompat.SetTimerEvent(0)
    end
end)
llcompat.SetTimerEvent(2)
