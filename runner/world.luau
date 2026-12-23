-- The world around a script, for `sluaint --test`: what a simulator answers to the ll functions
-- that act on something or read it. runner/sluatest.luau plays what happens to the scripts and
-- holds the functions of a test; runner/computed.luau the ll functions that only compute.
--
-- Everything is forgotten between two cases. The limits are the ones of the reference pages of
-- Linden Lab, as the runner of the LSL sibling project verified them; the constants and the
-- forced delays come from the definitions.

local world = {}

world.OWNER = uuid("11111111-1111-4111-8111-111111111111")
world.AVATAR = uuid("22222222-2222-4222-8222-222222222222") -- somebody who is not the owner
world.OBJECT = uuid("33333333-3333-4333-8333-333333333333")

local HERE = vector(128, 128, 25)
local RANGES = { Whisper = 10, Say = 20, Shout = 100 } -- metres; the other ways reach the region
local MAX_LISTENS = 65 -- handles of one script
local MAX_URLS = 38 -- URLs of one script
local DATA_SIZE = 131072 -- bytes of linkset data
local PASSWORD_SIZE = 32 -- what a protected entry takes more
local MAX_DETECTED = 8 -- records the harness hands over with one event
local MIN_RATE = 1 / 45 -- seconds: a frame of the simulator, the shortest time between two scans
local HTTP_BURST, HTTP_WINDOW = 25, 20 -- requests of an object, in that many seconds
local HTTP_BODY, HTTP_BODY_MOST = 2048, 16384 -- bytes kept of a response: by default, at most

-- What the current case holds: see world.reset.
world.scripts, world.objects, world.avatars, world.chat, world.dialogs, world.requests = {}, {}, {}, {}, {}, {}
local pending, urls, incoming, nextKey

-- --- small tools ------------------------------------------------------------------------

function world.key()
    nextKey += 1
    return uuid(string.format("44444444-4444-4444-8444-%012d", nextKey))
end

local function same(a, b)
    return tostring(a) == tostring(b)
end

local function isKey(value)
    return tostring(value) ~= "" and not same(value, NULL_KEY)
end

-- The text cut to so many bytes, never in the middle of a character.
local function clip(text, bytes)
    if #text <= bytes then
        return text
    end
    text = string.sub(text, 1, bytes)
    while #text > 0 and utf8.len(text) == nil do
        text = string.sub(text, 1, -2)
    end
    return text
end

local function truth(value)
    return value == true or (type(value) == "number" and value ~= 0)
end

-- --- avatars and objects ------------------------------------------------------------------

function world.avatar(name, fields)
    fields = fields or {}
    local first, last = string.match(name, "^(%S+)%s+(%S+)$")
    first, last = first or name, last or "Resident"
    local avatar = {
        key = fields.key or world.key(),
        name = `{first} {last}`,
        username = fields.username or string.lower(`{first}.{last}`),
        display_name = fields.display_name or first,
        group = fields.group or NULL_KEY,
        pos = fields.pos or HERE,
        online = fields.online ~= false,
    }
    table.insert(world.avatars, avatar)
    return avatar
end

function world.object(fields)
    fields = fields or {}
    local object = {
        key = fields.key or world.key(),
        name = fields.name or "Object",
        desc = fields.desc or "",
        owner = if type(fields.owner) == "table" then fields.owner.key else fields.owner or world.OWNER,
        group = fields.group or NULL_KEY,
        pos = fields.pos or HERE,
        rot = fields.rot or ZERO_ROTATION,
        scale = fields.scale or vector(0.5, 0.5, 0.5),
        prims = fields.prims or 1,
        attached = 0,
        start = 0, -- the start parameter
        start_string = "",
        text = "",
        inventory = {}, -- name -> { type, key, lines, cached }
        data = {}, -- linkset data: name -> value
        protected = {}, -- name -> { value, password }
        alive = true,
    }
    table.insert(world.objects, object)
    return object
end

local function find(list, key)
    for _, entry in list do
        if same(entry.key, key) then
            return entry
        end
    end
    return nil
end

function world.avatarOf(key)
    return find(world.avatars, key)
end

function world.reset()
    world.scripts, world.objects, world.avatars, world.chat, world.dialogs, world.requests = {}, {}, {}, {}, {}, {}
    pending, urls, incoming, nextKey = {}, {}, {}, 0
    world.answers = nil -- how permission requests are answered: see test.permissions
    world.handler = nil -- how HTTP requests are answered: see test.http
    world.avatar("Owner Resident", { key = world.OWNER })
    world.avatar("Other Resident", { key = world.AVATAR })
    world.object({ key = world.OBJECT })
end

-- The number of prims: what the test says, or what the links of the scripts need.
local function prims(object)
    local count = object.prims
    for _, script in world.scripts do
        if script.object == object then
            count = math.max(count, script.link)
        end
    end
    return count
