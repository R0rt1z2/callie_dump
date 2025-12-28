--[[
 * Copyright  2025 Amazon.com, Inc. or its affiliates. All rights reserved.
 *
 * AMAZON PROPRIETARY/CONFIDENTIAL
 * StateChangeEventObserver module: listens for 
 * system events describing when Casper is suspended and resumed.

-- lua check warning configuration:
luacheck: no max line length (suppress various 'line too long' warnings)
luacheck: globals (suppress 'setting nonstandard global variable')
luacheck: ignore unused self (suppress warning for unused implicit self parameter in class methods)
luacheck: ignore 611 612 613 614 (suppress various whitespace warnings)
--]]
local TAG = "CasperL_StateChangeEventObserver"
StateChangeEventObserver = { 
  callbacks = {},
  EventType = {ACTIVATE =1, SUSPEND =2}
}

--[[
 * @brief adds a callback to be  invoked when suspend events are received 
 * @param callback - the method to add to the callback list
 * @ return true if the callback was added successfully, false otherwise
 --]]
function StateChangeEventObserver:addEventCallback(callback)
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
function StateChangeEventObserver:removeEventCallback(callback)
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
function StateChangeEventObserver:clearCallbacks()
  self.callbacks = {}
end -- clearCallbacks

--[[
 * @brief helper function which converts callback enumeration values to their string literal equivalents
 * @param eventType - the event type to convert
 * @return utf-8 string containing the string representation of the eventType parameter
 --]]
function StateChangeEventObserver:getEventTypeName(eventType)
  if (eventType == StateChangeEventObserver.EventType.ACTIVATE) then
    return "activate"
  elseif (eventType == StateChangeEventObserver.EventType.SUSPEND) then
    return "suspend"
  else
    return "INVALID"
  end
end

--[[
 * @brief invokes  methods stored in the callback list
 * @param eventType - the type of speech event, one of LISTENING, THINKING, SPEAKING or IDLE
 * @return always returns true
 --]]
function StateChangeEventObserver:onEvent(eventType)
  log_debug(TAG, string.format(" onEvent: received StateChange %s event", self:getEventTypeName(eventType)))

  for _, callback in pairs(self.callbacks) do
    if callback then
      callback:onStateChangeEvent(eventType)
    end
  end
  return true
end -- onEvent

-- register for state change events
addEventBinding("system:suspend", function() return StateChangeEventObserver:onEvent(StateChangeEventObserver.EventType.SUSPEND) end) --luacheck: ignore
addEventBinding("system:activate", function() return StateChangeEventObserver:onEvent(StateChangeEventObserver.EventType.ACTIVATE) end) --luacheck: ignore
