local function idleHandler(detected: {DetectedEvent})
    ll.Say(0, "Switching to active state")
    LLEvents:off("touch_start", idleHandler)
    LLEvents:on("touch_start", activeHandler)
end

local function activeHandler(detected: {DetectedEvent})
    ll.Say(0, "Switching to idle state")
    LLEvents:off("touch_start", activeHandler)
    LLEvents:on("touch_start", idleHandler)
end

-- Start in idle state
LLEvents:on("touch_start", idleHandler)
