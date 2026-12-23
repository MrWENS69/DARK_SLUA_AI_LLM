# SLua patterns that work in-world

Each block below is a complete script, or the complete part of one, and
passes `sluaint --strict` as it is: the tests of the repository lint every
block of this file. They follow the facts of `slua-for-ai.md`. Copy the
shape, rename the pieces. Larger scripts built from these patterns are in
`../templates/`.

## Script skeleton

There is no `default` state and no `state_entry`: the file runs from top to
bottom when the script starts. Keep that order: constants, the variables that
hold the state, the functions, the registrations, and at the very end the few
calls that start things. A function is defined above its first use.

```luau
--!strict
-- Greeter 1.0: says hello to whoever touches it, and counts.

local GREETING = "Hello"

local count = 0

local function greet(avatar: uuid, name: string)
    count += 1
    ll.RegionSayTo(avatar, PUBLIC_CHANNEL, `{GREETING}, {name}. You are visitor {count}.`)
end

LLEvents:on("touch_start", function(events: { DetectedEvent })
    for _, event in events do
        greet(event:getKey(), event:getName())
    end
end)

LLEvents:on("on_rez", function(_start_param: number)
    ll.ResetScript()
end)

ll.SetText(GREETING, vector(1, 1, 1), 1)
```

## Who touched

A touch handler receives the touches themselves, as a table: ask each one who
it is. A `DetectedEvent` stops being valid when the handler returns, so copy
what you need later (the key, the name) into your own variables.

```luau
--!strict
local lastToucher: uuid? = nil

LLEvents:on("touch_start", function(events: { DetectedEvent })
    for _, event in events do
        local avatar = event:getKey()
        if avatar == ll.GetOwner() then
            print(`Touched by the owner, on face {event:getTouchFace()}.`)
        elseif event:getGroup() then
            ll.RegionSayTo(avatar, PUBLIC_CHANNEL, "Welcome, group member.")
        else
            ll.RegionSayTo(avatar, PUBLIC_CHANNEL, "Sorry, members only.")
        end
        lastToucher = avatar -- the key is a value of its own: it can be kept
    end
end)

LLTimers:every(60, function()
    if lastToucher then
        print(`Last touched by {ll.GetDisplayName(lastToucher)}.`)
    end
end)
```

## States without `state`

SLua has no states. For a few modes, keep a variable and test it in the
handlers. When each mode has its own handlers, swap them: `LLEvents:on`
returns the handler, `LLEvents:off` removes it.

```luau
--!strict
type Mode = "idle" | "armed"

local mode: Mode = "idle"

local function setMode(new: Mode)
    mode = new
    ll.SetText(new, vector(1, 1, 1), 1)
end

LLEvents:on("touch_start", function(events: { DetectedEvent })
    if events[1]:getKey() ~= ll.GetOwner() then
        return
    end
    setMode(if mode == "idle" then "armed" else "idle")
end)

LLEvents:on("collision_start", function(events: { DetectedEvent })
    if mode == "armed" then
        ll.Whisper(PUBLIC_CHANNEL, `{events[1]:getName()} walked in.`)
    end
end)

setMode("idle")
```

## A dialog menu: one listener per avatar, a timeout

Open the listener for the avatar who touched, on a private negative channel,
and remove it on the answer or after a timeout: an idle menu costs nothing.
In the `listen` handler, check that the speaker is the one you asked.

```luau
--!strict
local TIMEOUT = 30

type Session = { handle: number, expire: () -> () }
local sessions: { [string]: Session } = {}

local function close(avatar: uuid)
    local session = sessions[tostring(avatar)]
    if session then
        ll.ListenRemove(session.handle)
        LLTimers:off(session.expire)
        sessions[tostring(avatar)] = nil
    end
end

local function open(avatar: uuid)
    close(avatar)
    local channel = -1 - math.random(0x7FFFFFF)
    local function expire()
        close(avatar)
    end
    sessions[tostring(avatar)] = { handle = ll.Listen(channel, "", avatar, ""), expire = expire }
    LLTimers:once(TIMEOUT, expire)
    ll.Dialog(avatar, "On or off?", { "On", "Off" }, channel)
end

LLEvents:on("touch_start", function(events: { DetectedEvent })
    open(events[1]:getKey())
end)

LLEvents:on("listen", function(_channel: number, _name: string, id: uuid, message: string)
    if not sessions[tostring(id)] then
        return
    end
    close(id)
    ll.SetLinkPrimitiveParamsFast(LINK_THIS, { PRIM_FULLBRIGHT, ALL_SIDES, message == "On" })
end)
```

## Timers: one handler, one job

A script may have several timers. Give each job its own named function, so
that it can be stopped with `LLTimers:off`. `once` is the delayed action that
LSL scripts built with a flag and `llSetTimerEvent`.

