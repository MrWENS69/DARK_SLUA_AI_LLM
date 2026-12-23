-- The answers a script gets are the ones ll and llcompat give, not only something of the right type.

local function asked(what)
    local script = test.load("scripts/answers.luau")
    script:post("link_message", 0, 0, what, "")
    return script
end

test.case("ll counts from 1 and says nil, llcompat counts from 0 and says -1", function()
    test.notecard("notes", "first\nsecond", { cached = true })
    test.equal(asked("indexes").printed, { "first\tfirst", "adef\tadef", "2\tnil", "1\t-1", "3\tnil\t-1" })
end)

test.case("0 is refused where ll counts from 1, with the words of the machine", function()
    test.fails(function()
        asked("zero")
    end, "answers.luau:13: passed 0 when a 1-based index was expected")
end)

test.case("options written as a dictionary reach the test as they were written", function()
    asked("options")
    local first, second, third = table.unpack(test.requests())
    test.equal(first.parameters, { method = "POST", custom_header = { ["X-Kind"] = "test" }, accept = { "text/plain" } })
    test.equal(second.parameters, { HTTP_METHOD, "PUT" })
    test.equal(third.parameters, {})
end)

test.case("the clock of os is the one of the test", function()
    local script = asked("clock")
    test.equal(script.printed, { "true\ttrue\t1970-01-01" })
    test.advance(86400)
    script:post("link_message", 0, 0, "clock", "")
    test.equal(script.printed[2], "true\ttrue\t1970-01-01")
end)

test.case("a function that is not computed says so, and takes the answer of the test", function()
    test.fails(function()
        asked("uncomputed")
    end, "ll.XorBase64Strings is not computed by the test library")
    test.stub("XorBase64Strings", "answer")
    test.equal(asked("uncomputed").printed, { "answer" })
end)

test.case("the answer of the machine cannot be replaced, and the test is told", function()
    test.fails(function()
        test.stub("GetSubString", "x")
    end, "ll.GetSubString is computed by the SLua machine: its answer cannot be replaced")
end)

test.case("random numbers are drawn", function()
    local script = asked("random")
    script:post("link_message", 0, 0, "random", "")
    test.ok(script.printed[1] ~= script.printed[2], "two draws differ")
    test.ok(string.find(script.printed[1], "true$"), "a negative magnitude gives a negative number")
    print(script.printed[1]) -- tests/test_runner.py compares two runs
end)
