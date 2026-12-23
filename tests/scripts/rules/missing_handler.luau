-- A request whose answer is an event that nothing in the script receives.
ll.Listen(5, "", NULL_KEY, "") -- $[W4003]
ll.Listen(6, "", NULL_KEY, "")
ll.SensorRepeat("", NULL_KEY, AGENT, 10, PI, 5) -- $[W4003]
ll.RequestURL() -- $[W4003]
ll.Target(ll.GetPos(), 1) -- $[W4003]
llcompat.SetTimerEvent(1) -- $[W4003] $[W3022]

-- answered: no_sensor is enough for a sensor, not_at_rot_target for a rotation target
ll.RotTarget(ll.GetRot(), 0.1)
LLEvents:on("not_at_rot_target", function()
    print("turning")
end)

-- left out on purpose: the answer of these may be handled by another script of the prim
ll.HTTPRequest("https://example.com", {}, "")
ll.GetNotecardLine("config", 1)
