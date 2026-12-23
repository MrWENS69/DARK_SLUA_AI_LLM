local counter = {
    count = 0
}

setmetatable(counter, {
    __call = function(self, scheduled_time, interval)
        self.count = self.count + 1
        ll.Say(0, "Timer fired " .. self.count .. " times")
    end
})

LLTimers:every(1.0, counter)
