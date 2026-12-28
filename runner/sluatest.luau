-- The library of `sluaint --test`: what a test says, and what happens to the scripts it loads.
--
-- A test file is a Luau script. It loads scripts with test.load, sends them events, lets time
-- pass with test.advance, and checks what they did. The scripts run in Linden Lab's own SLua
-- machine (the executor and the harness of secondlife/slua): the real compiler, LLEvents,
-- LLTimers and memory limit. The rest is played: runner/world.luau answers the ll functions that
-- act on the world or read it, runner/computed.luau the ones that only compute, and a test
-- replaces any of these answers with test.stub. Time is virtual: test.advance(60) takes no minute.

local world = host.world -- runner/world.luau
local COMPUTED = host.computed -- runner/computed.luau

local test = {}
test.results = {}

test.OWNER = world.OWNER
test.AVATAR = world.AVATAR -- somebody who is not the owner
test.OBJECT = world.OBJECT -- the object the scripts are in, unless a test says otherwise

local FRAME = 1 / 45 -- seconds: a simulator runs 45 frames a second, and gives a script its timer event once a frame at most
local ROUNDS = 10000 -- deliveries of events before the scripts are said to go on for ever
local PATIENCE = 5 -- seconds of real time a script is given to finish what it is doing
local LIMIT = 60 -- seconds of real time a test case is given
local MEMORY = 131072 -- bytes: what a script has, unless a test says otherwise

local RETURNS = host.functions()
local DEFINITIONS = host.definitions() -- name -> { sleep, computes }
local EVENTS = host.events()
local DEFAULTS = { integer = 0, float = 0, string = "", boolean = false, key = NULL_KEY, vector = vector(0, 0, 0), rotation = quaternion(0, 0, 0, 1) }

local byHandle = {}
local stubs = {}
local calls = {}
local strict = false -- see test.strict
-- Filled below, once the functions to play are known. The harness clones it at spawn.
local OVERRIDES = {}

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

local function describe(value)
    if type(value) == "string" then
        return '"' .. string.gsub(value, '[%c"\\]', function(character)
            return ({ ["\n"] = "\\n", ["\t"] = "\\t", ["\r"] = "\\r", ['"'] = '\\"', ["\\"] = "\\\\" })[character]
                or string.format("\\%d", string.byte(character))
        end) .. '"'
    elseif type(value) == "table" then
        local parts = {}
        for index, item in ipairs(value) do
            parts[index] = describe(item)
        end
        return "{" .. table.concat(parts, ", ") .. "}"
    end
    return tostring(value)
end
world.describe = describe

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

-- Hands over what the machine reports: what the scripts printed, and their faults.
local function collect(events)
    for _, event in events do
        local script = event.script and byHandle[event.script]
        if event.type == "output" and script then
            table.insert(script.printed, event.text)
        elseif event.type == "fault" and script then
            if string.find(event.text, world.RESET, 1, true) then
                script.restart = true
            elseif event.text == "script died" then
                script.object.alive = false -- ll.Die takes the object and every script in it
                for _, other in world.scripts do
                    other.dead = other.dead or other.object == script.object
                end
            else
                -- the machine calls every script lua_script: the error names the script itself
                -- and, in a script written with its modules, the file each line comes from
                local text = string.gsub(event.text, "lua_script:(%d+)", function(line)
                    local file, own = host.place(script.path, tonumber(line))
                    if not file then
                        return `{script.name}:{line}`
                    end
                    return if own then `{if file == script.file then script.name else file}:{own}` else file
                end)
                script.fault = { kind = event.kind, text = text }
            end
        end
    end
end

local function over(script)
    return script.dead or script.fault or script.stopped
end

-- The fields of a test as the record the machine hands over with an event.
local FIELDS = {
    key = "Key", name = "Name", owner = "Owner", pos = "Pos", rot = "Rot", vel = "Vel", link = "LinkNumber",
    face = "TouchFace", st = "TouchST", uv = "TouchUV", touchpos = "TouchPos", type = "Type", grab = "Grab", rezzer = "Rezzer",
}

