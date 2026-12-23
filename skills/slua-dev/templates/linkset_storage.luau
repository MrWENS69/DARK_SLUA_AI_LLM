--!strict
-- Keeps its state in the linkset data, which survives a script reset: a visitor counter stored
-- as one JSON value. ll.LinksetDataRead answers "" for a key that is not there, and "" is true
-- in Lua: compare it.

local KEY = "visits"

type Visits = { total: number, last: string }

local function read(): Visits
    local stored = ll.LinksetDataRead(KEY)
    if stored ~= "" then
        local ok, value = pcall(lljson.decode, stored)
        if ok and type(value) == "table" and type(value.total) == "number" then
            return { total = value.total, last = tostring(value.last or "") }
        end
    end
    return { total = 0, last = "" }
end

local function write(visits: Visits)
    local status = ll.LinksetDataWrite(KEY, lljson.encode(visits))
    if status ~= LINKSETDATA_OK and status ~= LINKSETDATA_NOUPDATE then
        print(`The linkset data refused the value: status {status}.`)
    end
end

LLEvents:on("touch_start", function(events: { DetectedEvent })
    local visits = read()
    for _, event in events do
        visits.total += 1
        visits.last = event:getName()
    end
    write(visits)
    ll.SetText(`{visits.total} visit(s), last: {visits.last}`, vector(1, 1, 1), 1)
end)
