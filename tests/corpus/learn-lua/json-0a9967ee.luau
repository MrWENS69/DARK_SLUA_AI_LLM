-- ✗ Unprotected decode can crash script
local data = lljson.decode(untrusted_input)

-- ✓ Always protect against bad input
local success, data = pcall(lljson.decode, untrusted_input)
if success then
    -- Use data
end
