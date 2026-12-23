--!strict
-- Reads the notecard "config" line by line (`name = value`, `#` starts a comment) and reads it
-- again when the inventory of the prim changes.

local NOTECARD = "config"

local settings: { [string]: string } = {}
local pending: { [string]: string } = {}
local query: uuid? = nil
local line = 1 -- notecard lines count from 1 in SLua

local function requestLine()
    query = ll.GetNotecardLine(NOTECARD, line)
end

local function load()
    if ll.GetInventoryType(NOTECARD) ~= INVENTORY_NOTECARD then
        print(`No notecard named "{NOTECARD}" in this prim.`)
        return
    end
    pending = {}
    line = 1
    requestLine()
end

LLEvents:on("dataserver", function(queryid: uuid, data: string)
    if queryid ~= query then
        return -- the answer to another request, maybe of another script of the prim
    end
    if data == EOF then
        query = nil
        settings = pending
        print(`{NOTECARD}: {line - 1} line(s) read.`)
        return
    end
    local text = string.gsub(data, "#.*$", "")
    local name, value = string.match(text, "^%s*([%w_]+)%s*=%s*(.-)%s*$")
    if name and value then
        pending[name] = value
    end
    line += 1
    requestLine()
end)

LLEvents:on("changed", function(changes: number)
    if bit32.btest(changes, CHANGED_INVENTORY) then
        load()
    end
end)

LLEvents:on("touch_start", function(events: { DetectedEvent })
    local name = settings.greeting or "Hello"
    ll.RegionSayTo(events[1]:getKey(), PUBLIC_CHANNEL, name)
end)

load()
