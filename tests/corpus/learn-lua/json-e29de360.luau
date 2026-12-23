-- Save configuration as JSON
local config = {
    settings = {
        volume = 0.8,
        notifications = true,
        theme = "dark"
    },
    user_preferences = {
        language = "en",
        timezone = "UTC"
    }
}

local json_config = lljson.encode(config)
-- Store json_config in object description or send to server

-- Later, restore configuration
local restored = lljson.decode(json_config)
ll.Say(0, "Volume: " .. restored.settings.volume)
