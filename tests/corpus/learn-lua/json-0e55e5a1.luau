local bad = {
    func = function() end  -- Error: cannot encode functions
}
lljson.encode(bad)  -- Raises error
