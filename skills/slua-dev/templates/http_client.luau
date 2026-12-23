--!strict
-- Sends a JSON request to a web service and reads the JSON answer. The options of the request are
-- a dictionary: a misspelt option would be ignored without an error, sluaint reports it (W4002).

local URL = "https://example.com/api/visits"

local request: uuid? = nil

local function send(avatar: uuid)
    request = ll.HTTPRequest(URL, {
        method = "POST",
        mimetype = "application/json",
        max_body_length = 4096,
    }, lljson.encode({ avatar = tostring(avatar), name = ll.GetDisplayName(avatar) }))
end

LLEvents:on("http_response", function(request_id: uuid, status: number, _metadata: { any }, body: string)
    if request_id ~= request then
        return
    end
    request = nil
    if status ~= 200 then
        print(`The service answered {status}.`)
        return
    end
    -- lljson.decode raises an error on invalid JSON: never trust what comes from outside
    local ok, answer = pcall(lljson.decode, body)
    if not ok or type(answer) ~= "table" then
        print("The service did not answer JSON.")
        return
    end
    print(`Visits so far: {answer.count or "unknown"}`)
end)

LLEvents:on("touch_start", function(events: { DetectedEvent })
    if not request then
        send(events[1]:getKey())
    end
end)
