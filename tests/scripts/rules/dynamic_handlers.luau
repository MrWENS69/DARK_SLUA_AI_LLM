-- When the script registers handlers by a name sluaint cannot read, nothing is said about
-- missing handlers.
local wanted = { "listen", "http_request" }
for _, name in wanted do
    LLEvents:on(name, function(...)
        print(name, ...)
    end)
end
ll.Listen(5, "", NULL_KEY, "")
ll.RequestURL()
