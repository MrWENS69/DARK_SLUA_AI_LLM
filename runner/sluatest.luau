-- The library of `sluaint --test`: what a simulator does around a script, played for a test.
--
-- A test file is a Luau script. It loads scripts with test.load, sends them events, lets time
-- pass with test.advance, and checks what they did. The scripts run in Linden Lab's own SLua
-- machine (the executor and the harness of secondlife/slua): the real compiler, LLEvents,
-- LLTimers and memory limit. This library plays the rest: every ll function is recorded and
-- answered, by a small model of the world (chat, listens, link messages, notecards, HTTP,
-- permissions, linkset data) or by a default of the right type, and a test replaces any answer
-- with test.stub. Time is virtual: test.advance(60) takes no minute.

local test = {}
test.results = {}

test.OWNER = uuid("11111111-1111-4111-8111-111111111111")
test.AVATAR = uuid("22222222-2222-4222-8222-222222222222") -- somebody who is not the owner
test.OBJECT = uuid("33333333-3333-4333-8333-333333333333")

local FRAME = 1 / 45 -- seconds: a simulator runs 45 frames a second, and gives a script its timer event once a frame at most
local PATIENCE = 5 -- seconds of real time a script is given to finish what it is doing
local LIMIT = 60 -- seconds of real time a test case is given

local RETURNS = host.functions()
local DEFINITIONS = host.definitions() -- name -> { sleep, computes }
local COMPUTED = host.computed -- runner/computed.luau: the functions that only compute a result
local EVENTS = host.events()
local DEFAULTS = { integer = 0, float = 0, string = "", boolean = false, key = NULL_KEY, vector = vector(0, 0, 0), rotation = quaternion(0, 0, 0, 1) }
local RESET = "the script reset itself"

local scripts = {} -- the scripts of the running case, in the order they were loaded
local byHandle = {}
local stubs = {}
local calls = {}
local world

local function fresh()
    world = {
        listens = {}, -- { script, handle, channel, name, id, message, active }
        nextListen = 0,
        data = {}, -- linkset data: name -> value
        notecards = {}, -- name -> lines
        pending = {}, -- events waiting for the next run: { script, event, args }
        requests = {}, -- HTTP requests the scripts made
        nextKey = 0,
        urls = 0,
    }
    stubs = {}
    calls = {}
end
fresh()

-- An error of the test: it names the line of the test file that led to it, not a line of
-- this library.
local function fail(message)
    for level = 2, 30 do
        local source, line = debug.info(level, "sl")
        if source == nil then
            break
        end
        if source ~= "sluatest" and source ~= "[C]" and line and line > 0 then
            error(`{source}:{line}: {message}`, 0)
        end
    end
    error(message, 0)
end

local function newKey()
    world.nextKey += 1
    return uuid(string.format("44444444-4444-4444-8444-%012d", world.nextKey))
end

local function describe(value)
    if type(value) == "string" then
        return string.format("%q", value)
    elseif type(value) == "table" then
        local parts = {}
        for index, item in ipairs(value) do
            parts[index] = describe(item)
        end
        return "{" .. table.concat(parts, ", ") .. "}"
    end
    return tostring(value)
end

local function same(a, b)
    if a == b then
        return true
    end
    if type(a) ~= "table" or type(b) ~= "table" then
        -- a uuid and its text are the same key
        return (typeof(a) == "uuid" or typeof(b) == "uuid") and tostring(a) == tostring(b)
    end
    for key, value in a do
        if not same(value, b[key]) then
            return false
        end
    end
    for key in b do
        if a[key] == nil then
            return false
        end
    end
    return true
end

-- --- the scripts --------------------------------------------------------------------

local Script = {}
Script.__index = Script

local function queue(script, event, ...)
    table.insert(world.pending, { script = script, event = event, args = table.pack(...) })
end

-- Hands over what the machine reports: what the scripts printed, and their faults.
local function collect(events)
    for _, event in events do
        local script = event.script and byHandle[event.script]
        if event.type == "output" and script then
            table.insert(script.printed, event.text)
        elseif event.type == "fault" and script then
            if string.find(event.text, RESET, 1, true) then
                script.resets += 1
                script.restart = true
            elseif event.text == "script died" then
                script.dead = true
            else
                -- the machine calls every script lua_script: the error names the script itself
                local text = string.gsub(event.text, "lua_script:", script.name .. ":")
                script.fault = { kind = event.kind, text = text }
            end
        end
    end
