test.case("the choice of the toucher sets the color", function()
    local menu = test.load("../menu.luau")
    menu:touch(test.AVATAR)
    local dialog = menu:calls("Dialog")[1]
    test.equal(dialog.args[1], test.AVATAR)
    test.equal(dialog.args[3], { "Blue", "Green", "Red" })
    local channel = dialog.args[4]
    test.ok(channel < 0, "a private, negative channel")

    test.ok(menu:hear(channel, "Green", test.AVATAR), "the script listens to the toucher")
    test.equal(menu:calls("SetColor")[1].args, { vector(0, 1, 0), ALL_SIDES })
    test.equal(#menu:calls("ListenRemove"), 1, "the listener is removed after the answer")
    test.ok(not menu:hear(channel, "Red", test.AVATAR), "and nothing is heard any more")
end)

test.case("somebody else cannot answer the menu", function()
    local menu = test.load("../menu.luau")
    menu:touch(test.AVATAR)
    local channel = menu:calls("Dialog")[1].args[4]
    test.ok(not menu:hear(channel, "Red", test.OWNER), "the listener is for the toucher only")
    test.equal(#menu:calls("SetColor"), 0)
end)

test.case("an unanswered menu closes after its timeout", function()
    local menu = test.load("../menu.luau")
    menu:touch(test.AVATAR)
    local channel = menu:calls("Dialog")[1].args[4]
    test.advance(31)
    test.equal(#menu:calls("ListenRemove"), 1)
    test.ok(not menu:hear(channel, "Red", test.AVATAR))
end)
