-- Copyright (c) 2023 - 2024 Amazon.com, Inc. or its affiliates. All rights reserved.
-- AMAZON PROPRIETARY/CONFIDENTIAL
-- ReviewModeManager module:
-- lua check warning configuration:
--     luacheck: no max line length (suppress line too long )
--     luacheck: globals logger speech speechManager utilities (suppress 'setting nonstandard global variable' )
--luacheck: globals log_debug (suppress warnings for methods defined in C++)
--     luacheck: ignore unused self (suppress warning for unused implicit self parameter in class methods)
--      luacheck: ignore 611 612 613 614 (suppress various whitespace warnings)
require ('KeyCodes')
require('logger')
speechManager = require('SpeechManager')

-- base ReviewModeManager object
ReviewModeManager = {
    enabled = false, -- flag indicating whether review mode is enabled
    cursor = nil, -- the cursor object on which to invoke actions
    speechCompleteKey= -1,
    granularityNames  = {"element", "characters", "words", "sentences"}, -- loc strings for granularities
    granularities = {ELEMENTS = 1, CHARACTERS = 2, WORDS = 3, SENTENCES = 4}, -- indices for above granularity names. these  must be in sync with each other
    granularityIndex =1, -- index of the current  granularity
    log = logger:new("ReviewModeManager")
} -- ReviewModeManager

-- @brief assigns a cursor instance to this object on which to invoke actions
function ReviewModeManager:init(cursor)
  self.cursor = cursor
  speechManager:addEventCallback(self)
end -- init

-- @brief enables or disables review mode
function ReviewModeManager:toggleReviewMode()
  if (self.enabled == false) then
    self.log:print(logger.EXTRA, "toggle review mode() enabling review mode")
    speechManager:speak("enable_review_mode", speechManager.TYPE_RES | speechManager.TYPE_SYSTEM) 
    self.enabled= true
    self.granularityIndex = 1
    if not self.cursor.element or not self.cursor.element:traits() then
      -- focus is nil or invalid
      -- call cursor:next to find the first available element under the desktop root
      self.cursor:next()
    end
  else
    self.log:print(logger.EXTRA, "toggle review mode() disabling review mode")
    self.cursor.element = self.cursor.presentationManager:getElement()
    -- use the speechCompleted key with this utterance so input focus is spoken again after the "review mode off" utterance finishes
    self.speechCompleteKey = speechManager:speak("disable_review_mode", speechManager.TYPE_RES | speechManager.TYPE_SYSTEM) 
    self.enabled= false
  end
  input:setReviewMode(self.enabled)
end -- toggleReviewMode

