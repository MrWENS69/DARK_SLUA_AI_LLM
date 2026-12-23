-- Names that nothing defines.
llSay(0, "LSL spelling") -- $[E1101]
llSayy(0, "LSL spelling with a typo") -- $[E1101]
llFrobnicate() -- $[E1101]
llSetTimerEvent(1.0) -- $[E1103]

local on = TRUE -- $[E1101]
ll.Say(PUBLIC_CHANEL, tostring(on)) -- $[E1101]
ll.Say(0, tostring(somethingElse)) -- $[E1101]

-- defined by the script: fine
counter = 0
local function bump()
    counter += 1
    return helperDefinedLater()
end

function helperDefinedLater()
    return counter
end

bump()
