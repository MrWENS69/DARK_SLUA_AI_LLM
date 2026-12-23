print("said by the test")

test.case("this one passes", function()
    test.equal(1 + 1, 2)
end)

test.case("this one fails", function()
    test.equal("got", "wanted", "the word")
end)

test.case("the others still run", function()
    test.ok(true)
end)
