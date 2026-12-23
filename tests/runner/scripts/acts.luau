-- Does what the test asks for with a link message, and says what comes back.
local act = {}

function act.identity()
    print(ll.GetObjectName(), ll.GetObjectDesc(), ll.GetOwner(), ll.GetLinkNumber(), ll.GetNumberOfPrims(), ll.GetScriptName())
    ll.SetObjectName("Renamed")
    ll.SetObjectDesc(string.rep("d", 200))
    print(ll.GetObjectName(), #ll.GetObjectDesc(), ll.Key2Name(ll.GetKey()))
end
function act.move()
    ll.SetRegionPos(vector(10, 20, 30))
    ll.SetRot(ll.Euler2Rot(vector(0, 0, math.pi)))
    ll.SetScale(vector(100, 1, 0))
    print(ll.GetPos(), ll.VecDist(ll.Rot2Fwd(ll.GetRot()), vector(-1, 0, 0)) < 0.001, ll.VecDist(ll.GetScale(), vector(64, 1, 0.01)) < 0.001)
    print(table.unpack(ll.GetObjectDetails(ll.GetKey(), { OBJECT_NAME, OBJECT_POS, OBJECT_PRIM_COUNT, OBJECT_TOTAL_SCRIPT_COUNT })))
end
function act.people()
    local jane = ll.Name2Key("jane.doe")
    print(ll.Key2Name(jane), ll.GetUsername(jane), ll.GetDisplayName(jane), ll.SameGroup(jane), ll.GetAgentSize(jane).z > 1, #ll.GetAgentList(AGENT_LIST_REGION, {}))
    print(ll.Name2Key("nobody") == NULL_KEY, ll.Key2Name(ll.GenerateKey()) == "", ll.GetObjectDetails(ll.GenerateKey(), { OBJECT_NAME })[1])
end
function act.lookups()
    ll.RequestAgentData(ll.Name2Key("jane.doe"), DATA_ONLINE)
    ll.RequestUsername(ll.Name2Key("jane.doe"))
    ll.RequestUserKey("jane.doe")
end
function act.say()
    ll.Whisper(5, "whisper")
    ll.Say(5, "say")
    ll.Shout(5, "shout")
    ll.RegionSay(5, "region")
    ll.RegionSay(0, "never")
end
function act.listen()
    local first = ll.Listen(5, "", NULL_KEY, "")
    print(ll.Listen(5, "", "", "") == first, ll.Listen(6, "", NULL_KEY, "") == first)
end
function act.listens()
    for channel = 1, 66 do
        ll.Listen(channel, "", NULL_KEY, "")
    end
end
function act.dialogs()
    ll.Dialog(ll.GetOwner(), "", { "a" }, -1)
    ll.Dialog(ll.GetOwner(), string.rep("x", 512), { "a" }, -1)
    ll.Dialog(ll.GetOwner(), "many", table.create(13, "a"), -1)
    ll.Dialog(ll.GetOwner(), "long", { string.rep("x", 25) }, -1)
    ll.Dialog(ll.GetOwner(), "fine", {}, -5)
    ll.Listen(-5, "", ll.GetOwner(), "")
end
function act.box()
    ll.Listen(-6, "", ll.GetOwner(), "")
    ll.TextBox(ll.GetOwner(), "your name?", -6)
end
function act.sensor()
    ll.Sensor("", NULL_KEY, AGENT, 10, math.pi)
end
function act.ahead()
    ll.Sensor("", NULL_KEY, 0, 96, math.pi / 4)
end
function act.watch()
    ll.SensorRepeat("", NULL_KEY, AGENT, 10, math.pi, 5)
end
function act.unwatch()
    ll.SensorRemove()
end
function act.inventory()
    print(ll.GetInventoryNumber(INVENTORY_ALL), ll.GetInventoryNumber(INVENTORY_NOTECARD), ll.GetInventoryName(INVENTORY_NOTECARD, 1), ll.GetInventoryName(INVENTORY_NOTECARD, 3) == "")
    print(ll.GetInventoryType("ball") == INVENTORY_OBJECT, ll.GetInventoryType("none") == INVENTORY_NONE, ll.GetInventoryKey("none") == NULL_KEY, ll.GetInventoryKey("ball") ~= NULL_KEY)
    ll.RemoveInventory("ball")
    print(ll.GetInventoryNumber(INVENTORY_ALL))
end
function act.cache()
    print(ll.GetNotecardLineSync("notes", 1) == NAK)
    ll.GetNumberOfNotecardLines("notes")
    print(ll.GetNotecardLineSync("notes", 1), ll.GetNotecardLineSync("notes", 9) == EOF)
end
function act.missing()
    print(ll.GetNotecardLine("nothing", 1) == NULL_KEY)
end
function act.rez()
    ll.RezObject("ball", vector(1, 2, 3), ZERO_VECTOR, ZERO_ROTATION, 42)
    print(ll.RezObjectWithParams("ball", { REZ_FLAGS, REZ_FLAG_TEMP, REZ_POS, vector(0, 0, 1), true, false, REZ_PARAM, 7, REZ_PARAM_STRING, "hello" }) ~= NULL_KEY)
    print(ll.RezObjectWithParams("nothing", {}) == NULL_KEY)
end
function act.fetch()
    print(ll.HTTPRequest("https://example.com", { method = "PUT", max_body_length = 10, custom_header = { ["X-A"] = "1" } }, "body") ~= NULL_KEY)
end
function act.list()
    ll.HTTPRequest("https://example.com", { HTTP_METHOD, "DELETE", HTTP_CUSTOM_HEADER, "X-B", "2", HTTP_MIMETYPE, "text/css" }, "")
end
function act.flood()
    local refused = 0
    for _ = 1, 30 do
        refused += if ll.HTTPRequest("https://example.com", {}, "") == NULL_KEY then 1 else 0
    end
    print(refused)
end
function act.serve()
    ll.RequestURL()
end
function act.protected()
    print(ll.LinksetDataWriteProtected("secret", "value", "pass"), ll.LinksetDataWrite("secret", "x") == LINKSETDATA_EPROTECTED)
    print(ll.LinksetDataRead("secret") == "", ll.LinksetDataReadProtected("secret", "pass"), ll.LinksetDataReadProtected("secret", "wrong") == "")
    print(ll.LinksetDataDeleteProtected("secret", "wrong") == LINKSETDATA_EPROTECTED, ll.LinksetDataAvailable() == 131072 - 6 - 5 - 32)
end
function act.search()
    for _, name in { "user:b", "user:a", "other" } do
        ll.LinksetDataWrite(name, "1")
    end
    print(table.concat(ll.LinksetDataFindKeys("^user:", 1, 0), ","), ll.LinksetDataCountFound("a$"), #ll.LinksetDataFindKeys("(", 1, 0))
    print(table.concat(ll.LinksetDataDeleteFound("^user:", ""), ","), ll.LinksetDataCountKeys())
end
function act.quota()
    local written, value = 0, string.rep("x", 4092)
    while ll.LinksetDataWrite(string.format("k%03d", written), value) == LINKSETDATA_OK do
        written += 1
    end
    print(written, ll.LinksetDataAvailable(), ll.LinksetDataWrite("more", "x") == LINKSETDATA_EMEMORY)
end
function act.clocks()
    print(ll.GetTimestamp(), ll.GetDate(), ll.GetGMTclock(), ll.GetWallclock())
end
function act.delays()
    local before = ll.GetTime()
    ll.SetPos(vector(1, 1, 1))
    ll.InstantMessage(ll.GetOwner(), "hi")
    print(math.floor((ll.GetTime() - before) * 10 + 0.5) / 10)
end
function act.neighbours()
    print(ll.GetScriptState("other"), ll.GetScriptState("nobody"))
    ll.ResetOtherScript("other")
end
function act.stop()
    ll.SetScriptState("other", false)
    print(ll.GetScriptState("other"))
end
function act.start()
    ll.SetScriptState("other", true)
end
function act.ask()
    ll.RequestPermissions(ll.GetOwner(), PERMISSION_TAKE_CONTROLS)
end
function act.wind()
    print(ll.Wind(ZERO_VECTOR))
end
function act.die()
    ll.Die()
end

LLEvents:on("link_message", function(sender, num, text, id)
    act[text]()
end)
LLEvents:on("listen", function(channel, name, id, message)
    print(`heard {channel} {name}: {message}`)
end)
LLEvents:on("dataserver", function(query, data)
    print(`data: {data}`)
end)
LLEvents:on("sensor", function(events)
    local names = {}
    for index, event in events do
        names[index] = event:getName()
    end
    print("sensor: " .. table.concat(names, ","))
end)
LLEvents:on("no_sensor", function()
    print("no_sensor")
end)
LLEvents:on("object_rez", function(id)
    print("rezzed " .. ll.Key2Name(id))
end)
LLEvents:on("on_rez", function(parameter)
    print("on_rez", parameter, ll.GetStartParameter(), ll.GetStartString())
end)
LLEvents:on("http_response", function(request, status, metadata, body)
    print(`response {status} {body} {#metadata}`)
end)
LLEvents:on("http_request", function(id, method, body)
    if method == URL_REQUEST_GRANTED or method == URL_REQUEST_DENIED then
        return
    end
    ll.SetContentType(id, CONTENT_TYPE_JSON)
    ll.HTTPResponse(id, 201, `{method} {ll.GetHTTPHeader(id, "x-path-info")}?{ll.GetHTTPHeader(id, "x-query-string")} {body} {ll.GetHTTPHeader(id, "x-token")}`)
end)
LLEvents:on("run_time_permissions", function(permissions)
    print("permissions", permissions, ll.GetPermissions(), ll.GetPermissionsKey())
end)
LLEvents:on("money", function(id, amount)
    print(`{ll.Key2Name(id)} paid {amount}`)
end)
LLEvents:on("changed", function(flags)
    print("changed", flags)
end)
for _, event in { "touch_start", "touch", "touch_end", "collision_start", "collision", "collision_end" } do
    LLEvents:on(event, function(events)
        print(event, events[1]:getName(), events[1]:getType() == AGENT, events[1]:getLinkNumber())
    end)
end