```luau
--!strict
local function heartbeat()
    ll.SetText(`Up for {math.floor(ll.GetTime())} s`, vector(0, 1, 0), 1)
end

local function lightsOff()
    ll.SetLinkPrimitiveParamsFast(LINK_THIS, { PRIM_FULLBRIGHT, ALL_SIDES, false })
end

LLEvents:on("touch_start", function(_events: { DetectedEvent })
    ll.SetLinkPrimitiveParamsFast(LINK_THIS, { PRIM_FULLBRIGHT, ALL_SIDES, true })
    LLTimers:off(lightsOff) -- a second touch restarts the delay
    LLTimers:once(20, lightsOff)
end)

LLTimers:every(5, heartbeat)
```

## Reading a notecard

Lines count from 1. Each `ll.GetNotecardLine` answers through `dataserver`
with the key of the request: ignore the answers to other requests, which may
belong to another script of the prim. Build the new settings aside and swap
them in at `EOF`, so that a half-read notecard is never used.

```luau
--!strict
local NOTECARD = "config"

local settings: { [string]: string } = {}
local pending: { [string]: string } = {}
local query: uuid? = nil
local line = 1

local function load()
    if ll.GetInventoryType(NOTECARD) ~= INVENTORY_NOTECARD then
        print(`No notecard named "{NOTECARD}" in this prim.`)
        return
    end
    pending = {}
    line = 1
    query = ll.GetNotecardLine(NOTECARD, line)
end

LLEvents:on("dataserver", function(queryid: uuid, data: string)
    if queryid ~= query then
        return
    end
    if data == EOF then
        query = nil
        settings = pending
        print(`{NOTECARD}: {line - 1} line(s), greeting = {settings.greeting or "none"}`)
        return
    end
    local name, value = string.match(data, "^%s*([%w_]+)%s*=%s*(.-)%s*$")
    if name and value then
        pending[name] = value
    end
    line += 1
    query = ll.GetNotecardLine(NOTECARD, line)
end)

LLEvents:on("changed", function(changes: number)
    if bit32.btest(changes, CHANGED_INVENTORY) then
        load()
    end
end)

load()
```

## An HTTP request and its answer

Keep the key `ll.HTTPRequest` returns and match it in `http_response`. The
options are a dictionary: a misspelt one is ignored without an error
(`W4002`). What comes back is not trusted: `lljson.decode` raises an error on
invalid JSON, so call it through `pcall` and check the shape of the result.

```luau
--!strict
local URL = "https://example.com/api/status"

local request: uuid? = nil

LLEvents:on("http_response", function(request_id: uuid, status: number, _metadata: { any }, body: string)
    if request_id ~= request then
        return
    end
    request = nil
    if status ~= 200 then
        print(`The service answered {status}.`)
        return
    end
    local ok, answer = pcall(lljson.decode, body)
    if not ok or type(answer) ~= "table" then
        print("The service did not answer JSON.")
        return
    end
    print(`Status: {answer.status or "unknown"}`)
end)

LLEvents:on("touch_start", function(_events: { DetectedEvent })
    if not request then
        request = ll.HTTPRequest(URL, { method = "GET", max_body_length = 4096 }, "")
    end
end)
```

## A URL of its own

The answer to `ll.RequestURL` comes through `http_request`, like the requests
themselves. The URL is lost when the region restarts or the object changes
region: ask again on those changes and when the object is rezzed.

```luau
--!strict
local url: string? = nil
local urlRequest: uuid? = nil

local function requestUrl()
    if url then
        ll.ReleaseURL(url)
        url = nil
    end
    urlRequest = ll.RequestURL()
end

LLEvents:on("http_request", function(request_id: uuid, method: string, body: string)
    if request_id == urlRequest then
        urlRequest = nil
        if method == URL_REQUEST_GRANTED then
            url = body
        end
        return
    end
    ll.SetContentType(request_id, CONTENT_TYPE_JSON)
    ll.HTTPResponse(request_id, 200, lljson.encode({ object = ll.GetObjectName() }))
end)

LLEvents:on("changed", function(changes: number)
    if bit32.btest(changes, bit32.bor(CHANGED_REGION, CHANGED_REGION_START, CHANGED_TELEPORT)) then
        requestUrl()
    end
end)

LLEvents:on("on_rez", function(_start_param: number)
    requestUrl()
end)

requestUrl()
```

## Scripts that talk to each other

Between the scripts of one object, send a link message. Give each kind of
message a number, declared once, and carry structured data as JSON in the
string. The receiver decodes it through `pcall`: another script of the
object may send something else on the same number.