-- An avatar as a test names one: nobody (the owner), a key, an avatar of test.avatar, or fields.
local function resolve(who)
    if who == nil then
        who = test.OWNER
    end
    local key = if type(who) == "table" then who.key or test.OWNER else who
    local known = world.avatarOf(key)
    local out = { key = key, name = "Other Resident", pos = vector(128, 128, 25), group = NULL_KEY }
    for _, source in { known or {}, if type(who) == "table" then who else {} } do
        for name, value in source do
            out[name] = value
        end
    end
    return out
end

-- The record of an avatar or of an object ({ object = }), and whether its group is the one of
-- the object of the script.
local function record(script, who)
    if type(who) == "table" and who.object then
        local object = who.object
        return {
            Key = object.key, Name = object.name, Owner = object.owner, Pos = object.pos, Rot = object.rot, Type = PASSIVE, LinkNumber = 0,
        }, world.groupOf(script, object.group)
    end
    local person = resolve(if type(who) == "table" and who.who then who.who else who)
    local out = { LinkNumber = world.linkOf(script), TouchFace = 0, Type = AGENT }
    for name, field in FIELDS do
        if person[name] ~= nil then
            out[field] = person[name]
        end
    end
    out.Owner = out.Owner or out.Key
    local group = person.group
    return out, if type(group) == "boolean" then group else world.groupOf(script, group)
end

-- Hands an event to a script. Returns whether it has a handler for it.
local function deliver(script, item)
    if item.records then
        -- the machine keeps the records, but hands a group test back as 0 or 1: the definitions
        -- say true or false, and 0 is true in Lua. The world answers it (see DetectedGroup).
        local records = {}
        script.groups = {}
        for index, who in item.records do
            records[index], script.groups[index] = record(script, who)
        end
        return pcall(script.handle.post, script.handle, item.event, records)
    end
    return pcall(script.handle.post, script.handle, item.event, table.unpack(item.args, 1, item.args.n))
end

-- Lets every script finish what it has to do, then delivers what the world owes them (a
-- dataserver answer, a link message, something said...), until nothing is left.
local function settle()
    for _ = 1, ROUNDS do
        local idle, events = sim:run_until_idle(PATIENCE)
        collect(events)
        if not idle then
            for _, script in world.scripts do
                if script.handle.status ~= "idle" and not over(script) then
                    fail(`{script.name} is still running after {PATIENCE} seconds: a loop that never ends?`)
                end
            end
        end
        local restarted = false
        for _, script in world.scripts do
            if script.restart then
                script.restart = false
                script.fault, script.reported = nil, nil
                script.resets += 1
                world.forget(script)
                script.handle:reset()
                restarted = true
            elseif script.fault and not script.reported then
                script.reported = true
                if not script.expectsFault then
                    fail(`{script.name} failed: {script.fault.text}`)
                end
            end
        end
        local posted = restarted
        if not restarted then
            for _, item in world.take() do
                if not over(item.script) then
                    deliver(item.script, item)
                end
                posted = true
            end
        end
        if not posted and not world.handleRequests() then
            return
        end
    end
    fail("the scripts never settle: they keep sending each other events")
end

-- Loads a script, named by its path from the test file, and runs its top-level code.
-- options: object (of test.object), name (how the script is called), link (its link number, 1 by
-- default), memory_limit (bytes), expect_fault (the top-level code is expected to fail).
function test.load(path, options)
    options = options or {}
    local name = options.name or (string.match(path, "([^/\\]+)$") or path)
    local ok, handle = pcall(sim.spawn, sim, path, { name = name, memory_limit = options.memory_limit, overrides = OVERRIDES })
    if not ok then
        fail(tostring(handle))
    end
    local script = setmetatable({
        handle = handle, name = name, path = path, file = string.match(path, "([^/\\]+)$") or path, index = #world.scripts + 1,
        object = options.object or world.objects[1], link = options.link or 1,
        printed = {}, said = {}, resets = 0, stubs = {}, memoryLimit = options.memory_limit or MEMORY,
        expectsFault = options.expect_fault == true,
    }, Script)
    byHandle[handle] = script
    table.insert(world.scripts, script)
    world.item(script.object, name, INVENTORY_SCRIPT)
    world.forget(script)
    settle()
    return script
