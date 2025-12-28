-- Copyright 2021 - 2024 Amazon.com, Inc. or its affiliates. All rights reserved.
--
-- AMAZON PROPRIETARY/CONFIDENTIAL
-- speechManager module
--
-- lua check warning configuration:
--     luacheck: no max line length (suppress various 'line too long' warnings)
--   (suppress 'setting nonstandard global variable')
--     luacheck: globals labelGenerator roleGenerator stateGenerator speechManager speech
--      luacheck: ignore unused self (suppress unused parameter 'self' warning generated for every function defined with 'function class:funcName syntax')
--    suppress  line contains only whitespace, line contains trailing whitespace, trailing whitespace in string, trailing whitespace in comment  warnings, respectively
--      luacheck: ignore 611 612 613 614
require ('AlexaEventObserver')
settingsManager = require ('SettingsManager') -- luacheck allow defined
utilities = utilities or require('utilities') --luacheck:allow defined
local TAG = "speechManager"
speechManager = { 
  alexaActive = false,
  queue = {},
  callbacks = {},
  CallbackType = {STARTED =0, COMPLETED =1, CANCELED = 2},
  -- speak flags, ordered by priority
  -- utterance cannot be canceled
  TYPE_UNINTERRUPTABLE = 2,
  -- interrupts speech and speaks immediately
  TYPE_ALERT_ASSERTIVE = 4,
  -- speaks at the earliest opportunity without interrupting the current utterance
  TYPE_ALERT_POLITE = 8,
  -- utterance is automatically triggered by UI code
  TYPE_AUTOMATIC = 16,
  -- speech  related to the current focus  initiated automatically by ui code
  TYPE_UPDATE = 32,
  -- speech announcing screen reader system state changes, generally user initiated 
  TYPE_SYSTEM = 64,
  -- input focus or touch target speech initiated by the customer
  TYPE_FOCUS =128,
  --  context items related to the current input focus
  TYPE_FOCUS_CONTEXT = 256,
  -- orientation text spoken when input focus changes, etc.
  TYPE_ORIENTATION_TEXT = 512,
  --  indicates text should be localized prior to speaking
  TYPE_RES = 1024,
  -- indicates utterance should be treated as/contains SSML
  TYPE_SSML = 2048,
    -- indicates text is an arbitrary utf-8 string
    TYPE_STRING = 4096,

  -- default value
  TYPE_NONE = 0,
  -- stop flags
  --stop initiated by an assertive alert
  STOP_ASSERTIVE_ALERT = 2,
  -- stop speech initiated by user action
  STOP_USER_ACTION = 4,
  -- stop speech when a new window is foregrounded
  STOP_WINDOW = 8,
  -- stop speech initiated when TYPE_AUTOMATIC utterances are spoken
  STOP_AUTOMATIC = 16,
  -- stop initiated by an input focus utterance request
  STOP_FOCUS = 32,
  -- pseudo-constant for use in other  modules
  UNINTERRUPTABLE = true,
  INVALID_ID = -1,
  -- logger instance
  log = logger:new(TAG)
}
-- possibly move this to utilities.lua
local function checkFlags(flags, mask)
  return ((flags & mask) == mask)
end

-- @brief local helper which determines if the flags bitfield contains an uninterruptable type
-- @param flags - the bitfield to be checked
-- @return true if the bitfield contains and uninterruptable flag type, false otherwise 
local function hasUninterruptableFlags(flags)
  return checkFlags(flags, speechManager.TYPE_UNINTERRUPTABLE) or checkFlags(flags, speechManager.TYPE_ALERT_ASSERTIVE)
end

-- @brief helper which sends utterances to the  TTS service
-- @param text - UTF-8 text  to be spoken
-- @param utteranceId - unique identifier associated with this request
-- @param flags -  context metadata associated with this request
local function enqueueSpeech(text, utteranceId, flags)
  -- cache the current utterance context data
  table.insert(speechManager.queue, {flags = flags, utteranceId = utteranceId})
  -- then enqueue this utterance with the TTS service
  speech:speak(text, utteranceId, hasUninterruptableFlags(flags), checkFlags(flags, speechManager.TYPE_SSML))
  speechManager.log:printf(logger.DEBUG, "speak: enqueued utterance with id = %d, flags = %d, text = [%s]", utteranceId, flags, text)
