test.case("the script gets a URL and answers GET with JSON", function()
    local server = test.load("../http_server.luau")
    test.equal(#server:calls("RequestURL"), 1)
    test.ok(string.find(server.printed[1], "Listening on https://", 1, true), server.printed[1])

    local id = server:request("GET")
    local response = server:calls("HTTPResponse")[1]
    test.equal(response.args[1], id)
    test.equal(response.args[2], 200)
    test.equal(lljson.decode(response.args[3]).hits, 1)

    server:request("POST", "x")
    test.equal(server:calls("HTTPResponse")[2].args[2], 405)
end)

test.case("the URL is asked again when the region restarts", function()
    local server = test.load("../http_server.luau")
    server:post("changed", CHANGED_REGION_START)
    test.equal(#server:calls("ReleaseURL"), 1)
    test.equal(#server:calls("RequestURL"), 2)
end)
