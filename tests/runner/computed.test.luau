-- The ll functions the test library computes (runner/computed.luau), on values worked out apart:
-- the hashes and the base64 texts with Python, the others by hand or with the runner of the LSL
-- sibling project, which was compared with them on 30000 random inputs.

test.case("the functions that compute give the result, not a default", function()
    local script = test.load("scripts/computed.luau")
    local expected = {
        "hé--llo\thllo\tl",
        "a b\ta+b-c\ta-b+c",
        "é\t233\t807794786\ta%20b%2F%C3%A9\ta b/é",
        "aGVsbG8=\thello\tAAAAAQ==\t1",
        "QUJD",
        "1311656a4fbf190b4e6e29841876fae2\ta9993e364706816aba3e25717850c26c9cd0d89d",
        "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
        "900150983cd24fb0d6963f7d28e17f72\tW9zBRr9gdU5qBCQmCJV1x1oAPwidJzmDnexYuWTsOEM=",
        "[1,\"a\",2,\"b\",3,\"c\"]\t[3,2,1]",
        "[2,\"a\",1,\"b\"]\t[1,3,5]",
        "[2,4]\t3\t3",
        "2\t2\t1",
        "a, b\t[\"a\",\"<1,2,3>\",\"b\"]",
        "[\"a\",\"b\",\"|\",\"c\"]\t[\"a\",\"\",\"b\"]",
        "3\t-2\t842703477",
        "5\t5\t<0, 0, 0>\t<0, 1, 0>",
        "true\ttrue\t<0, 0, 1>",
        "true\t<1, 0, 1>",
        "2.5\t{\"c\":null}\ttrue",
        "true\ttrue\ttrue",
        "{\"a\":[1,2.500000,\"x\",7],\"b\":{\"c\":null}}\t{\"b\":2}",
        "{\"a\":true,\"b\":\"say \\\"hi\\\"\"}\ttrue",
    }
    for index, line in expected do
        test.equal(script.printed[index], line, `line {index}`)
    end
    test.equal(#script.printed, #expected)
    test.equal(#test.calls("InsertString"), 0, "a function that does nothing is not recorded")
end)