end

-- Resets the script as the owner would: its variables, listeners and timers are gone, its
-- top-level code runs again. What is in the linkset data stays.
function Script:reset()
    self.restart = true
    settle()
    return self
end

-- Sends an event as the simulator would: script:post("listen", 0, "Bob", id, "hello").
-- A touch, a collision or a sensor takes records: see script:touch and script:detected.
-- Returns whether the script had a handler for it.
function Script:post(event, ...)
    if EVENTS[event] == nil then
        fail(`'{event}' is not an event`)
    elseif over(self) then
        return false
    end
    local ok, delivered = deliver(self, { event = event, args = table.pack(...) })
    if not ok then
        fail(tostring(delivered))
    end
    settle()
    return delivered
end

-- An event that carries who did it: script:detected("collision_start", test.AVATAR), or a
-- table of fields (key, name, group, face, pos, link...), or several of them.
function Script:detected(event, ...)
    if EVENTS[event] ~= true then
        fail(`'{event}' does not carry detected records`)
    elseif over(self) then
        return false
    end
    local records = {}
    for index = 1, math.max(select("#", ...), 1) do
        local who = select(index, ...)
        records[index] = { who = resolve(who) }
    end
    local ok, delivered = deliver(self, { event = event, records = records })
    if not ok then
        fail(tostring(delivered))
    end
    settle()
    return delivered
end

-- The same people through several events in a row. Returns whether one of them was handled.
local function through(script, events, ...)
    local handled = false
    for _, event in events do
        handled = script:detected(event, ...) or handled
    end
    return handled
end

-- A click by the owner, by an avatar, or by whoever the fields describe: touch_start, touch and
-- touch_end.
function Script:touch(...)
    return through(self, { "touch_start", "touch", "touch_end" }, ...)
end

-- Somebody runs into the object: collision_start, collision and collision_end.
function Script:collide(...)
    return through(self, { "collision_start", "collision", "collision_end" }, ...)
end

-- An event of the object, for every script in it. Returns whether this one has a handler.
local function tell(script, event, ...)
    if over(script) then
        return false
    end
    for _, other in world.scripts do
        if other ~= script and other.object == script.object then
            world.queue(other, event, ...)
        end
    end
    return script:post(event, ...)
end

-- Something said on a channel by an avatar (the owner by default): the script receives it only if
-- it listens for it, as in-world. Returns whether it did. test.say speaks to every script.
function Script:hear(channel, message, from)
    local speaker = resolve(from)
    if over(self) or not world.hears(self, channel, speaker.name, speaker.key, message) then
        return false
    end
    return self:post("listen", channel, speaker.name, speaker.key, message)
end

-- The answer to a permission request: everything that was asked for, or the mask given.
function Script:grant(permissions)
    return self:post("run_time_permissions", world.grant(self, permissions or self.requested or 0))
end

-- Worn by an avatar (the owner by default), or taken off with script:detach().
function Script:attach(who, point)
    local avatar = resolve(who)
    self.object.attached, self.object.wearer, self.object.owner = point or 1, avatar.key, avatar.key
    return tell(self, "attach", avatar.key)
end

function Script:detach()
    self.object.attached, self.object.wearer = 0, nil
    return tell(self, "attach", NULL_KEY)
end

-- The object is rezzed again, with a start parameter and a start string: its URLs are lost.
function Script:rez(parameter, text)
    self.object.start, self.object.start_string = parameter or 0, text or ""
    for _, script in world.scripts do
        if script.object == self.object then
            world.dropURLs(script)
        end
    end
    return tell(self, "on_rez", self.object.start)
