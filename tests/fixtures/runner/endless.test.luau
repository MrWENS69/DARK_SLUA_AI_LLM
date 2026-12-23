test.limit(0.2)

test.case("a test that never ends", function()
    local count = 0
    while true do
        count += 1
    end
end)

test.case("the next one still runs", function()
    test.ok(true)
end)
