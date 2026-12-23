-- A dictionary parameter is read option by option: a key that is no option is never looked at.
local request = ll.HTTPRequest("https://example.com", {
    method = "POST",
    mimetype = "application/json",
    methd = "PUT", -- $[W4002]
    timeout = 30, -- $[W4002]
    verify_cert = false,
}, "{}")

-- the LSL way, a list of flags and values, is not a dictionary
local other = ll.HTTPRequest("https://example.com", { HTTP_METHOD, "POST" }, "{}")

ll.SetCameraParams({ position = vector(1, 2, 3), focuss = vector(0, 0, 0) }) -- $[W4002]
print(request, other)
