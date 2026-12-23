-- Asks the ll functions for things whose answer is known, and says what it got.
local ask = {}

function ask.indexes()
    print(ll.GetNotecardLineSync("notes", 1), llcompat.GetNotecardLineSync("notes", 0))
    print(ll.DeleteSubString("abcdef", 2, 3), llcompat.DeleteSubString("abcdef", 1, 2))
    print(ll.SubStringIndex("abc", "b"), ll.SubStringIndex("abc", "z"))
    print(llcompat.SubStringIndex("abc", "b"), llcompat.SubStringIndex("abc", "z"))
    print(ll.ListFindList({ 1, 2, 3 }, { 3 }), ll.ListFindList({ 1 }, { 3 }), llcompat.ListFindList({ 1 }, { 3 }))
end

function ask.zero()
    ll.DeleteSubString("abc", 0, 1)
end

function ask.options()
    ll.HTTPRequest("https://example.com/a", { method = "POST", custom_header = { ["X-Kind"] = "test" }, accept = { "text/plain" } }, "body")
    ll.HTTPRequest("https://example.com/b", { HTTP_METHOD, "PUT" }, "")
    ll.HTTPRequest("https://example.com/c", {}, "")
end

function ask.clock()
    print(os.time() == ll.GetUnixTime(), os.clock() == math.floor(os.clock()), os.date("!%Y-%m-%d", 0))
end

function ask.random()
    print(math.random(1, 1000000), ll.Frand(1), ll.Frand(-1) <= 0)
end

function ask.uncomputed()
    print(ll.XorBase64Strings("a", "b"))
end

LLEvents:on("link_message", function(sender, num, str, id)
    ask[str]()
end)