end

-- Lets every script finish what it has to do, then delivers what the world owes them
-- (a dataserver answer, a link message...), until nothing is left.
local function settle()
    for _ = 1, 200 do
        local idle, events = sim:run_until_idle(PATIENCE)
        collect(events)
        if not idle then
            for _, script in scripts do
                if script.handle.status ~= "idle" and not script.dead and not script.fault then
                    fail(`{script.name} is still running after {PATIENCE} seconds: a loop that never ends?`)
                end
            end
        end
        for _, script in scripts do
            if script.restart then
                script.restart = false
                script:_forget()
                script.handle:reset()
            elseif script.fault and not script.reported then
                script.reported = true
                if not script.expectsFault then
                    fail(`{script.name} failed: {script.fault.text}`)
                end
            end
        end
        local pending = world.pending
        world.pending = {}
        local posted = false
        for _, item in pending do
            if not item.script.dead and not item.script.fault then
                item.script.handle:post(item.event, table.unpack(item.args, 1, item.args.n))
                posted = true
            end
        end
        -- a script that was reset has its top-level code to run again; one that failed or died is done
        local busy = false
        for _, script in scripts do
            local status = script.handle.status
            busy = busy or status == "running" or status == "sleeping"
        end
        if not posted and not busy then
            return
        end
    end
    fail("the scripts never settle: they keep sending each other events")
end

-- Loads a script, named by its path from the test file, and runs its top-level code.
-- options: name (how the script is called in messages), link (its link number, 1 by
-- default), memory_limit (bytes), expect_fault (the top-level code is expected to fail).
function test.load(path, options)
    options = options or {}
    local name = options.name or (string.match(path, "([^/\\]+)$") or path)
    local ok, handle = pcall(sim.spawn, sim, path, { name = name, memory_limit = options.memory_limit })
    if not ok then
        fail(tostring(handle))
    end
    local script = setmetatable({
        handle = handle, name = name, path = path, link = options.link or 1,
        printed = {}, said = {}, resets = 0, stubs = {}, started = host.clock(),
        permissions = 0, permissionsKey = NULL_KEY, attached = 0, timer = nil,
        expectsFault = options.expect_fault == true,
    }, Script)
    table.insert(scripts, script)
    byHandle[handle] = script
    settle()
    return script
end

function Script:_forget()
    for index = #world.listens, 1, -1 do
        if world.listens[index].script == self then
            table.remove(world.listens, index)
        end
    end
    self.timer = nil
    self.lastTimer = nil
    host.forget(self.handle)
    self.permissions = 0
    self.started = host.clock()
end

-- Resets the script as the owner would: its variables, listeners and timers are gone, its
-- top-level code runs again. What is in the linkset data stays.
function Script:reset()
    self:_forget()
    self.handle:reset()
    self.resets += 1
    settle()
    return self
end

-- Sends an event as the simulator would: script:post("listen", 0, "Bob", id, "hello").
-- A touch, a collision or a sensor takes a list of records: see script:touch.
-- Returns whether the script had a handler for it.
function Script:post(event, ...)
    if EVENTS[event] == nil then
        fail(`'{event}' is not an event`)
    end
    local ok, delivered = pcall(self.handle.post, self.handle, event, ...)
    if not ok then
        fail(tostring(delivered))
    end
    settle()
    return delivered
end

local FIELDS = {
    key = "Key", name = "Name", owner = "Owner", group = "Group", pos = "Pos", rot = "Rot", vel = "Vel", link = "LinkNumber",
    face = "TouchFace", st = "TouchST", uv = "TouchUV", touchpos = "TouchPos", type = "Type", grab = "Grab", rezzer = "Rezzer",
}

local function record(who, link)
    local out = { Key = test.OWNER, LinkNumber = link, TouchFace = 0, Group = false }
    if typeof(who) == "uuid" or type(who) == "string" then
        out.Key = who
    elseif type(who) == "table" then
        for key, value in who do
            out[FIELDS[key] or key] = value
        end
    end
    local owner = tostring(out.Key) == tostring(test.OWNER)
    out.Name = out.Name or (if owner then "Owner Resident" else "Other Resident")
    out.Owner = out.Owner or out.Key
    return out
end