end

-- Something changed: script:changed(CHANGED_INVENTORY). A new region, or its restart, takes the
-- URLs of the object away.
function Script:changed(flags)
    if bit32.btest(flags, bit32.bor(CHANGED_REGION, CHANGED_REGION_START)) then
        for _, script in world.scripts do
            if script.object == self.object then
                world.dropURLs(script)
            end
        end
    end
    return tell(self, "changed", flags)
end

-- An avatar (the owner by default) pays the object.
function Script:pay(amount, who)
    return tell(self, "money", resolve(who).key, amount)
end

-- A request to the URL the script asked for. options: path, query, headers. Returns the key the
-- script answers to, and its answer: { status, body, content_type }, status nil when it gave none.
function Script:request(method, body, options)
    if not self.url then
        fail(`{self.name} has no URL: it did not ask for one, or it lost it`)
    end
    local id, answer = world.receive(self, method or "GET", body or "", options or {})
    settle()
    return id, answer
end

-- The calls the script made to an ll function, oldest first: script:calls("Say")[1].args.
function Script:calls(name)
    local found = {}
    for _, call in test.calls(name) do
        if call.script == self then
            table.insert(found, call)
        end
    end
    return found
end

-- What the script said, to anyone: { how = "Say", channel = 0, text = "...", to = key }. What the
-- simulator shouts about a wrong call is there too, with how = "debug".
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

-- --- the ll functions -------------------------------------------------------------------------

-- What a script gets from a function nobody plays: something of the type it returns.
local function default(name, returns)
    if returns == "" then
        return nil
    elseif DEFINITIONS[name] and DEFINITIONS[name].computes then
        error(`ll.{name} is not computed by the test library: give its answer with test.stub`, 0)
    elseif strict then
        error(`ll.{name} is not played by the test library, and the test is strict: give its answer with test.stub`, 0)
    end
    return if returns == "list" then {} else DEFAULTS[returns]
end

-- Every call a script makes to an ll function comes here: it is recorded, then answered by the
-- stub of the test, by the world, or by a default. The positions count from 1 for ll and for
-- llcompat (src/bridge.cpp). The script then waits as long as the simulator makes it wait.
local function dispatch(name, returns, handle, ...)
    local script = byHandle[handle]
    if not script then
        error(`ll.{name} was called by a script the test did not load`, 0)
    end
    local arguments, count = { ... }, select("#", ...)
    -- a table with named fields does not cross by itself: it takes its place back here
    for position, dictionary in host.dictionaries() do
        arguments[position] = dictionary
    end
    local answer = script.stubs[name]
    if answer == nil then
        answer = stubs[name]
    end
    if answer == nil and COMPUTED[name] then
        return COMPUTED[name](table.unpack(arguments, 1, count)) -- not recorded: it does nothing
    end
    table.insert(calls, { script = script, name = name, args = arguments, time = host.clock() })
    if answer == nil then
        answer = world.functions[name]
    end
    local result = answer
    if type(answer) == "function" then
        result = answer(script, table.unpack(arguments, 1, count))
    elseif answer == nil then
        result = default(name, returns)
    end
    if result == nil and returns ~= "" then
        result = if returns == "list" then {} else DEFAULTS[returns]
    end
    local sleep = DEFINITIONS[name] and DEFINITIONS[name].sleep
    if sleep then
        host.advance(sleep)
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
    if world.functions[name] or not own then -- what the world answers is always asked here
        PLAYED[name] = true
        host.played(name)
        OVERRIDES[name] = function(handle, ...)
            return dispatch(name, returns, handle, ...)
        end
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

-- From here to the end of the case, a function that returns something and that neither the
-- library nor the test answers is an error, not a default.
function test.strict()
    strict = true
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

-- An avatar of the region: test.avatar("Jane Doe", { group = key, pos = vector(130, 128, 25) }).
-- Fields: key, username, display_name, group, pos, online.
function test.avatar(name, fields)
    return world.avatar(name, fields)
