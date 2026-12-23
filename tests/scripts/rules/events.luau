-- LLEvents refuses a name it does not know and a handler defined with ':'.
LLEvents:on("tuch_start", function() end) -- $[E1106]
LLEvents:on("state_entry", function() end) -- $[E1106]
LLEvents:once("listn", function() end) -- $[E1106]
LLEvents:off("touchstart", print) -- $[E1106]

function LLEvents.touch_end(events: {DetectedEvent})
    print(#events)
end

function LLEvents:collision_start(events) -- $[E1107]
    print(events)
end

function LLEvents.on_rezz(param) -- $[E1106]
    print(param)
end

LLEvents.money = function(payer: uuid, amount: number)
    print(payer, amount)
end
LLEvents.money = nil
LLEvents.monney = nil -- $[E1106]

-- SLua Alpha and LSL habit: a function named like an event is not a handler
function touch_start(total) -- $[W4006]
    print(total)
end

function timer() -- $[W4006]
    print("tick")
end

-- registered by name: fine
function listen(channel, name, id, message)
    print(channel, name, id, message)
end
LLEvents:on("listen", listen)
ll.Listen(0, "", NULL_KEY, "")
