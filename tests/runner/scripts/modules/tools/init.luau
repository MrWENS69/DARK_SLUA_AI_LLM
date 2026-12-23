LLEvents:on("changed", function(flags)
    print("a module hears", flags)
end)
return {
    name = "tools",
    sees = function(name)
        return mine
    end,
}