end

-- Another object, for test.load(path, { object = ... }): test.object({ name = "Lamp" }). Fields:
-- key, name, desc, owner, group, pos, rot, scale, prims. Without fields, the object the scripts
-- are in by default. What it has can be read and changed: object.desc = "debug".
function test.object(fields)
    return if fields == nil then world.objects[1] else world.object(fields)
end

-- The prim of an object with that link number (the root of the default object without any): what
-- it looks like can be read and changed. Fields: key, name, desc, pos and rot (from the root for a
-- child), scale, text, text_color, text_alpha, sides, faces, where faces[0] is the first one, with
-- color, alpha, texture, repeats, offsets, rotation, fullbright, glow, shiny, bump. Every other
-- parameter goes through prim:set({ PRIM_... }) and prim:get({ PRIM_... }).
function test.prim(link, object)
    object, link = object or world.objects[1], link or 1
    local count = world.prims(object)
    if link > count then -- a prim made here would have seen nothing of what the script did
        error(`there is no prim {link}: the object has {count}. Give it more before the script runs, test.object().prims = {link}`, 2)
    end
    return world.prim(object, link)
end

-- The objects, the default one first, with the ones the scripts rezzed.
function test.objects()
    return world.objects
end

-- Puts a notecard in the object: test.notecard("config", "a = 1\nb = 2"), or a table of lines.
-- options: object, and cached = true for one ll.GetNotecardLineSync reads at once; it answers NAK
-- for another one, until a script read it with ll.GetNotecardLine.
function test.notecard(name, content, options)
    options = options or {}
    world.item(options.object or world.objects[1], name, INVENTORY_NOTECARD, {
        lines = if type(content) == "table" then content else string.split(content, "\n"),
        cached = options.cached == true,
    })
end

-- Puts another item in the object: test.item("ball", INVENTORY_OBJECT).
function test.item(name, kind, options)
    world.item(options and options.object or world.objects[1], name, kind)
end

-- An avatar (the owner by default) says something, twenty metres around: every script that
-- listens for it receives it. Returns how many did.
function test.say(channel, message, who)
    local speaker = resolve(who)
    local count = world.carry(channel, speaker.name, speaker.key, message, { range = 20, from = speaker.pos })
    settle()
    return count
end

-- Everything that was said, by any script, oldest first: see script:chat.
function test.chat()
    return world.chat
end

-- The dialog an avatar (the owner by default) has on the screen, the last one shown, or nil:
-- { script, to, text, buttons, channel }, textbox = true for one of ll.TextBox.
function test.dialog(who)
    local key = tostring(resolve(who).key)
    for index = #world.dialogs, 1, -1 do
        local dialog = world.dialogs[index]
        if tostring(dialog.to) == key and not dialog.closed then
            return dialog
        end
    end
    return nil
end

local function reply(who, textbox, text)
    local avatar = resolve(who)
    local dialog = test.dialog(who)
    if not dialog or dialog.textbox ~= textbox then
        fail(`{avatar.name} has no {if textbox then "text box" else "dialog"} on the screen`)
    end
    if not textbox and not table.find(dialog.buttons, text) then
        fail(`the dialog has no button {describe(text)}, it has {describe(dialog.buttons)}`)
    end
    dialog.closed = true
    local count = world.carry(dialog.channel, avatar.name, avatar.key, text, { range = 20, from = dialog.script.object.pos })
    settle()
    return count > 0
end

-- An avatar (the owner by default) clicks a button of the dialog on the screen, or fills the text
-- box in. Returns whether a script was still listening.
function test.click(button, who)
    return reply(who, false, button)
end

function test.enter(text, who)
    return reply(who, true, text)
end

-- How the requests for permissions are answered from here on: true grants what is asked, false
-- refuses, a function(agent, permissions) returns the mask. Without it, the test answers with
-- script:grant.
function test.permissions(answer)
    world.answers = answer