-- @brief select the next speech granularity 
-- @note if the current granularity index is the last one, loops around to the first index
function ReviewModeManager:nextGranularity()
  -- this clamps the granularityIndex to a valid range and also allows the values to loop around, 
  -- i.e. for a list of three granularities, the order would be 1 -> 2 -> 3 -> 1
  self.granularityIndex = math.reverseClamp(self.granularityIndex + 1, 1, #self.granularityNames)
  speechManager:speak(self.granularityNames[self.granularityIndex], speechManager.TYPE_RES | speechManager.TYPE_SYSTEM)
  if (self.granularityIndex == self.granularities.WORDS) then
    self.cursor:setWordGranularityMode()
  elseif (self.granularityIndex == self.granularities.CHARACTERS) then
    self.cursor:setCharacterGranularityMode()
  end
end -- nextGranularity

-- @brief selects the previous granularity level
-- @note if the current granularity index is the first one, loops around to the last
function ReviewModeManager:prevGranularity()
  self.granularityIndex = math.reverseClamp(self.granularityIndex - 1, 1, #self.granularityNames)
  speechManager:speak(self.granularityNames[self.granularityIndex], speechManager.TYPE_RES | speechManager.TYPE_SYSTEM)
  if (self.granularityIndex == self.granularities.WORDS) then
    self.cursor:setWordGranularityMode()
  elseif (self.granularityIndex == self.granularities.CHARACTERS) then
    self.cursor:setCharacterGranularityMode()
  end
end -- prevGranularity

function ReviewModeManager:nextChar()
  -- move forward character by character
  if (self.cursor:nextChar(cursor.NO_SPEECH) == false) then
    if self.cursor.textCursor.isEditable then
      -- don't navigate away from editables
      sound:clunk()
      return 
    end
    -- skip to the next element if there are no more characters
    if (self.cursor:next(cursor.NO_EARCON) == true) then
      -- call next to speak the first character of the element
      self.cursor:nextChar()
    end
  end
end -- nextChar

function ReviewModeManager:prevChar()
  if not self.cursor:prevChar(cursor.NO_EARCON)  then
    if self.cursor.textCursor.isEditable then
      -- don't navigate away from editables
      sound:clunk()
      return 
    end
    -- skip to the previous element if  there are no  more previous characters
    if (ReviewModeManager.cursor:prev(cursor.NO_SPEECH) == true) then
      --  move to the last character of the previous element
      self.cursor:lastChar()
    end
  end
end -- prevChar

function ReviewModeManager:prevWord()
  -- move backward word by word
  if (self.cursor:prevWord(cursor.NO_EARCON) == false) then
    if self.cursor.textCursor.isEditable then
      -- don't navigate away from editables
      sound:clunk()
      return 
    end
    -- skip to the previous element if there are no more words
    if (self.cursor:prev(cursor.NO_SPEECH) == true) then
      -- call lastWord  to speak the last wowrd of the element
      self.cursor:lastWord()
    end
  end
end -- prevWord

function ReviewModeManager:nextWord()
  -- move forward word by word
  if (self.cursor:nextWord(cursor.NO_EARCON) == false) then
    if self.cursor.textCursor.isEditable then
      -- don't navigate away from editables
      sound:clunk()
      return 
    end
    -- skip to the next element if there are no more characters
    if (self.cursor:next(cursor.NO_SPEECH) == true) then
      -- call next to speak the first wowrd of the element
      self.cursor:nextWord()
    end
  end
end -- nextWord

function ReviewModeManager:prevSentence()
  -- move backward sentence by sentence
  if (self.cursor:prevSentence(cursor.NO_EARCON) == false) then
    if self.cursor.textCursor.isEditable then
      -- don't navigate away from editables
      sound:clunk()
      return 
    end
    -- skip to the previous element if there are no more sentences
    if (self.cursor:prev(cursor.NO_SPEECH) == true) then
      -- speak the last sentence of the element
      self.cursor:lastSentence()
    end
  end
end -- prevSentence

function ReviewModeManager:nextSentence()
  -- move forward sentence by sentence
  if (self.cursor:nextSentence(cursor.NO_EARCON) == false) then
    if self.cursor.textCursor.isEditable then
      -- don't navigate away from editables
      sound:clunk()
      return 
    end
    -- skip to the next element if there are no more sentences
    if (self.cursor:next(cursor.NO_SPEECH) == true) then
      -- call nextSentence to speak the first sentence of the element
      self.cursor:nextSentence()
    end
  end
end -- nextSentence

-- @brief  gets whether review mode is currently active
--
--@return true if review mode is currently active, false otherwise
function ReviewModeManager:isReviewModeEnabled()
  return self.enabled
end -- isReviewModeEnabled

-- @brief speaks the next text segment for the  current granularity level
function ReviewModeManager:granularityMoveNext()
  if (self.granularityIndex == self.granularities.ELEMENTS) then
    -- just skip to the next element
    self.cursor:next()
  elseif (self.granularityIndex  == self.granularities.CHARACTERS) then 
    self:nextChar()
  elseif (self.granularityIndex  == self.granularities.WORDS) then 
    self:nextWord()
  elseif (self.granularityIndex  == self.granularities.SENTENCES) then 
    self:nextSentence()
  end -- elseif (self.granularityIndex  == self.granularities.CHARACTERS) 
end -- granularityMoveNext

-- @brief speaks the previous text segment for the current granularity level
function ReviewModeManager:granularityMovePrevious()
  if (self.granularityIndex == self.granularities.ELEMENTS) then
    -- just skip to the previous element
    self.cursor:prev()
  elseif (self.granularityIndex  == self.granularities.CHARACTERS) then 
    self:prevChar()
  elseif (self.granularityIndex  == self.granularities.WORDS) then 
    self:prevWord()
  elseif (self.granularityIndex  == self.granularities.SENTENCES) then 
    self:prevSentence()
  end -- elseif (self.granularityIndex  == ReviewModeManagerself.granularities.CHARACTERS) 
end -- granularityMovePrevious

-- @brief input handler function for review mode
--
-- @note when review mode is active, Casper's input manager sends a different set of input events which this method handles
--
--@param event - data object containing the event name and key code for the button  which was pressed
function ReviewModeManager:InputHandler(event)
  if (event.name == "input:button:chord:review_mode") then
    self:toggleReviewMode()
    return true
  end
  -- handle button presses
  if (event.name == "input:button:review_mode:key_press") then
    local keyCode = event.data["code"] or 0
    
    if (self.cursor == nil) then
      self.log:print(logger.ERROR, " cursor is nil! Cannot invoke actions.")
      return true
    end
    self.log:printf(logger.EXTRA, "inputHandler: key code = %d", keyCode)
    speechManager:stop(speechManager.STOP_USER_ACTION)
    if (keyCode == KeyCodes.UP) then
      self:nextGranularity()
    elseif (keyCode == KeyCodes.DOWN) then
      self:prevGranularity()
    elseif (keyCode == KeyCodes.LEFT) then
      self:granularityMovePrevious()
    elseif (keyCode == KeyCodes.RIGHT) then
      self:granularityMoveNext()
    elseif (keyCode == KeyCodes.SELECT) or (keyCode == KeyCodes.DEBUG_CLICK) then
      if (self.cursor:click() == false) then
        speechManager:speak("not_actionable", speechManager.TYPE_RES | speechManager.TYPE_SYSTEM)
      end
    end
  end -- if (name == "input:review_mode:key_press")
  return true
end -- InputHandler
-- register for review mode key chord
addEventBinding("input:button:chord:review_mode", function(event) return ReviewModeManager:InputHandler(event) end) 
-- register for individual button press events 
addEventBinding("input:button:review_mode:key_press", function(event) return ReviewModeManager:InputHandler(event) end) 

-- @brief invoked when an utterance finishes or is canceled
function ReviewModeManager:onSpeechEvent(event, type)
  -- only handle COMPLETED or CANCELED events
  if (type == speechManager.CallbackType.COMPLETED) or (type == speechManager.CallbackType.CANCELED) then
    if event and event.data then
      local key = event.data["id"] or 0

      if (self.speechCompleteKey== key) then 
        -- speak  the item which currently has input focus
        -- it's either the item which had it when review mode was enabled, 
        -- or it's a new element which received focus  while review mode was active
        self.cursor.presentationManager:clearContext()
        self.cursor.presentationManager:setFocus(self.cursor.element)
      end
    end -- if event and event.data 
  end -- if (type == speechManager.CallbackType.COMPLETED) or (type == speechManager.CallbackType.CANCELED)
end -- onSpeechEvent

-- required to export this module
return ReviewModeManager
