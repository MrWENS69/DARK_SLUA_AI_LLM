-- Listen for touch events
function LLEvents.touch_start(detected: {DetectedEvent})
  -- Say hello in local chat
  ll.Say(0, "Hello, Avatar!")
end