end

-- The HTTP requests the scripts made, oldest first: { script, id, url, method, headers,
-- mimetype, parameters, body, response }.
function test.requests()
    return world.requests
end

-- Answers an HTTP request: test.respond(test.requests()[1], 200, '{"ok":true}').
function test.respond(request, status, body, metadata)
    if request.response then
        fail(`the request to {request.url} was already answered`)
    end
    world.respond(request, status or 200, body or "", metadata)
    settle()
end

-- Answers every HTTP request from here on: function(request) returns the status and the body, or
-- nothing to leave the request without an answer.
function test.http(handler)
    world.handler = handler
    settle()
end

-- What is stored in the linkset data, by name, protected entries left out.
function test.data(object)
    return (object or world.objects[1]).data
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
    local at = host.wake(script.handle)
    if script.timer and (at == nil or script.timer.due < at) then
        at = script.timer.due
    end
    if at and script.lastTimer then
        at = math.max(at, script.lastTimer + FRAME)
    end
    return at or math.huge
end

-- Lets time pass. The clock goes from one timer or sensor to the next: each fires at the time it
-- was set for, in order, as it would in-world, and a year takes no longer than its timers. A
-- script that waits with ll.Sleep is not woken early.
function test.advance(seconds)
    local finish = host.clock() + seconds
    while true do
        local due = math.huge
        for _, script in world.scripts do
            if not over(script) then
                due = math.min(due, nextTimer(script), if script.sensor then script.sensor.due else math.huge)
            end
        end
        if due > finish then
            break
        end
        local now = host.at(due)
        for _, script in world.scripts do
            if not over(script) then
                if nextTimer(script) <= now then
                    host.forget(script.handle) -- LLTimers asks again once it has run
                    if script.timer and script.timer.due <= now then
                        script.timer.due = math.max(script.timer.due + script.timer.interval, now)
                    end
                    script.lastTimer = now
                    world.queue(script, "timer")
                end
                if script.sensor and script.sensor.due <= now then
                    script.sensor.due = now + script.sensor.rate
                    world.scan(script, script.sensor)
                end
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

-- --- what a script did, checked: a failure says what it did instead --------------------------------

