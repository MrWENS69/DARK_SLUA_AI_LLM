-- Two LLTimers at once, one of them stopped by the other.
local count = 0
local function beat()
    count += 1
    print(`beat {count} at {math.floor(ll.GetTime() * 10 + 0.5) / 10}`)
end
LLTimers:every(1, beat)
LLTimers:once(3.5, function()
    LLTimers:off(beat)
    print("stopped")
end)
