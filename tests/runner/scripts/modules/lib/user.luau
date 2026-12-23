local counter = require("../counter")
return {
    count = counter.add,
    fail = function(events)
        local missing: any = nil
        print(missing.field)
    end,
}
