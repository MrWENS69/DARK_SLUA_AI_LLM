test.case("the count survives a reset of the script", function()
    local script = test.load("../linkset_storage.luau")
    script:touch(test.AVATAR)
    script:touch(test.OWNER)
    test.equal(lljson.decode(test.data().visits), { total = 2, last = "Owner Resident" })

    script:reset()
    script:touch(test.AVATAR)
    test.equal(lljson.decode(test.data().visits).total, 3)
    local text = script:calls("SetText")
    test.equal(text[#text].args[1], "3 visit(s), last: Other Resident")
end)

test.case("a stored value that is not what the script wrote is ignored", function()
    test.data().visits = "not json"
    local script = test.load("../linkset_storage.luau")
    script:touch(test.AVATAR)
    test.equal(lljson.decode(test.data().visits).total, 1)
end)
