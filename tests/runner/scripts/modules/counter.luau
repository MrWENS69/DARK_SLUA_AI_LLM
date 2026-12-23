local value = 0
leaked = "a global of the module"
return {
    add = function()
        value += 1
    end,
    value = function()
        return value
    end,
}
