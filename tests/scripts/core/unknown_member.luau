-- Members the Second Life libraries do not have: calling them is an error at run time.
ll.Sayy(0, "typo") -- $[E1102]
ll.llSay(0, "prefix twice") -- $[E1102]
ll.say(0, "case") -- $[E1102]
ll.SetTimerEvent(1.0) -- $[E1103]
ll.ResetTime() -- $[E1103]
local trimmed = string.trim("  x  ") -- $[E1102]
local text = lljson.stringify({}) -- $[E1102]
LLEvents:onn("touch_start", function() end) -- $[E1102]
print(trimmed, text, math.pie) -- $[E1102]

-- the compatibility library keeps the LSL functions
llcompat.SetTimerEvent(1.0) -- $[W3022]

-- the script's own tables are another matter: a warning, the key may be set elsewhere
local settings = { volume = 1 }
print(settings.colour) -- $[W2003]
