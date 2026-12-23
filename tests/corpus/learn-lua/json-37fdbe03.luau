local Point = {}
Point.__index = Point

function Point:new(x, y)
    local obj = {x = x, y = y}
    setmetatable(obj, self)
    return obj
end

function Point:__tojson()
    return {
        type = "Point",
        coordinates = {self.x, self.y}
    }
end

local p = Point:new(10, 20)
lljson.encode(p)  -- '{"type":"Point","coordinates":[10,20]}'