-- An event that carries who did it: script:detected("collision_start", test.AVATAR), or a
-- table of fields (key, name, group, face, pos, link...), or several of them.
function Script:detected(event, ...)
    if EVENTS[event] ~= true then
        fail(`'{event}' does not carry detected records`)
    end
    local records = {}
    for index = 1, math.max(select("#", ...), 1) do
        records[index] = record((select(index, ...)), self.link)
    end
    -- the machine keeps the records, but hands a group test back as 0 or 1: the definitions say
    -- true or false, and 0 is true in Lua. The answer is given from here (see DetectedGroup).
    self.groups = {}
    for index, entry in records do
        self.groups[index] = entry.Group == true or entry.Group == 1
        entry.Group = if self.groups[index] then 1 else 0
    end
    return self:post(event, records)
end

-- A touch by the owner, by an avatar, or by whoever the fields describe.
function Script:touch(...)
    return self:detected("touch_start", ...)
end

-- Something said on a channel: delivered only if the script listens for it, as in-world.
-- from: the speaker (the owner by default), or { key =, name = }.
function Script:hear(channel, message, from)
    local speaker = record(from, self.link)
    for _, listen in world.listens do
        if listen.script == self and listen.active and listen.channel == channel
            and (listen.name == "" or listen.name == speaker.Name)
            and (listen.anyone or tostring(listen.id) == tostring(speaker.Key))
            and (listen.message == "" or listen.message == message) then
            return self:post("listen", channel, speaker.Name, speaker.Key, message)
        end
    end
    return false
end

-- The answer to a permission request: everything that was asked for, or the mask given.
function Script:grant(permissions)
    self.permissions = permissions or self.requested or 0
    return self:post("run_time_permissions", self.permissions)
end

-- Worn by an avatar (the owner by default), or taken off with script:detach().
function Script:attach(avatar, point)
    self.attached = point or 1
    return self:post("attach", avatar or test.OWNER)
end

function Script:detach()
    self.attached = 0
    return self:post("attach", NULL_KEY)
end

-- A request to the URL the script asked for. Returns the key the script answers to.
function Script:request(method, body)
    local id = newKey()
    self:post("http_request", id, method or "GET", body or "")
    return id
end

-- The calls the script made to an ll function, oldest first: script:calls("Say")[1].args.
function Script:calls(name)
    local found = {}
    name = string.gsub(name, "^ll%.", "")
    for _, call in calls do
        if call.script == self and call.name == name then
            table.insert(found, call)
        end
    end
    return found
end

-- What the script said, to anyone: { how = "Say", channel = 0, text = "..." }.
function Script:chat()
    return self.said
end

-- Says that the script is expected to fail: the test goes on, script.fault tells why.
function Script:expect_fault()
    self.expectsFault = true
    return self
end

function Script:memory()
    return self.handle:used_memory()
end

-- --- the world the ll functions see ---------------------------------------------------

