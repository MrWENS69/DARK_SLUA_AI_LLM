--!strict
-- A HUD: an attachment that asks its wearer for permissions, takes the mouselook click and
-- answers a touch. Wear it; while it is only rezzed it does nothing.

local wearer: uuid? = nil
local permissions = 0

local function stop()
    if bit32.btest(permissions, PERMISSION_TAKE_CONTROLS) then
        ll.ReleaseControls()
    end
    wearer = nil
    permissions = 0
    ll.SetText("", ZERO_VECTOR, 0)
end

local function start(avatar: uuid)
    wearer = avatar
    permissions = 0
    ll.RequestPermissions(avatar, bit32.bor(PERMISSION_TAKE_CONTROLS, PERMISSION_TRIGGER_ANIMATION))
    ll.SetText("HUD", vector(1, 1, 1), 1)
end

LLEvents:on("attach", function(avatar: uuid)
    -- NULL_KEY on detach: a uuid is always true in a test, so ask it
    if avatar.istruthy then
        start(avatar)
    else
        stop()
    end
end)

LLEvents:on("run_time_permissions", function(granted: number)
    permissions = granted
    if bit32.btest(granted, PERMISSION_TAKE_CONTROLS) then
        ll.TakeControls(CONTROL_ML_LBUTTON, true, true)
    end
    if not bit32.btest(granted, PERMISSION_TRIGGER_ANIMATION) then
        print("Animation permission refused: the HUD will not animate you.")
    end
end)

LLEvents:on("control", function(id: uuid, level: number, edge: number)
    if id ~= wearer then
        return
    end
    -- held now and changed now: the click itself, not the button kept down
    if bit32.btest(bit32.band(level, edge), CONTROL_ML_LBUTTON) then
        print("Mouselook click")
    end
end)

LLEvents:on("touch_start", function(events: { DetectedEvent })
    if events[1]:getKey() == wearer then
        print(`HUD, permissions {permissions}`)
    end
end)

LLEvents:on("changed", function(changes: number)
    if bit32.btest(changes, CHANGED_OWNER) then
        ll.ResetScript()
    end
end)

LLEvents:on("on_rez", function(_start_param: number)
    ll.ResetScript()
end)

if ll.GetAttached() ~= 0 then
    start(ll.GetOwner())
end
