local counter = {
    count = 0
}

setmetatable(counter, {
    __call = function(self, detected)
        self.count = self.count + 1
        ll.Say(0, "Touch count: " .. self.count)
    end
})

LLEvents:on("touch_start", counter)
