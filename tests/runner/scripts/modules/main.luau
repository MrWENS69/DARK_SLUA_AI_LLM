-- A script in several files: a counter two modules share, an alias, a folder.
local counter = require("counter.luau")
local user = require("./lib/user")
local tools = require("tools")
local aliased = require("@shared/user")

counter.add()
user.count()
print("count", counter.value(), "one module:", user == aliased, tools.name)
print("globals", leaked, tools.sees("mine"))
mine = "of the script"

LLEvents:on("touch_start", function(events)
    user.fail(events)
end)
