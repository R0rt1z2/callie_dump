--[[
 * Copyright  2025 Amazon.com, Inc. or its affiliates. All rights reserved.
 *
 * AMAZON PROPRIETARY/CONFIDENTIAL
 * AlexaEventObserver module: listens for 
 * Casper system events describing when Alexa is in the listening, thinking, speaking or idle states.

-- lua check warning configuration:
luacheck: no max line length (suppress various 'line too long' warnings)
luacheck: globals (suppress 'setting nonstandard global variable')
luacheck: ignore unused self (suppress warning for unused implicit self parameter in class methods)
luacheck: ignore 611 612 613 614 (suppress various whitespace warnings)
--]]
local TAG = "CasperL_AlexaEventObserver"
AlexaEventObserver = { 
  callbacks = {},
  EventType = {IDLE=1, LISTENING=2, THINKING= 3, SPEAKING=4}
}

--[[
 * @brief adds a callback to be  invoked when Alexa events are received 
 * @param callback - the method to add to the callback list
 * @ return true if the callback was added successfully, false otherwise
 --]]
function AlexaEventObserver:addEventCallback(callback)
    for index, _ in pairs(self.callbacks) do
      if (self.callbacks[index] == callback) then
        log_debug(TAG, string.format("[WARN] addEventCallback: callback %s already registered.", tostring(callback)))
        return false
      end
    end
    table.insert(self.callbacks, callback)
    log_debug(TAG, string.format("addEventCallback: added callback %s. callback count = %d", tostring(callback), #self.callbacks))
    return true
  end -- addEventCallback

--[[
 * @brief removes a method from the callback list
 * @param callback - the method to remove from the callback list
 * @return true if the callback was successfully removed, false otherwise
 * @note iterates the entire callback list and removes duplicate entries
 --]]
function AlexaEventObserver:removeEventCallback(callback)
  local found = false
  for index, _ in pairs(self.callbacks) do
    if (self.callbacks[index] == callback) then
      self.callbacks[index] = nil
      log_debug(TAG, string.format("removeEventCallback: removed callback %s. callback count = %d", tostring(callback), #self.callbacks))
      found = true
    end
  end
  if not found then
    log_debug(TAG, string.format("[WARN] removeEventCallback: callback %s not found.", tostring(callback)))
  end
  return found
end -- removeEventCallback

--[[
 * @brief removes all methods from the callback list
 --]]
function AlexaEventObserver:clearCallbacks()
  self.callbacks = {}
end -- clearCallbacks

--[[
 * @brief helper function which converts callback enumeration values to their string literal equivalents
 * @param eventType - the event type to convert
 * @return utf-8 string containing the string representation of the eventType parameter
 --]]
function AlexaEventObserver:getEventTypeName(eventType)
  if (eventType == AlexaEventObserver.EventType.LISTENING) then
    return "LISTENING"
  elseif (eventType == AlexaEventObserver.EventType.THINKING) then
    return "THINKING"
  elseif (eventType == AlexaEventObserver.EventType.SPEAKING) then
    return "SPEAKING"
  elseif (eventType == AlexaEventObserver.EventType.IDLE) then
    return "IDLE"
  else
    return "INVALID"
  end
end

--[[
 * @brief invokes  methods stored in the callback list
 * @param eventType - the type of speech event, one of LISTENING, THINKING, SPEAKING or IDLE
 * @return always returns true
 --]]
function AlexaEventObserver:onEvent(eventType)
  log_debug(TAG, string.format(" onEvent: received Alexa %s event", self:getEventTypeName(eventType)))

  for _, callback in pairs(self.callbacks) do
    if callback then
      callback:onAlexaEvent(eventType)
    end
  end
  return true
end -- onEvent

-- register for alexa events
addEventBinding("speech:alexa:listening", function(event) return AlexaEventObserver:onEvent(AlexaEventObserver.EventType.LISTENING) end) --luacheck: ignore
addEventBinding("speech:alexa:thinking", function() return AlexaEventObserver:onEvent(AlexaEventObserver.EventType.THINKING) end) --luacheck: ignore
addEventBinding("speech:alexa:speaking", function() return AlexaEventObserver:onEvent(AlexaEventObserver.EventType.SPEAKING) end) --luacheck: ignore
addEventBinding("speech:alexa:finished", function() return AlexaEventObserver:onEvent(AlexaEventObserver.EventType.IDLE) end) --luacheck: ignore
