--!strict
-- Gives the object a URL and answers the requests it receives. A URL is lost when the region
-- restarts or the object moves to another one: it is requested again.

local url: string? = nil
local urlRequest: uuid? = nil
local hits = 0

local function requestUrl()
    if url then
        ll.ReleaseURL(url)
        url = nil
    end
    urlRequest = ll.RequestURL()
end

LLEvents:on("http_request", function(request_id: uuid, method: string, body: string)
    if request_id == urlRequest then
        -- the answer to ll.RequestURL comes through the same event
        urlRequest = nil
        if method == URL_REQUEST_GRANTED then
            url = body
            print(`Listening on {body}`)
        else
            print(`No URL: {body}`)
        end
        return
    end
    if method ~= "GET" then
        ll.HTTPResponse(request_id, 405, "GET only")
        return
    end
    hits += 1
    ll.SetContentType(request_id, CONTENT_TYPE_JSON)
    ll.HTTPResponse(request_id, 200, lljson.encode({
        object = ll.GetObjectName(),
        region = ll.GetRegionName(),
        hits = hits,
    }))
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