end

-- @brief stops any ongoing speech
-- @param flags - bitfield which characterizes the stop request
-- @return true if speech was stopped, false otherwise
function speechManager:stop(flags)
  local stopHelper = function(flags)
    self.log:printf(logger.EXTRA, "speechManager.stop: stopping speech, flags = [%d]", flags)
    -- allow assertive alerts to interrupt each other
    local forceStop = checkFlags(flags, self.STOP_ASSERTIVE_ALERT)

    -- tell KeplerSpeechManager to cancel all pending and in-progress utterances 
    speech:stop(forceStop)

    if (true == forceStop) then
      -- dump the entire queue
      self.queue = {}
    else
      for index, item in ipairs(self.queue) do
        -- remove  all non-interruptable items from the queue. KeplerSpeechManager will take care of skipping uninterruptable utterances
        if not hasUninterruptableFlags(item.flags) then
          self.queue[index] = nil
        end
      end
    end
    return true
  end -- stopHelper

  flags = flags or 0

  if (next(self.queue) == nil)then
    -- speech is already stopped
    self.log:print(logger.SPAM, "speechManager:stop: queue is empty")
    -- but stop anyway
    return stopHelper(flags)
  end
  local front = self.queue[1]
  if not front or not front.flags then
    self.log:print(logger.DBGWARN, "stop: queue.front is nil or invalid.")
    return stopHelper()
  end

  if (checkFlags(front.flags, self.TYPE_UNINTERRUPTABLE) == true) then
    self.log:printf(logger.INFO, "stop: current utterance with id %d is uninterruptable. Stop request for this utterance will be ignored.", front.utteranceId)
    -- KeplerSpeechManager::stop skips over uninterruptable utterances and clears the rest of the queue
    return stopHelper(flags)
  elseif (checkFlags(front.flags, self.TYPE_ALERT_ASSERTIVE) == true)  then
    self.log:printf(logger.INFO, "stop: current utterance with id %d is an assertive alert. Stop request for this utterance will be ignored.", front.utteranceId)
    -- KeplerSpeechManager::stop skips over assertive alerts and clears the rest of the queue
    return stopHelper(flags)
  end

  if (checkFlags(flags, self.STOP_USER_ACTION) == true) then
    -- user interaction can stop any utterance types other than those handled above
    return stopHelper(flags)
  end

  if (checkFlags(flags, self.STOP_WINDOW) == true) then
    -- newly foregrounded windows can stop any utterance types other than those handled above
    return stopHelper(flags)
  end

  -- handle automatic text requests
  if (checkFlags(flags, self.STOP_AUTOMATIC) == true) then
    -- allow automatic text utterances to interrupt each other
    if (checkFlags(front.flags, self.TYPE_AUTOMATIC) == true) then
      return stopHelper(flags)
    end
    -- but don't allow them to stop input focus events
    if (checkFlags(front.flags, self.TYPE_FOCUS) == true) or
    (checkFlags(front.flags, self.TYPE_FOCUS_CONTEXT) == true) or 
    (checkFlags(front.flags, self.TYPE_ORIENTATION_TEXT) == true) then
      self.log:print(logger.INFO, "stop: current utterance is an input focus event and STOP_AUTOMATIC was requested. ignoring.")
      return false
    end
  end

  -- handle input focus requests
  if(checkFlags(flags, self.STOP_FOCUS) == true) then
    if (checkFlags(front.flags, self.TYPE_AUTOMATIC) == true) then
      -- don't allow input focus events to interrup automatic text
      self.log:print(logger.SPAM, "stop: STOP_FOCUS was requested but current utterance has TYPE_AUTOMATIC. ignoring")
      return false
    elseif (checkFlags(front.flags, self.TYPE_SYSTEM) == true) then
      -- don't allow input focus to interrupt system  utterances
      self.log:print(logger.SPAM, "stop: STOP_FOCUS was requested but current utterance has TYPE_SYSTEM. ignoring")
      return false
    elseif (checkFlags(front.flags, self.TYPE_UPDATE) == true) then
      -- don't allow input focus to interrupt update utterances
      self.log:print(logger.SPAM, "stop: STOP_FOCUS was requested but current utterance has TYPE_UPDATE. ignoring")
      return false
    elseif (checkFlags(front.flags, self.TYPE_ALERT_POLITE) == true) then
      -- don't allow input focus to interrupt polite alerts utterances
      self.log:print(logger.SPAM, "stop: STOP_FOCUS was requested but current utterance has TYPE_ALERT_POLITE. ignoring")
      return false
    end
  end

  -- do not  interrupt TYPE_AUTOMATIC or TYPE_UPDATE utterances unless  user input is received
  if (checkFlags(front.flags, self.TYPE_AUTOMATIC) == true) then
    self.log:print(logger.SPAM, "speechManager.stop: current utterance has type AUTOMATIC and user interupt was not requested. ignoring")
    return false
  elseif(checkFlags(front.flags, self.TYPE_UPDATE) == true)then
    self.log:print(logger.SPAM, "speechManager.stop: current utterance has type UPDATE and user interrupt was not requested. ignoring.")
    return false
  end
  
  -- if execution gets this far, stop speech
  return stopHelper(flags)