local function say(how)
    return function(script, ...)
        local arguments = { ... }
        local entry = { how = how }
        if how == "OwnerSay" then
            entry.text = arguments[1]
        elseif how == "RegionSayTo" or how == "InstantMessage" then
            entry.to = arguments[1]
            entry.channel = if how == "RegionSayTo" then arguments[2] else nil
            entry.text = arguments[#arguments]
        else
            entry.channel, entry.text = arguments[1], arguments[2]
        end
        table.insert(script.said, entry)
    end
end

local function linkTarget(target, link, sender)
    if target == LINK_SET then
        return true
    elseif target == LINK_ALL_OTHERS then
        return link ~= sender
    elseif target == LINK_ALL_CHILDREN then
        return link > LINK_ROOT
    elseif target == LINK_THIS then
        return link == sender
    end
    return link == target
end

-- A line of a notecard, counted from 1 as a script counts them; nil when there is no such notecard.
local function notecardLine(name, index)
    local lines = world.notecards[name]
    if not lines then
        return nil
    end
    if index < 0 then
        index = #lines + 1 + index
    end
    return lines[index] or EOF
end

local function dataNames()
    local names = {}
    for name in world.data do
        table.insert(names, name)
    end
    table.sort(names)
    return names
end

local function tellData(action, name, value)
    for _, script in scripts do
        table.insert(world.pending, { script = script, event = "linkset_data", args = table.pack(action, name, value) })
    end
end

local WORLD = {
    Say = say("Say"), Whisper = say("Whisper"), Shout = say("Shout"), RegionSay = say("RegionSay"), RegionSayTo = say("RegionSayTo"),
    OwnerSay = say("OwnerSay"), InstantMessage = say("InstantMessage"),

    GetOwner = function() return test.OWNER end,
    GetCreator = function() return test.OWNER end,
    GetKey = function() return test.OBJECT end,
    GetOwnerKey = function() return test.OWNER end,
    GetObjectName = function() return "Object" end,
    GetScriptName = function(script) return script.name end,
    GetRegionName = function() return "Test Region" end,
    GetLinkNumber = function(script) return script.link end,
    GetNumberOfPrims = function()
        local highest = 1
        for _, script in scripts do
            highest = math.max(highest, script.link)
        end
        return highest
    end,
    GetDisplayName = function(_, id) return if tostring(id) == tostring(test.OWNER) then "Owner" else "Other" end,
    GetUsername = function(_, id) return if tostring(id) == tostring(test.OWNER) then "owner.resident" else "other.resident" end,
    Key2Name = function(_, id) return if tostring(id) == tostring(test.OWNER) then "Owner Resident" else "Other Resident" end,
    GetUnixTime = function() return math.floor(host.epoch + host.clock()) end,
    -- seconds since the script started, or was reset
    GetTime = function(script) return host.clock() - script.started end,

    DetectedGroup = function(script, index)
        return script.groups ~= nil and script.groups[index] == true
    end,

    Sleep = function(_, seconds) host.advance(seconds) end,
    ResetScript = function() error(RESET, 0) end,

    Listen = function(script, channel, name, id, message)
        world.nextListen += 1
        local anyone = tostring(id) == "" or tostring(id) == tostring(NULL_KEY)
        table.insert(world.listens, { script = script, handle = world.nextListen, channel = channel, name = name, id = id, anyone = anyone, message = message, active = true })
        return world.nextListen
    end,
    ListenRemove = function(_, handle)
        for index, listen in world.listens do
            if listen.handle == handle then
                table.remove(world.listens, index)
                return
            end
        end
    end,
    ListenControl = function(_, handle, active)
        for _, listen in world.listens do
            if listen.handle == handle then
                listen.active = active == true or active == 1
            end
        end
    end,

    -- the timer of ported scripts (llcompat.SetTimerEvent): LLTimers asks for its own, see nextTimer
    SetTimerEvent = function(script, interval)
        script.timer = if interval > 0 then { interval = interval, due = host.clock() + interval } else nil
    end,

    MessageLinked = function(sender, target, num, str, id)
        for _, script in scripts do
            if linkTarget(target, script.link, sender.link) then
                queue(script, "link_message", sender.link, num, str, id)
            end
        end
    end,

    RequestPermissions = function(script, agent, permissions)
        script.requested, script.permissionsKey = permissions, agent
    end,
    GetPermissions = function(script) return script.permissions end,
    GetPermissionsKey = function(script) return script.permissionsKey end,
    GetAttached = function(script) return script.attached end,

    GetInventoryType = function(_, name)
        return if world.notecards[name] then INVENTORY_NOTECARD else INVENTORY_NONE
    end,
    GetNotecardLine = function(script, name, index)
        local id = newKey()
        local line = notecardLine(name, index)
        if line ~= nil then
            queue(script, "dataserver", id, line)
        end
        return id
    end,
    GetNotecardLineSync = function(_, name, index)
        return notecardLine(name, index) or NAK
    end,
    GetNumberOfNotecardLines = function(script, name)
        local id = newKey()
        if world.notecards[name] then
            queue(script, "dataserver", id, tostring(#world.notecards[name]))
        end
        return id
    end,

    HTTPRequest = function(script, url, parameters, body)
        local id = newKey()
        table.insert(world.requests, { script = script, id = id, url = url, parameters = parameters, body = body })
        return id
    end,
    RequestURL = function(script)
        local id = newKey()
        world.urls += 1
        script.url = `https://simhost.example/cap/{world.urls}`
        queue(script, "http_request", id, URL_REQUEST_GRANTED, script.url)
        return id
    end,
    ReleaseURL = function(script) script.url = nil end,

    -- the linkset data: every change is told to the scripts with a linkset_data event
    LinksetDataWrite = function(_, name, value)
        if name == "" then
            return LINKSETDATA_ENOKEY
        elseif value == "" then
            if world.data[name] == nil then
                return LINKSETDATA_NOTFOUND
            end
            world.data[name] = nil
            tellData(LINKSETDATA_DELETE, name, "")
            return LINKSETDATA_OK
        elseif world.data[name] == value then
            return LINKSETDATA_NOUPDATE
        end
        world.data[name] = value
        tellData(LINKSETDATA_UPDATE, name, value)
        return LINKSETDATA_OK
    end,
    LinksetDataRead = function(_, name) return world.data[name] or "" end,
    LinksetDataDelete = function(_, name)
        if world.data[name] == nil then
            return LINKSETDATA_NOTFOUND
        end
        world.data[name] = nil
        tellData(LINKSETDATA_DELETE, name, "")
        return LINKSETDATA_OK
    end,
    LinksetDataReset = function()
        world.data = {}
        tellData(LINKSETDATA_RESET, "", "")
    end,
    LinksetDataCountKeys = function() return #dataNames() end,
    LinksetDataListKeys = function(_, first, count)
        local names = dataNames()
        if first < 0 then
            first = #names + 1 + first
        end
        local keys = {}
        for index = math.max(first, 1), if count < 1 then #names else math.min(#names, first + count - 1) do
            table.insert(keys, names[index])
        end
        return keys
    end,
}

-- Every call a script makes to an ll function comes here: it is recorded, then answered by the
-- stub of the test, by the world above, or by a default of the type the function returns. The
-- positions count from 1 for ll and for llcompat (src/bridge.cpp).
local function dispatch(name, returns, handle, ...)
    local script = byHandle[handle]
    if not script then
        error(`ll.{name} was called by a script the test did not load`, 0)
    end
    local arguments = { ... }
    -- a table with named fields does not cross by itself: it takes its place back here
    for position, dictionary in host.dictionaries() do
        arguments[position] = dictionary
    end
    local count = select("#", ...)
    local answer = script.stubs[name]
    if answer == nil then
        answer = stubs[name]
    end
    if answer == nil and COMPUTED[name] then
        return COMPUTED[name](table.unpack(arguments, 1, count)) -- not recorded: it does nothing
    end
    table.insert(calls, { script = script, name = name, args = arguments, time = host.clock() })
    if answer == nil then
        answer = WORLD[name]
    end
    if answer == nil and DEFINITIONS[name] and DEFINITIONS[name].computes then
        error(`ll.{name} is not computed by the test library: give its answer with test.stub`, 0)
    end
    local result = answer
    if type(answer) == "function" then
        result = answer(script, table.unpack(arguments, 1, count))
    end
    if result == nil and returns ~= "" then
        result = if returns == "list" then {} else DEFAULTS[returns]
    end
    return result
end

-- The functions the machine implements itself keep their own code: part of the list, string and
-- maths helpers, the ones that read a detected record (the machine holds the records), and the
-- ones that are about the script and not about the world.
local OWN = { Die = true, GetUsedMemory = true, GetFreeMemory = true }
local PLAYED = {}
for name, returns in RETURNS do
    local own = ll[name] ~= nil or OWN[name] or string.sub(name, 1, 8) == "Detected"
    if WORLD[name] or not own then -- what the world above answers is always asked here
        PLAYED[name] = true
        host.played(name)
        sim:define(name, function(handle, ...)
            return dispatch(name, returns, handle, ...)
        end)
    end
end

local function stubbable(name)
    name = string.gsub(name, "^ll%.", "")
    if RETURNS[name] == nil then
        fail(`ll.{name} is not a function`)
    elseif not PLAYED[name] then
        fail(`ll.{name} is computed by the SLua machine: its answer cannot be replaced`)
    end
    return name
end

-- --- what a test says ------------------------------------------------------------------

-- Replaces the answer of an ll function for every script, or for one with script:stub. The
-- answer is a value, or a function(script, ...) of the arguments of the call. nil puts the
-- default back.
function test.stub(name, answer)
    stubs[stubbable(name)] = answer
end

function Script:stub(name, answer)
    self.stubs[stubbable(name)] = answer
    return self
end

-- The calls made to an ll function by any script, oldest first.
function test.calls(name)
    local found = {}
    name = string.gsub(name, "^ll%.", "")
    for _, call in calls do
        if call.name == name then
            table.insert(found, call)
        end
    end
    return found
end

-- Puts a notecard in the object: test.notecard("config", "a = 1\nb = 2"), or a table of lines.
function test.notecard(name, content)
    world.notecards[name] = if type(content) == "table" then content else string.split(content, "\n")
end

-- The HTTP requests the scripts made, oldest first: { script, id, url, parameters, body }.
function test.requests()
    return world.requests
end

-- Answers an HTTP request: test.respond(test.requests()[1], 200, '{"ok":true}').
function test.respond(request, status, body, metadata)
    return request.script:post("http_response", request.id, status or 200, metadata or {}, body or "")
end

-- What is stored in the linkset data, by name.
function test.data()
    return world.data
end

function test.time()
    return host.clock()
end

-- How long, in real seconds, a script may take to finish what it is doing before the test
-- says that it never ends (5 by default).
function test.patience(seconds)
    PATIENCE = seconds
end

-- How long, in real seconds, a test case may take before it is stopped (60 by default): a
-- test that loops for ever fails, and the next ones run.
function test.limit(seconds)
    LIMIT = seconds
    host.limit(LIMIT)
end

-- When a script next gets a timer event: for its LLTimers (the machine says when) or for the
-- timer of a ported script, and no sooner than a frame after the last one.
local function nextTimer(script)
    if script.dead or script.fault then
        return nil
    end
    local at = host.wake(script.handle)
    if script.timer and (at == nil or script.timer.due < at) then
        at = script.timer.due
    end
    if at and script.lastTimer then
        at = math.max(at, script.lastTimer + FRAME)
    end
    return at
end

-- Lets time pass. The clock goes from one timer to the next: each fires at the time it was
-- set for, in order, as it would in-world, and a year takes no longer than its timers. A
-- script that waits with ll.Sleep is not woken early.
function test.advance(seconds)
    local finish = host.clock() + seconds
    while true do
        local due = math.huge
        for _, script in scripts do
            due = math.min(due, nextTimer(script) or math.huge)
        end
        if due > finish then
            break
        end
        local now = host.at(due)
        for _, script in scripts do
            if (nextTimer(script) or math.huge) <= now then
                host.forget(script.handle) -- LLTimers asks again once it has run
                if script.timer and script.timer.due <= now then
                    script.timer.due = math.max(script.timer.due + script.timer.interval, now)
                end
                script.lastTimer = now
                script.handle:post("timer")
            end
        end
        settle()
    end
    host.at(finish)
end

function test.equal(actual, expected, what)
    if not same(actual, expected) then
        fail(`{if what then what .. ": " else ""}expected {describe(expected)}, got {describe(actual)}`)
    end
end

function test.ok(condition, what)
    if not condition then
        fail(what or "the condition is false")
    end
end

-- The function must raise an error; its message is returned, and must contain `text` if given.
function test.fails(action, text)
    local ok, message = pcall(action)
    if ok then
        fail("an error was expected, there was none")
    end
    if text and not string.find(tostring(message), text, 1, true) then
        fail(`an error containing {describe(text)} was expected, got {describe(tostring(message))}`)
    end
    return tostring(message)
end

local function clear()
    for _, script in scripts do
        host.forget(script.handle)
        pcall(script.handle.remove, script.handle)
    end
    scripts, byHandle = {}, {}
    fresh()
end

-- One test: a name and what it does. Each starts from an empty world, and the others run
-- whatever happens to it.
function test.case(name, action)
    clear()
    host.limit(LIMIT)
    local ok, message = xpcall(action, function(problem)
        return tostring(problem)
    end)
    host.limit(LIMIT)
    table.insert(test.results, { name = name, passed = ok, message = if ok then "" else message })
    clear()
end

-- What `sluaint --run` does: starts a script and says what it did.
function test.smoke(path)
    local script = test.load(path, { expect_fault = true })
    test.advance(1)
    for _, line in script.printed do
        print(line)
    end
    for _, entry in script.said do
        print(`ll.{entry.how}: {entry.text}`)
    end
    local names, counts = {}, {}
    for _, call in calls do
        if counts[call.name] == nil then
            table.insert(names, call.name)
            counts[call.name] = 0
        end
        counts[call.name] += 1
    end
    table.sort(names)
    for index, name in names do
        names[index] = if counts[name] > 1 then `ll.{name} x{counts[name]}` else `ll.{name}`
    end
    print(`calls: {if #names > 0 then table.concat(names, ", ") else "none"}`)
    print(`memory: {script:memory()} bytes`)
    if script.fault then
        error(script.fault.text, 0)
    end
end

host.limit(LIMIT)
_G.test = test