end

-- The link number a script reads: 0 for an object of one prim.
local function linkOf(script)
    return if prims(script.object) > 1 then script.link else 0
end
world.linkOf = linkOf

local function sameGroup(object, group)
    return isKey(object.group) and same(object.group, group)
end

function world.item(object, name, kind, fields)
    local item = fields or {}
    item.type, item.key = kind, world.key()
    object.inventory[name] = item
    return item
end

local function itemOf(script, name)
    local inventory = script.object.inventory
    local item = inventory[name]
    if not item then
        for _, other in inventory do
            if same(other.key, name) then
                return other
            end
        end
    end
    return item
end

local function names(entries, wanted)
    local out = {}
    for name, entry in entries do
        if wanted == nil or wanted(entry) then
            table.insert(out, name)
        end
    end
    table.sort(out)
    return out
end

-- The script of that name in the prim of another one.
local function neighbour(script, name)
    for _, other in world.scripts do
        if other.object == script.object and other.link == script.link and other.name == name then
            return other
        end
    end
    return nil
end

-- --- events ---------------------------------------------------------------------------------

function world.queue(script, event, ...)
    table.insert(pending, { script = script, event = event, args = table.pack(...) })
end

function world.queueDetected(script, event, records)
    table.insert(pending, { script = script, event = event, records = records })
end

-- The next event of each script, in the order they came: one at a time, since a handler reads
-- the records of its own event only.
function world.take()
    local taken, left, served = {}, {}, {}
    for _, item in pending do
        if served[item.script] then
            table.insert(left, item)
        else
            served[item.script] = true
            table.insert(taken, item)
        end
    end
    pending = left
    return taken
end

local function queuePrim(script, event, ...)
    for _, other in world.scripts do
        if other.object == script.object and other.link == script.link then
            world.queue(other, event, ...)
        end
    end
end

function world.queueObject(object, event, ...)
    for _, script in world.scripts do
        if script.object == object then
            world.queue(script, event, ...)
        end
    end
end

-- Forgets what a script had asked for: it was reset, or it is gone.
function world.forget(script)
    script.listens, script.nextListen = {}, 0
    script.timer, script.lastTimer, script.sensor = nil, nil, nil
    script.requested, script.permissions, script.permissionsKey = nil, 0, NULL_KEY
    script.started = host.clock()
    world.dropURLs(script)
    host.forget(script.handle)
    for index = #pending, 1, -1 do
        if pending[index].script == script then
            table.remove(pending, index)
        end
    end
end

function world.dropURLs(script)
    for url, owner in urls do
        if owner == script then
            urls[url] = nil
        end
    end
    script.url = nil
end

-- --- chat -------------------------------------------------------------------------------------

local function hears(script, channel, name, key, text)
    for _, listen in script.listens do
        if listen.active and listen.channel == channel
            and (listen.name == "" or listen.name == name)
            and (not isKey(listen.id) or same(listen.id, key))
            and (listen.message == "" or listen.message == text) then
            return true
        end
    end
    return false
end
world.hears = hears

-- Something said by an object or by an avatar: the scripts that listen for it receive it.
-- options: range and from (a position), except (an object never hears itself), to (the object or
-- the wearer it is meant for). Returns how many scripts heard it.
function world.carry(channel, name, key, text, options)
    local count = 0
    for _, script in world.scripts do
        local object = script.object
        local meant = object.alive and object ~= options.except
            and (options.to == nil or same(object.key, options.to) or (object.wearer ~= nil and same(object.wearer, options.to)))
            and (options.range == nil or vector.magnitude(object.pos - options.from) <= options.range)
        if meant and not script.dead and hears(script, channel, name, key, text) then
            count += 1
            world.queue(script, "listen", channel, name, key, text)
        end
    end
    return count
end

local function note(script, how, channel, text, to)
    local entry = { script = script, how = how, channel = channel, text = text, to = to, time = host.clock() }
    table.insert(script.said, entry)
    table.insert(world.chat, entry)
end

-- What the simulator shouts on DEBUG_CHANNEL when a call is wrong and the script goes on.
local function complain(script, text)
    note(script, "debug", DEBUG_CHANNEL, text)
end

local function speak(script, how, channel, text, to)
    text = clip(text, if how == "InstantMessage" then 1023 else 1024)
    note(script, how, channel, text, to)
    if how == "OwnerSay" or how == "InstantMessage" or (how == "RegionSayTo" and channel == PUBLIC_CHANNEL) then
        return
    end
    local object = script.object
    world.carry(channel, object.name, object.key, text, { range = RANGES[how], from = object.pos, except = object, to = to })
end

local function show(script, avatar, text, channel, buttons)
    table.insert(world.dialogs, {
        script = script, to = avatar, text = text, channel = channel, buttons = buttons, textbox = buttons == nil, time = host.clock(),
    })
