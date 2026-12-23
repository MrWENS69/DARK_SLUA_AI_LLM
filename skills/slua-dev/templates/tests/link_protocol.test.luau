-- link_core.luau and link_menu.luau in the same object: the menu asks, the core answers.

local function object()
    return test.load("../link_core.luau"), test.load("../link_menu.luau")
end

test.case("a choice in the menu changes the state of the core, and the user is told", function()
    local core, menu = object()
    menu:touch(test.AVATAR)
    local channel = menu:calls("Dialog")[1].args[4]
    menu:hear(channel, "open", test.AVATAR)

    test.equal(core:calls("MessageLinked")[1].args, { LINK_SET, 200, "The door is open", tostring(test.AVATAR) })
    local told = menu:chat()[1]
    test.equal({ told.to, told.text }, { test.AVATAR, "The door is open" })

    menu:touch(test.AVATAR)
    menu:hear(menu:calls("Dialog")[2].args[4], "status", test.AVATAR)
    test.equal(menu:chat()[2].text, "The door is open")
end)

test.case("the core refuses a command it does not know", function()
    local core, menu = object()
    menu:post("link_message", 1, 200, "ignored", tostring(test.AVATAR))
    core:post("link_message", 1, 100, "explode", tostring(test.AVATAR))
    test.equal(menu:chat()[2].text, "Unknown command explode")
end)

test.case("a message of another protocol is left alone", function()
    local core = test.load("../link_core.luau")
    core:post("link_message", 1, 999, "open", tostring(test.AVATAR))
    test.equal(#core:calls("MessageLinked"), 0)
end)