end -- stop

-- @brief speak the supplied text
-- @param text - the text to be sent to TTS
-- @param flags - bitfield describing the context for this speech
-- @return utterance Id  to associate with this speech if successful, -1 otherwise
function speechManager:speak(text, flags)
  if not text or (text == "") then
    self.log:print(logger.DBGWARN, "speak: text is nil or empty")
    return self.INVALID_ID
  elseif not flags then
    self.log:print(logger.WARN, "speak: mandatory flags parameter is missing. Ignoring request.")
    return self.INVALID_ID
  elseif (true == self.alexaActive ) then
    self.log:printf(logger.DEBUG, "speak: Alexa is currently  active. Ignoring request with text [%s] and flags [%d]", tostring(text), flags)
    return self.INVALID_ID
  end

  if (checkFlags(flags, self.TYPE_RES) == true) then
    text = speech:localize(text)
  end

  if (checkFlags(flags, self.TYPE_ALERT_ASSERTIVE) == true) then
    self.log:print(logger.EXTRA, "speak: stopping current speech before speaking ASSERTIVE ALERT")
    self:stop(self.STOP_ASSERTIVE_ALERT)
  end

  if (checkFlags(flags, self.TYPE_FOCUS) == true) then
    self:stop(self.STOP_FOCUS)
  end

  if (checkFlags(flags, self.TYPE_SYSTEM) == true) then
    -- stop speech  when speaking a system status utterance
    self:stop(self.STOP_USER_ACTION)
  end

  -- NOTE: all other utterance types will not stop the current utterance before speaking

  local utteranceId = system:getMillisecondsSinceEpoch()
  if (type(text) == "table") then
    for i = 1, (#text - 1) do
      enqueueSpeech(text[i], 0, flags)
    end
    enqueueSpeech(text[#text], utteranceId, flags)
  else
    enqueueSpeech(text, utteranceId, flags)
  end
  return utteranceId
end

function speechManager:prepare(utterances)
  for utterance,_ in pairs(utterances) do
    speech:prepare(utterance)
  end
end

function speechManager:prepareRes(res)
  for r,_ in pairs(res) do
    speech:prepareRes(r)
  end
end

-- @brief adds a callback to be  invoked when a speech event is received from TTS
-- @param callback - the method to add to the callback list
-- @ return true if the callback was added successfully, false otherwise
function speechManager:addEventCallback(callback)
  for index, _ in pairs(self.callbacks) do
    if (self.callbacks[index] == callback) then
      return false
    end
  end
  table.insert(self.callbacks, callback)
  return true
end -- addEventCallback

-- @brief removes a method from the callback list
-- @param callback - the method to remove from the callback list
-- @return true if the callback was successfully removed, false otherwise
function speechManager:removeEventCallback(callback)
  -- find callback in list, removes duplicates
  for index, _ in pairs(self.callbacks) do
    if (self.callbacks[index] == callback) then
      self.callbacks[index] = nil
      return true
    end
  end
  return false
end -- removeEventCallback

-- @brief removes all methods from the callback list
function speechManager:clearCallbacks()
  self.callbacks = {}
end -- clearCallbacks

-- @brief invokes  methods stored in the callback list
-- @param event - data to pass with the callback invocation containing event name and utterance id
-- @param type - the type of speech event, one of STARTED, COMPLETED or CANCELED
function speechManager:onSpeechEvent(event, cbType)
  local utteranceId = event.data["id"] or 0
  local front = self.queue[1]
  if not front then
    self.log:print(logger.DBGWARN, "onSpeechEvent: queue is empty or queue.front is invalid")
  elseif (front.utteranceId ==  utteranceId) then
    if (cbType == self.CallbackType.CANCELED)  then
      table.remove(self.queue, 1)
      self.log:printf(logger.EXTRA, "onSpeechEvent: utterance with id %d canceled. queue.size now = %d", front.utteranceId, #self.queue)
    elseif (cbType == self.CallbackType.COMPLETED) then
      table.remove(self.queue, 1)
      self.log:printf(logger.EXTRA, "onSpeechEvent: utterance with id %d complete. queue.size now = %d", front.utteranceId, #self.queue)
    else
      self.log:printf(logger.EXTRA, "onSpeechEvent: utterance with id %d  started,  queue size now = %d", utteranceId, #self.queue)
    end
  elseif (0 ~= utteranceId) then
    -- long multi-chunk utterances may have multiple callback events where all 
    -- but the last utteranceId will be zero and should not be checked against queue.front
    self.log:printf(logger.DBGWARN, "onSpeechEvent: event utterance id %d does not match queue.front utteranceId %d", utteranceId, front.utteranceId )
  end

  for _, callback in pairs(self.callbacks) do
    if callback and (0 ~= utteranceId )then
      -- this conditional is intentionally structured this way to optimize string comparisons 
      if (type(callback) ~= "function") then
        callback:onSpeechEvent(event, cbType)
      else 
        callback(event, cbType)
      end
    end
  end
end -- onSpeechEventCallback

-- @brief callback method invoked when speech:start event is received
-- @param event - data associated with the speech:start event to pass to speechManager
local function onSpeechStarted(event)
  speechManager:onSpeechEvent(event, speechManager.CallbackType.STARTED)
  return true
end -- onSpeechStarted
addEventBinding("speech:start", onSpeechStarted)

-- @brief callback method invoked when speech:complete event is received
-- @param event - data associated with the speech:complete event to pass to speechManager
local function onSpeechCompleted(event)
  speechManager:onSpeechEvent(event, speechManager.CallbackType.COMPLETED)
  return true
end -- onSpeechCompleted
addEventBinding("speech:complete", onSpeechCompleted)

-- @brief callback method invoked when speech:cancel event is received
-- @param event - data associated with the speech:cancel event to pass to speechManager
local function onSpeechCanceled(event)
  speechManager:onSpeechEvent(event, speechManager.CallbackType.CANCELED)
  return true
end -- onSpeechCanceled
addEventBinding("speech:cancel", onSpeechCanceled)

--[[
 * @brief callback method invoked when an AlexaEventObserver event is received
 * @param eventType - the type of event received from AlexaEventObserver
 --]]
function speechManager:onAlexaEvent(eventType)
  self.alexaActive = (eventType ~= AlexaEventObserver.EventType.IDLE) 
end -- onAlexaEvent

-- required to export this module
return speechManager