end

-- --- sensors --------------------------------------------------------------------------------------

function world.scan(script, search)
    local object = script.object
    local found = {}
    local function add(entry, kind, record)
        local offset = entry.pos - object.pos
        local distance = vector.magnitude(offset)
        local ahead = vector(1, 0, 0) * object.rot
        local angle = if distance == 0 then 0 else math.acos(math.clamp(vector.dot(vector.normalize(offset), ahead), -1, 1))
        if distance <= search.range and angle <= search.arc + 1e-6 and (search.type == 0 or bit32.btest(kind, search.type))
            and (search.name == "" or search.name == entry.name) and (not isKey(search.id) or same(search.id, entry.key)) then
            record.distance, record.order = distance, #found
            table.insert(found, record)
        end
    end
    for _, avatar in world.avatars do
        if avatar.online and not (object.wearer and same(object.wearer, avatar.key)) then -- an attachment never detects its wearer
            add(avatar, AGENT, { who = avatar })
        end
    end
    for _, other in world.objects do
        if other ~= object and other.alive and other.attached == 0 then
            local scripted = false
            for _, inside in world.scripts do
                scripted = scripted or (inside.object == other and not inside.dead)
            end
            add(other, if scripted then bit32.bor(PASSIVE, SCRIPTED) else PASSIVE, { object = other })
        end
    end
    table.sort(found, function(a, b)
        return if a.distance == b.distance then a.order < b.order else a.distance < b.distance
    end)
    if #found == 0 then
        world.queue(script, "no_sensor")
        return
    end
    local records = {}
    for index = 1, math.min(#found, MAX_DETECTED) do
        records[index] = found[index]
    end
    world.queueDetected(script, "sensor", records)
end

-- --- HTTP --------------------------------------------------------------------------------------------

-- What a request asks for, whichever way its parameters were written: a dictionary, or a list of
-- HTTP_* flags each followed by its value.
local function httpOptions(parameters)
    local options = { method = "GET", mimetype = "text/plain;charset=utf-8", max = HTTP_BODY, headers = {} }
    if #parameters == 0 then
        options.method = parameters.method or options.method
        options.mimetype = parameters.mimetype or options.mimetype
        options.max = parameters.max_body_length or options.max
        for name, value in parameters.custom_header or {} do
            options.headers[name] = tostring(value)
        end
    end
    local index = 1
    while index <= #parameters do
        local flag, value = parameters[index], parameters[index + 1]
        if flag == HTTP_METHOD then
            options.method = value
        elseif flag == HTTP_MIMETYPE then
            options.mimetype = value
        elseif flag == HTTP_BODY_MAXLENGTH then
            options.max = value
        elseif flag == HTTP_CUSTOM_HEADER then
            options.headers[tostring(value)] = tostring(parameters[index + 2])
            index += 1
        end
        index += 2
    end
    options.max = math.clamp(options.max, 1, HTTP_BODY_MOST)
    return options
end

-- The answer to a request: it reaches every script of the prim that made it.
function world.respond(request, status, body, metadata)
    metadata = table.clone(metadata or {})
    if #body > request.max then
        body = clip(body, request.max)
        table.insert(metadata, 1, request.max)
        table.insert(metadata, 1, HTTP_BODY_TRUNCATED)
    end
    request.response = { status = status, body = body }
    queuePrim(request.script, "http_response", request.id, status, metadata, body)
end

-- Gives the requests nobody answered to the handler of the test. Returns whether it answered one.
function world.handleRequests()
    local answered = false
    if world.handler then
        for _, request in world.requests do
            if not request.response then
                local status, body, metadata = world.handler(request)
                if status then
                    world.respond(request, status, body or "", metadata)
                    answered = true
                end
            end
        end
    end
    return answered
end

local CONTENT_TYPES = {
    [CONTENT_TYPE_TEXT] = "text/plain", [CONTENT_TYPE_HTML] = "text/html", [CONTENT_TYPE_XML] = "application/xml",
    [CONTENT_TYPE_XHTML] = "application/xhtml+xml", [CONTENT_TYPE_ATOM] = "application/atom+xml", [CONTENT_TYPE_JSON] = "application/json",
    [CONTENT_TYPE_LLSD] = "application/llsd+xml", [CONTENT_TYPE_FORM] = "application/x-www-form-urlencoded", [CONTENT_TYPE_RSS] = "application/rss+xml",
}

-- A request to the URL of a script. options: path, query, headers. The answer fills the table
-- that comes back with the key of the request.
function world.receive(script, method, body, options)
    local id = world.key()
    local headers = {
        ["x-script-url"] = script.url, ["x-path-info"] = options.path or "", ["x-query-string"] = options.query or "",
        ["x-remote-ip"] = "127.0.0.1", ["user-agent"] = "sluaint",
    }
    for name, value in options.headers or {} do
        headers[string.lower(name)] = value
    end
    local answer = { content_type = "text/plain", headers = headers }
    incoming[tostring(id)] = answer
    world.queue(script, "http_request", id, method, clip(body, 2048))
    return id, answer
end

local function requestURL(script)
    local id = world.key()
    local count = 0
    for _, owner in urls do
        count += if owner == script then 1 else 0
    end
    if count >= MAX_URLS then
        world.queue(script, "http_request", id, URL_REQUEST_DENIED, "")
        return id
    end
    script.urlCount = (script.urlCount or 0) + 1
    local url = `https://simhost.example/cap/{script.index}{if script.urlCount > 1 then `-{script.urlCount}` else ""}`
    urls[url] = script
    script.url = url
    world.queue(script, "http_request", id, URL_REQUEST_GRANTED, url)
    return id
end

-- --- linkset data -----------------------------------------------------------------------------------------

local function dataUsed(object)
    local used = 0
    for name, value in object.data do
        used += #name + #value
    end
    for name, entry in object.protected do
        used += #name + #entry.value + PASSWORD_SIZE
    end
    return used
end

local function tellData(object, action, name, value)
    world.queueObject(object, "linkset_data", action, name, value)
end

-- Writes or, with an empty value, deletes an entry; password is nil for an unprotected one.
local function writeData(script, name, value, password)
    local object = script.object
    local open, closed = object.data[name], object.protected[name]
    if name == "" then
        return LINKSETDATA_ENOKEY
    elseif (password == nil and closed) or (password and (open or (closed and closed.password ~= password))) then
        return LINKSETDATA_EPROTECTED
    end
    local old = if password then closed and closed.value else open
    if value == "" then
        if old == nil then
            return LINKSETDATA_NOTFOUND
        end
        object.data[name], object.protected[name] = nil, nil
        tellData(object, LINKSETDATA_DELETE, name, "")
        return LINKSETDATA_OK
    elseif old == value then
        return LINKSETDATA_NOUPDATE
    end
    local more = if old then #value - #old else #name + #value + (if password then PASSWORD_SIZE else 0)
    if dataUsed(object) + more > DATA_SIZE then
        return LINKSETDATA_EMEMORY
    end
    if password then
        object.protected[name] = { value = value, password = password }
    else
        object.data[name] = value
    end
    tellData(object, LINKSETDATA_UPDATE, name, if password then "" else value) -- the value of a protected entry is not told
    return LINKSETDATA_OK
end

local function dataNames(object, pattern)
    local all = {}
    for name in object.data do
        table.insert(all, name)
    end
    for name in object.protected do
        table.insert(all, name)
    end
    table.sort(all)
    if pattern == nil then
        return all
    end
    local out = {}
    for _, name in all do
        if host.matches(pattern, name) then
            table.insert(out, name)
        end
    end
    return out
end

local function page(list, first, count)
    if first < 0 then
        first = #list + 1 + first
    end
    first = math.max(first, 1)
    return table.move(list, first, if count < 1 then #list else math.min(#list, first + count - 1), 1, {})
end

-- --- time ----------------------------------------------------------------------------------------------------

local function now()
    return host.epoch + host.clock()
end

-- Seconds to add to UTC for the time of Second Life, the Pacific one: summer time runs from the
-- second Sunday of March to the first Sunday of November, at two in the morning.
local function pacific(time)
    local year = os.date("!*t", time).year
    local function sunday(month, day, hour)
        local from = os.time({ year = year, month = month, day = day, hour = 0 })
        return from + ((8 - os.date("!*t", from).wday) % 7) * 86400 + hour * 3600
    end
    return if time >= sunday(3, 8, 10) and time < sunday(11, 1, 9) then -7 * 3600 else -8 * 3600
end

-- --- the functions ---------------------------------------------------------------------------------------------

local function of(field)
    return function(script)
        return script.object[field]
    end
end

local function avatarField(field)
    return function(_, key)
        local avatar = world.avatarOf(key)
        return if avatar then avatar[field] else ""
    end
end

-- An answer that comes with a dataserver event, in every script of the prim.
local function answer(script, value)
    local id = world.key()
    queuePrim(script, "dataserver", id, value)
    return id
end

local function place(field)
    return function(script, value)
        script.object[field] = value
        return true
    end
end

local function rez(script, item, pos, rot, start, text)
    local source = script.object.inventory[item]
    if not source or source.type ~= INVENTORY_OBJECT then
        return NULL_KEY
    end
    local child = world.object({ name = item, owner = script.object.owner, pos = pos, rot = rot })
    child.start, child.start_string, child.rezzer = start, text, script.object.key
    world.queue(script, "object_rez", child.key)
    return child.key
end

-- How many values follow each REZ_* flag, from the definitions.
local REZ_VALUES = {
    [REZ_PARAM] = 1, [REZ_FLAGS] = 1, [REZ_POS] = 3, [REZ_ROT] = 2, [REZ_VEL] = 3, [REZ_ACCEL] = 2, [REZ_OMEGA] = 4, [REZ_DAMAGE] = 1,
    [REZ_SOUND] = 3, [REZ_SOUND_COLLIDE] = 2, [REZ_LOCK_AXES] = 1, [REZ_DAMAGE_TYPE] = 1, [REZ_PARAM_STRING] = 1,
}

local ENVIRONMENT = {
    sim_channel = "sluaint", sim_version = "0", region_idle = "0", estate_name = "sluaint", region_max_prims = "15000",
    simulator_hostname = "simhost.example", whisper_range = "10", chat_range = "20", shout_range = "100",
}

world.functions = {
    -- chat
    Say = function(script, channel, text) speak(script, "Say", channel, text) end,
    Whisper = function(script, channel, text) speak(script, "Whisper", channel, text) end,
    Shout = function(script, channel, text) speak(script, "Shout", channel, text) end,
    RegionSay = function(script, channel, text)
        if channel ~= PUBLIC_CHANNEL then -- which it cannot use
            speak(script, "RegionSay", channel, text)
        end
    end,
    RegionSayTo = function(script, to, channel, text) speak(script, "RegionSayTo", channel, text, to) end,
    OwnerSay = function(script, text) speak(script, "OwnerSay", nil, text) end,
    InstantMessage = function(script, to, text) speak(script, "InstantMessage", nil, text, to) end,

    Listen = function(script, channel, name, id, message)
        local handles = 0
        for _, listen in script.listens do
            if listen.channel == channel and listen.name == name and listen.message == message
                and (same(listen.id, id) or not (isKey(listen.id) or isKey(id))) then
                return listen.handle -- the same filter again: no new listener
            end
            handles += 1
        end
        if handles >= MAX_LISTENS then
            error("Too Many Listens", 0)
        end
        script.nextListen += 1
        table.insert(script.listens, { handle = script.nextListen, channel = channel, name = name, id = id, message = message, active = true })
        return script.nextListen
    end,
    ListenRemove = function(script, handle)
        for index, listen in script.listens do
            if listen.handle == handle then
                table.remove(script.listens, index)
                return
            end
        end
    end,
    ListenControl = function(script, handle, active)
        for _, listen in script.listens do
            if listen.handle == handle then
                listen.active = truth(active)
            end
        end
    end,

    Dialog = function(script, avatar, text, buttons, channel)
        if #buttons == 0 then
            buttons = { "OK" }
        end
        if text == "" then
            return complain(script, "llDialog: must supply a message")
        elseif #text >= 512 then
            return complain(script, "llDialog: message too long, must be less than 512 characters")
        elseif #buttons > 12 then
            return complain(script, `llDialog: too many buttons [{#buttons}]`)
        end
        for _, label in buttons do
            if type(label) ~= "string" then
                return complain(script, "llDialog: all buttons must be strings")
            elseif label == "" or #label > 24 then
                return complain(script, "llDialog: button labels must be between 1 and 24 bytes")
            end
        end
        show(script, avatar, text, channel, buttons)
    end,
    TextBox = function(script, avatar, text, channel)
        show(script, avatar, text, channel, nil)
    end,

    -- the object
    GetOwner = of("owner"),
    GetCreator = of("owner"),
    GetKey = of("key"),
    GetObjectName = of("name"),
    SetObjectName = function(script, name) script.object.name = clip(name, 63) end,
    GetObjectDesc = of("desc"),
    SetObjectDesc = function(script, desc) script.object.desc = clip(desc, 127) end,
    GetPos = of("pos"), GetLocalPos = of("pos"), GetRootPosition = of("pos"),
    SetPos = place("pos"), SetRegionPos = place("pos"),
    GetRot = of("rot"), GetLocalRot = of("rot"), GetRootRotation = of("rot"),
    SetRot = place("rot"), SetLocalRot = place("rot"),
    GetScale = of("scale"),
    SetScale = function(script, scale)
        script.object.scale = vector(math.clamp(scale.x, 0.01, 64), math.clamp(scale.y, 0.01, 64), math.clamp(scale.z, 0.01, 64))
    end,
    GetNumberOfSides = function() return 6 end, -- a box
    GetEnergy = function() return 1 end,
    SetText = function(script, text) script.object.text = clip(text, 254) end,
    GetAttached = of("attached"),
    GetStartParameter = of("start"),
    GetStartString = of("start_string"),
    GetLinkNumber = linkOf,
    GetNumberOfPrims = function(script) return prims(script.object) end,
    GetLinkName = of("name"),
    GetLinkKey = of("key"),
    GetOwnerKey = function(_, key)
        local object = find(world.objects, key)
        return if object then object.owner else key
    end,
    GetObjectDetails = function(_, key, wanted)
        local object, avatar = find(world.objects, key), world.avatarOf(key)
        local entry = object or avatar
        if not entry then
            return {}
        end
        local running, total = 0, 0
        for _, script in world.scripts do
            if script.object == object then
                total += 1
                running += if script.dead or script.stopped then 0 else 1
            end
        end
        local details = {
            [OBJECT_NAME] = entry.name, [OBJECT_DESC] = entry.desc or "", [OBJECT_POS] = entry.pos, [OBJECT_ROT] = entry.rot or ZERO_ROTATION,
            [OBJECT_VELOCITY] = ZERO_VECTOR, [OBJECT_OWNER] = entry.owner or entry.key, [OBJECT_CREATOR] = entry.owner or entry.key,
            [OBJECT_GROUP] = if object then object.group else NULL_KEY, [OBJECT_ROOT] = entry.key, [OBJECT_ATTACHED_POINT] = entry.attached or 0,
            [OBJECT_PRIM_COUNT] = if object then prims(object) else 0, [OBJECT_TOTAL_SCRIPT_COUNT] = total, [OBJECT_RUNNING_SCRIPT_COUNT] = running,
            [OBJECT_REZZER_KEY] = entry.rezzer or NULL_KEY, [OBJECT_SCALE] = entry.scale or ZERO_VECTOR, [OBJECT_TEXT] = entry.text or "",
        }
        local out = {}
        for index, detail in wanted do
            out[index] = if details[detail] == nil then "" else details[detail]
        end
        return out
    end,
    DetectedGroup = function(script, index)
        return script.groups ~= nil and script.groups[index] == true
    end,

    -- the region and the people
    GetRegionName = function() return "Test Region" end,
    GetRegionCorner = function() return vector(256000, 256000, 0) end,
    GetEnv = function(_, name) return ENVIRONMENT[name] or "" end,
    OverMyLand = function() return true end,
    GetParcelDetails = function(_, _, wanted)
        local details = {
            [PARCEL_DETAILS_NAME] = "Test Parcel", [PARCEL_DETAILS_DESC] = "", [PARCEL_DETAILS_OWNER] = world.OWNER,
            [PARCEL_DETAILS_GROUP] = NULL_KEY, [PARCEL_DETAILS_AREA] = 65536,
        }
        local out = {}
        for index, detail in wanted do
            out[index] = if details[detail] == nil then "" else details[detail]
        end
        return out
    end,
    GetAgentList = function()
        local out = {}
        for _, avatar in world.avatars do
            if avatar.online then
                table.insert(out, avatar.key)
            end
        end
        return out
    end,
    GetRegionAgentCount = function()
        return #world.functions.GetAgentList()
    end,
    GetAgentSize = function(_, key)
        local avatar = world.avatarOf(key)
        return if avatar and avatar.online then vector(0.45, 0.6, 1.9) else ZERO_VECTOR
    end,
    SameGroup = function(script, key)
        local avatar = world.avatarOf(key)
        return avatar ~= nil and sameGroup(script.object, avatar.group)
    end,
    Key2Name = function(_, key)
        local entry = world.avatarOf(key) or find(world.objects, key)
        return if entry then entry.name else ""
    end,
    GetDisplayName = avatarField("display_name"),
    GetUsername = avatarField("username"),
    Name2Key = function(_, name)
        name = string.lower(string.gsub(name, "%.", " "))
        if not string.find(name, " ", 1, true) then
            name ..= " resident"
        end
        for _, avatar in world.avatars do
            if avatar.online and (string.lower(avatar.name) == name or string.gsub(avatar.username, "%.", " ") == name) then
                return avatar.key
            end
        end
        return NULL_KEY
    end,
    RequestDisplayName = function(script, key) return answer(script, avatarField("display_name")(script, key)) end,
    RequestUsername = function(script, key) return answer(script, avatarField("username")(script, key)) end,
    RequestUserKey = function(script, name)
        for _, avatar in world.avatars do
            if string.lower(name) == avatar.username then
                return answer(script, tostring(avatar.key))
            end
        end
        return answer(script, tostring(NULL_KEY))
    end,
    RequestAgentData = function(script, key, wanted)
        local avatar = world.avatarOf(key)
        local values = if avatar then {
            [DATA_ONLINE] = if avatar.online then "1" else "0", [DATA_NAME] = avatar.name, [DATA_BORN] = "2010-01-01", [DATA_PAYINFO] = "0",
        } else {}
        return answer(script, values[wanted] or "")
    end,

    -- time, and the scripts themselves
    Sleep = function(_, seconds) host.advance(seconds) end,
    GetTime = function(script) return host.clock() - script.started end, -- since it started, or was reset
    GetUnixTime = function() return math.floor(now()) end,
    GetTimestamp = function()
        return os.date("!%Y-%m-%dT%H:%M:%S", math.floor(now())) .. string.format(".%06dZ", math.floor(now() % 1 * 1000000))
    end,
    GetDate = function() return os.date("!%Y-%m-%d", math.floor(now())) end,
    GetGMTclock = function() return now() % 86400 end,
    GetWallclock = function() return math.floor((now() + pacific(math.floor(now()))) % 86400) end,
    SetTimerEvent = function(script, interval) -- the timer of ported scripts; LLTimers asks the runner for its own
        script.timer = if interval > 0 then { interval = interval, due = host.clock() + interval } else nil
    end,
    GetScriptName = function(script) return script.name end,
    ResetScript = function() error(world.RESET, 0) end,
    ResetOtherScript = function(script, name)
        local other = neighbour(script, name)
        if other and other ~= script then
            other.restart = true
        end
    end,
    GetScriptState = function(script, name)
        local other = neighbour(script, name)
        return other ~= nil and not other.dead and not other.stopped and not other.fault
    end,
    SetScriptState = function(script, name, running)
        local other = neighbour(script, name)
        if other then
            other.stopped = not truth(running)
        end
    end,
    GetMemoryLimit = function(script) return script.memoryLimit end,

    -- link messages: every script of a prim they name gets them, the sender's included
    MessageLinked = function(sender, target, num, text, id)
        local from = linkOf(sender)
        for _, script in world.scripts do
            local link = linkOf(script)
            if script.object == sender.object and (target == LINK_SET or link == target
                or (target == LINK_ALL_OTHERS and script.link ~= sender.link)
                or (target == LINK_ALL_CHILDREN and link > LINK_ROOT)
                or (target == LINK_THIS and script.link == sender.link)
                or (target == LINK_ROOT and link == 0)) then
                world.queue(script, "link_message", from, num, text, id)
            end
        end
    end,

    -- permissions
    RequestPermissions = function(script, agent, permissions)
        if permissions == 0 then
            return
        end
        script.requested, script.requestedFrom = permissions, agent
        local given = world.answers
        if type(given) == "function" then
            given = given(agent, permissions)
        end
        if given ~= nil then
            world.queue(script, "run_time_permissions", world.grant(script, if given == true then permissions else given or 0))
        end
    end,
    GetPermissions = function(script) return script.permissions end,
    GetPermissionsKey = function(script) return script.permissionsKey end,

    -- sensors
    Sensor = function(script, name, id, kind, range, arc)
        world.scan(script, { name = name, id = id, type = kind, range = range, arc = arc })
    end,
    SensorRepeat = function(script, name, id, kind, range, arc, rate)
        rate = math.max(rate, MIN_RATE)
        script.sensor = { name = name, id = id, type = kind, range = range, arc = arc, rate = rate, due = host.clock() + rate }
    end,
    SensorRemove = function(script) script.sensor = nil end,

    -- inventory
    GetInventoryType = function(script, name)
        local item = itemOf(script, name)
        return if item then item.type else INVENTORY_NONE
    end,
    GetInventoryNumber = function(script, kind)
        return #names(script.object.inventory, function(item) return kind == INVENTORY_ALL or item.type == kind end)
    end,
    GetInventoryName = function(script, kind, index)
        return names(script.object.inventory, function(item) return kind == INVENTORY_ALL or item.type == kind end)[index] or ""
    end,
    GetInventoryKey = function(script, name)
        local item = itemOf(script, name)
        return if item then item.key else NULL_KEY
    end,
    GetInventoryCreator = function(script, name)
        return if itemOf(script, name) then world.OWNER else NULL_KEY
    end,
    RemoveInventory = function(script, name) script.object.inventory[name] = nil end,
    GetNotecardLine = function(script, name, index)
        local item = itemOf(script, name)
        if not item or not item.lines then
            complain(script, `Couldn't find notecard {name}`)
            return NULL_KEY
        end
        item.cached = true -- from now on ll.GetNotecardLineSync has it
        return answer(script, clip(item.lines[if index < 0 then #item.lines + 1 + index else index] or EOF, 1024))
    end,
    GetNumberOfNotecardLines = function(script, name)
        local item = itemOf(script, name)
        if not item or not item.lines then
            complain(script, `Couldn't find notecard {name}`)
            return NULL_KEY
        end
        item.cached = true
        return answer(script, tostring(#item.lines))
    end,
    GetNotecardLineSync = function(script, name, index)
        local item = itemOf(script, name)
        if not item or not item.lines or not item.cached then
            return NAK
        end
        return clip(item.lines[if index < 0 then #item.lines + 1 + index else index] or EOF, 1024)
    end,
    RezObject = function(script, item, pos, _, rot, start) rez(script, item, pos, rot, start, "") end,
    RezAtRoot = function(script, item, pos, _, rot, start) rez(script, item, pos, rot, start, "") end,
    RezObjectWithParams = function(script, item, options)
        local pos, rot, start, text = script.object.pos, ZERO_ROTATION, 0, ""
        local index = 1
        while index <= #options do
            local flag, value = options[index], options[index + 1]
            if flag == REZ_POS then
                pos = if truth(options[index + 2]) then script.object.pos + value * script.object.rot else value
            elseif flag == REZ_ROT then
                rot = value
            elseif flag == REZ_PARAM then
                start = value
            elseif flag == REZ_PARAM_STRING then
                text = clip(value, 1024)
            end
            index += 1 + (REZ_VALUES[flag] or 1)
        end
        return rez(script, item, pos, rot, start, text)
    end,

    -- HTTP
    HTTPRequest = function(script, url, parameters, body)
        local options = httpOptions(parameters)
        for name in options.headers do
            if string.lower(name) == "content-type" then
                error("Content-Type is set with HTTP_MIMETYPE (mimetype), not with a custom header", 0)
            end
        end
        local recent = 0
        for _, request in world.requests do
            if request.script.object == script.object and host.clock() - request.time < HTTP_WINDOW then
                recent += 1
            end
        end
        if recent >= HTTP_BURST then
            return NULL_KEY
        end
        local id = world.key()
        table.insert(world.requests, {
            script = script, id = id, url = url, parameters = parameters, body = body, time = host.clock(),
            method = options.method, mimetype = options.mimetype, headers = options.headers, max = options.max,
        })
        return id
    end,
    RequestURL = requestURL,
    RequestSecureURL = requestURL,
    ReleaseURL = function(script, url)
        urls[url] = nil
        if script.url == url then
            script.url = nil
        end
    end,
    GetFreeURLs = function(script)
        local free = MAX_URLS
        for _, owner in urls do
            free -= if owner == script then 1 else 0
        end
        return free
    end,
    HTTPResponse = function(_, id, status, body)
        local request = incoming[tostring(id)]
        if request and not request.status then
            request.status, request.body = status, body
        end
    end,
    SetContentType = function(_, id, kind)
        local request = incoming[tostring(id)]
        if request then
            request.content_type = CONTENT_TYPES[kind] or "text/plain"
        end
    end,
    GetHTTPHeader = function(_, id, name) -- a name in lower case: another one matches nothing
        local request = incoming[tostring(id)]
        return if request then request.headers[name] or "" else ""
    end,

    -- linkset data
    LinksetDataWrite = function(script, name, value) return writeData(script, name, value, nil) end,
    LinksetDataWriteProtected = writeData,
    LinksetDataDelete = function(script, name) return writeData(script, name, "", nil) end,
    LinksetDataDeleteProtected = function(script, name, password) return writeData(script, name, "", password) end,
    LinksetDataRead = function(script, name) return script.object.data[name] or "" end,
    LinksetDataReadProtected = function(script, name, password)
        local entry = script.object.protected[name]
        return if entry and entry.password == password then entry.value else ""
    end,
    LinksetDataReset = function(script)
        script.object.data, script.object.protected = {}, {}
        tellData(script.object, LINKSETDATA_RESET, "", "")
    end,
    LinksetDataAvailable = function(script) return DATA_SIZE - dataUsed(script.object) end,
    LinksetDataCountKeys = function(script) return #dataNames(script.object) end,
    LinksetDataListKeys = function(script, first, count) return page(dataNames(script.object), first, count) end,
    LinksetDataFindKeys = function(script, pattern, first, count) return page(dataNames(script.object, pattern), first, count) end,
    LinksetDataCountFound = function(script, pattern) return #dataNames(script.object, pattern) end,
    LinksetDataDeleteFound = function(script, pattern, password)
        local object = script.object
        local deleted, refused = {}, 0
        for _, name in dataNames(object, pattern) do
            local entry = object.protected[name]
            if entry and entry.password ~= password then
                refused += 1
            else
                object.data[name], object.protected[name] = nil, nil
                table.insert(deleted, name)
            end
        end
        if #deleted > 0 then
            tellData(object, LINKSETDATA_MULTIDELETE, table.concat(deleted, ","), "")
        end
        return { #deleted, refused }
    end,
}

-- The error ll.ResetScript stops the script with, before it starts again.
world.RESET = "the script reset itself"

-- What an answer to a permission request changes; the mask that is granted comes back.
function world.grant(script, mask)
    script.permissions = mask
    script.permissionsKey = if mask ~= 0 then script.requestedFrom or script.object.owner else NULL_KEY
    return mask
end

function world.groupOf(script, who)
    return sameGroup(script.object, who)
end

world.reset()
host.world = world