local function list(entries, tell)
    local out = {}
    for index = math.max(#entries - 9, 1), #entries do
        table.insert(out, tell(entries[index]))
    end
    return if #out == 0 then "nothing" else (if #entries > #out then "... " else "") .. table.concat(out, "; ")
end

local function line(entry)
    return `{entry.how}{if entry.channel then ` {entry.channel}` else ""} {describe(entry.text)}`
end

local function contains(text, wanted, exact)
    return wanted == nil or text == wanted or (not exact and string.find(text, wanted, 1, true) ~= nil)
end

local function lineOf(script, text, options)
    options = options or {}
    for _, entry in script.said do
        if contains(entry.text, text, options.exact) and (options.how == nil or entry.how == options.how)
            and (options.channel == nil or entry.channel == options.channel)
            and (options.to == nil or same(entry.to, resolve(options.to).key)) then
            return entry
        end
    end
    return nil
end

-- The script said something that contains the text. options: channel, to (an avatar), how ("Say",
-- "OwnerSay"...), exact = true for the whole text. Returns the line.
function Script:expect_said(text, options)
    return lineOf(self, text, options) or fail(`{self.name} did not say {describe(text)}; it said {list(self.said, line)}`)
end

function Script:expect_not_said(text, options)
    local entry = lineOf(self, text, options)
    if entry then
        fail(`{self.name} said {line(entry)}`)
    end
end

-- An avatar (options.to, the owner by default) has a dialog of the script on the screen. options:
-- text (part of its text), buttons. Returns the dialog.
function Script:expect_dialog(options)
    options = options or {}
    local dialog = test.dialog(options.to)
    if not dialog or dialog.script ~= self then
        fail(`{resolve(options.to).name} has no dialog of {self.name} on the screen`)
    end
    if not contains(dialog.text, options.text) then
        fail(`the dialog says {describe(dialog.text)}, not {describe(options.text)}`)
    elseif options.buttons and not same(dialog.buttons, options.buttons) then
        fail(`the dialog has the buttons {describe(dialog.buttons)}, not {describe(options.buttons)}`)
    end
    return dialog
end

function Script:expect_no_dialog(who)
    local dialog = test.dialog(who)
    if dialog and dialog.script == self then
        fail(`{resolve(who).name} has a dialog on the screen: {describe(dialog.text)}`)
    end
end

-- The script called an ll function, with these first arguments if they are given. Returns the call.
function Script:expect_call(name, ...)
    local wanted, made = { ... }, self:calls(name)
    for _, call in made do
        local good = true
        for index = 1, #wanted do
            good = good and same(call.args[index], wanted[index])
        end
        if good then
            return call
        end
    end
    return fail(`{self.name} did not call ll.{name}{if #wanted > 0 then ` with {describe(wanted)}` else ""}; its calls: {list(made, function(call)
        return describe(call.args)
    end)}`)
end

function Script:expect_no_call(name)
    local call = self:calls(name)[1]
    if call then
        fail(`{self.name} called ll.{name} with {describe(call.args)}`)
    end
end

-- The script listens, on that channel if it is given.
function Script:expect_listening(channel)
    local channels = {}
    for _, listen in self.listens do
        if listen.active and (channel == nil or listen.channel == channel) then
            return
        end
        table.insert(channels, tostring(listen.channel))
    end
    fail(`{self.name} does not listen{if channel then ` on {channel}` else ""}; it has {if #channels == 0 then "no listener" else "listeners on " .. table.concat(channels, ", ")}`)
end

function Script:expect_no_listener()
    if #self.listens > 0 then
        fail(`{self.name} still has {#self.listens} listener(s), the first on {self.listens[1].channel}`)
    end
end

-- The script sent an HTTP request. options: url and body (part of them), method. Returns it.
function Script:expect_request(options)
    options = options or {}
    local made = {}
    for _, request in world.requests do
        if request.script == self then
            if contains(request.url, options.url) and contains(request.body, options.body) and (options.method == nil or options.method == request.method) then
                return request
            end
            table.insert(made, request)
        end
    end
    return fail(`{self.name} did not send such a request; it sent {list(made, function(request)
        return `{request.method} {request.url} {describe(request.body)}`
    end)}`)
end

function Script:expect_no_request()
    for _, request in world.requests do
        if request.script == self then
            fail(`{self.name} sent {request.method} {request.url}`)
        end
    end
end

-- The script sent a link message: script:expect_message({ num = 1, text = "open" }). options: num,
-- text (part of it), id, link (where to). Returns the arguments.
function Script:expect_message(options)
    options = options or {}
    local made = self:calls("MessageLinked")
    for _, call in made do
        local link, num, text, id = table.unpack(call.args)
        if (options.num == nil or options.num == num) and contains(text, options.text) and (options.link == nil or options.link == link)
            and (options.id == nil or same(tostring(options.id), tostring(id))) then
            return call.args
        end
    end
    return fail(`{self.name} did not send such a link message; it sent {list(made, function(call)
        return describe(call.args)
    end)}`)
end

-- --- the cases ----------------------------------------------------------------------------------

local function clear()
    for _, script in world.scripts do
        host.forget(script.handle)
        pcall(script.handle.remove, script.handle)
    end
    byHandle, stubs, calls, strict = {}, {}, {}, false
    host.restart() -- the clock is at the same time at the start of each case
    world.reset()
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
    world.objects[1].grows = true -- the prims the script names are there
    local script = test.load(path, { expect_fault = true })
    test.advance(1)
    for _, line in script.printed do
        print(line)
    end
    for _, entry in script.said do
        print(if entry.how == "debug" then `error: {entry.text}` else `ll.{entry.how}: {entry.text}`)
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