```luau
--!strict
local MSG_SCORE = 7001

type Score = { player: string, points: number }

local function announce(score: Score)
    ll.MessageLinked(LINK_SET, MSG_SCORE, lljson.encode(score), "")
end

LLEvents:on("link_message", function(_sender: number, num: number, str: string, _id: string)
    if num ~= MSG_SCORE then
        return
    end
    local ok, score = pcall(lljson.decode, str)
    if ok and type(score) == "table" and type(score.points) == "number" then
        ll.SetText(`{tostring(score.player)}: {score.points}`, vector(1, 1, 1), 1)
    end
end)

LLEvents:on("touch_start", function(events: { DetectedEvent })
    announce({ player = events[1]:getName(), points = 10 })
end)
```

## Permissions and attachments

Ask for a permission, then act in `run_time_permissions`, where the bitfield
says what was granted: test the flag with `bit32.btest`. `attach` passes the
avatar, or `NULL_KEY` on detach; a uuid is always true in a test, so use
`.istruthy`.

```luau
--!strict
local ANIMATION = "hold"

local function start()
    if bit32.btest(ll.GetPermissions(), PERMISSION_TRIGGER_ANIMATION) then
        ll.StartAnimation(ANIMATION)
    end
end

LLEvents:on("run_time_permissions", function(_perm: number)
    start()
end)

LLEvents:on("attach", function(avatar: uuid)
    if avatar.istruthy then
        ll.RequestPermissions(avatar, PERMISSION_TRIGGER_ANIMATION)
    end
end)

if ll.GetAttached() ~= 0 then
    ll.RequestPermissions(ll.GetOwner(), PERMISSION_TRIGGER_ANIMATION)
end
```

## State that survives a reset

The variables of a script are lost when it is reset. The linkset data stays.
Store one JSON value per subject, and read it defensively: a missing key
answers `""`, which is true in Lua, so compare it.

```luau
--!strict
local KEY = "settings"

type Settings = { volume: number, owner_only: boolean }

local function read(): Settings
    local stored = ll.LinksetDataRead(KEY)
    if stored ~= "" then
        local ok, value = pcall(lljson.decode, stored)
        if ok and type(value) == "table" and type(value.volume) == "number" then
            return { volume = value.volume, owner_only = value.owner_only == true }
        end
    end
    return { volume = 1, owner_only = false }
end

local function write(settings: Settings)
    local status = ll.LinksetDataWrite(KEY, lljson.encode(settings))
    if status ~= LINKSETDATA_OK and status ~= LINKSETDATA_NOUPDATE then
        print(`The linkset data refused the value: status {status}.`)
    end
end

local settings = read()
settings.volume = math.clamp(settings.volume, 0, 1)
write(settings)
```

## Tables instead of strided lists

An LSL script keeps records as a flat list read three items at a time. In
SLua a record is a table with named fields, a collection is an array of
them, and a lookup is a table indexed by a key. Index by the `uuid` or by
`tostring(id)`, but the same everywhere: two equal `uuid` values are one table
key, while a `uuid` and its text are two different ones.

```luau
--!strict
type Visitor = { name: string, visits: number }

local visitors: { [string]: Visitor } = {}

local function record(avatar: uuid, name: string): Visitor
    local id = tostring(avatar)
    local visitor = visitors[id]
    if not visitor then
        visitor = { name = name, visits = 0 }
        visitors[id] = visitor
    end
    visitor.visits += 1
    return visitor
end

local function ranking(): { Visitor }
    local list: { Visitor } = {}
    for _, visitor in visitors do
        table.insert(list, visitor)
    end
    table.sort(list, function(a: Visitor, b: Visitor)
        return a.visits > b.visits
    end)
    return list
end

LLEvents:on("touch_start", function(events: { DetectedEvent })
    for _, event in events do
        record(event:getKey(), event:getName())
    end
    local top = ranking()[1]
    ll.SetText(`{top.name}: {top.visits} visit(s)`, vector(1, 1, 1), 1)
end)
```

## Text

Build text with an interpolated string, between backticks, or with `..`. A
`{` inside backticks starts an expression: write JSON with `lljson.encode`,
never by hand between backticks. "Not found" is `nil`, not -1: test the
result before using it.

```luau
--!strict
local function describe(name: string, position: vector): string
    return `{name} at <{math.floor(position.x)}, {math.floor(position.y)}, {math.floor(position.z)}>`
end

local function firstWord(text: string): string
    local space = string.find(text, " ", 1, true)
    if space then
        return string.sub(text, 1, space - 1)
    end
    return text
end

local parts = string.split("red,green,blue", ",")
print(describe(firstWord(ll.GetObjectName()), ll.GetPos()))
print(`{#parts} colors, the last one is {parts[#parts]}`)
print(lljson.encode({ ok = true, colors = parts }))
```
