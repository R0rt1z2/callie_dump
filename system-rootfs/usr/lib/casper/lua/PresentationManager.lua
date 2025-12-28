-- Copyright (c) 2024- 2025  Amazon.com, Inc. or its affiliates. ALL RIGHTS RESERVED.
--
-- AMAZON PROPRIETARY/CONFIDENTIAL
-- Presentation manager module:
--  gathers utterance text for the current touch target/input focus and  other elements which may be spoken
--  then submits the collated data to speechManager
--
-- lua check warning configuration:
--     luacheck: no max line length (suppress line too long )
--     luacheck: globals cursor logger SpeechManager utilities (suppress 'setting nonstandard global variable' )
--     luacheck: globals accessibility speech  system timer(suppress warnings for methods defined in C++)
--     luacheck: ignore unused self (suppress warning for unused implicit self parameter in class methods)
--      luacheck: ignore 611 612 613 614 (suppress various whitespace warnings)
require('PresentationManagerAbstract')
utilities = utilities or require('utilities') --luacheck:allow defined

local TIMER_NAME = "presentation_manager:next_utterance"
local TIMER_EXPIRED_EVENT_NAME = string.format("timer:expired:%s", TIMER_NAME)
local TIMER_DELAY_MIN = 125
local TIMER_DELAY_MAX = 500

PresentationManager = PresentationManagerAbstract:new()
local this = nil

-- @brief initializes this specific instance of PresentationManager
function PresentationManager:init()
  self.labels = {}
  self.orientationTextIds = {}
  self.usageHints = {}
  self.headers = {}
  self.summaries = {}
  self.updatedText = {}
  timer:set(TIMER_NAME , self:calculateTimerDelay(), false, true) -- half second max, non-repeating, deferred start
  -- store a file local  reference to this instance for the onTimerExpired callback
  this = self
end

-- @brief builds a list of utterances to speak when a new focus is set
function PresentationManager:buildUtteranceList()
  self:addHeaderList()
  self:addUpdatedTextList()
  self:addOrientationText(self.element)
  self:addContextLabels(self.element)
  -- add the  input focus element itself to the utterance list
  self:addFocusLabel()
  self:addUsageHints(self.element)
  self:addSummaryList()
  self:addDescribedBy(self.element)
end -- buildUtteranceList

-- @brief determines whether the speech queue should be spoken when setFocus is called
-- @return true if the queue should be sent to speech manager, false otherwise
function PresentationManager:shouldSpeakQueue()
  -- special case for keyboard keys
  local props = self.element:props()
  if props and props.test_id and string.find(props.test_id, "key_") then -- replace string.find with a keyboardKey trait check if/when silverstone adds the corresponding markup
    if (props.test_id  == self.keyboardKey) then
      -- don't speak when the test_id of this keyboard key is identical to the previous  input focus'
      self.log:print(logger.EXTRA, "keyboard key is identical.  suppressing speech.")
      return false
    end
    -- record this new keyboard key
    self.keyboardKey = props.test_id
  else 
    -- not a keyboard key
    self.keyboardKey = nil
  end -- special keyboard key handling
  return true
end

-- @brief clears the cached context labels, usage hints, automatic text and keyboard key state
function PresentationManager:clearContext()
  self.labels = {}
  self.usageHints = {}
  self.headers = {}
  self.summaries = {}
  self.keyboardKey = nil
end

-- @brief invoked when the main changeset processing loop is complete
function PresentationManager:processComplete()
  -- handle header and  summary lists
  local output = {}
  for _, id in pairs(self.headers) do
    table.insert(output, id)
  end
  self.headers = {}
  local playSound = false
  for _, id in pairs(self.summaries) do
    table.insert(output, id)
    playSound = true
  end
  if (playSound == true) then
    sound:window()
  end
  self.summaries = {}

  local size = #output
  if (size> 0) then
    self.log:printf(logger.EXTRA, "processComplete: enqueuing %d automatic text items", size)

    speechManager:stop(speechManager.STOP_AUTOMATIC)
    self:stop()
    table.sort(output)
    for _, id in pairs(output) do
      self:addItem(id, speechManager.TYPE_AUTOMATIC)
    end

    if (next(self.updatedText) ~= nil) then
      for _, text in pairs(self.updatedText) do
        self:addItem(id, speechManager.TYPE_AUTOMATIC)
      end
    self.updatedText = {}
    end
    -- start speaking the queue 
    self:speak()
  end

  PresentationManagerAbstract.processComplete(self)
end

-- @brief adds any  automatically spoken header text to the utterance list
function PresentationManager:addHeaderList()
  table.sort(self.headers)
  for _, id in pairs(self.headers) do
    self:addItem(id, speechManager.TYPE_AUTOMATIC)
  end
  self.headers = {}
end -- addHeaders

-- @brief add  automatically spoken summary items to the utterance list and play the window earCon 
function PresentationManager:addSummaryList()
  table.sort(self.summaries)
  local playSound = false
  for _, id in pairs(self.summaries) do
    self:addItem(id, speechManager.TYPE_AUTOMATIC)
    playSound = true
  end

  if (true == playSound) then
    sound:window()
  end
  self.summaries = {}
end -- addSummaries

-- @brief adds updated text for previously spoken header or summary elements to the utterance list
function PresentationManager:addUpdatedTextList()
  for _, text in pairs(self.updatedText) do
    self:addItem(text, speechManager.TYPE_AUTOMATIC)
  end
  self.updatedText = {}
end -- addUpdatedTextList

-- @brief find and add orientation text for the current focus to the utterance list
-- @param element - the current input focus element
function PresentationManager:addOrientationText(element)
  local text = self:buildOrientationText(element)
  for _, string in pairs(text) do
    self:addItem(string, speechManager.TYPE_ORIENTATION_TEXT) 
  end
end -- addOrientationText

-- @brief adds any context labels for the given element to the utterance list
-- @param element - the element for which to collect context labels
function PresentationManager:addContextLabels(element)
  if (SettingsManager.speakContext  == true) then
    local labels = nil
    labels, self.labels  = self:buildLabels(element)
    for _, label in pairs(labels) do
      self:addItem(label, speechManager.TYPE_FOCUS) 
    end
  end -- if (SettingsManager.speakContext  == true)
end -- addLabels

-- @brief add any usage hints for the focused element  to the utterance list
function PresentationManager:addUsageHints()
  if (SettingsManager.speakUsageHints  == true) then 
    -- generate any usage hints  starting from the focused element up to the desktop root
    local hints = nil
    hints, self.usageHints  = self:buildUsageHints(self.element)
    for _, hint in pairs(hints) do
      self:addItem(hint, speechManager.TYPE_FOCUS_CONTEXT) 
    end
  end -- if (SettingsManager.speakUsageHints  == true) 
end -- addUsageHints

-- @brief add any describedBy items for the focused element to the utterance list
function PresentationManager:addDescribedBy()
  if (SettingsManager.speakDescribedBy  == true) then
    local traits = self.element:traits()
    if (traits and traits.relationships and traits.relationships.describedBy) then
      self:addList(traits.relationships.describedBy, speechManager.TYPE_FOCUS_CONTEXT)
    end
  end -- if (SettingsManager.speakDescribedBy  == true) 
end -- addDescribedBy

-- @brief adds elements with the header role
-- @param list - list of element ids to add
function PresentationManager:addHeaders(list)
  if next(list) == nil then
    return
  end
  for _, id in pairs(list) do
    table.insert(self.headers, id)
  end
end

-- @brief adds elements with summary role 
-- @param list - list of  element ids
function PresentationManager:addSummaries(list)
  if (next(list) == nil) then
    return
  end
  for _, id in pairs(list) do
    table.insert(self.summaries, id)
  end
end

-- @brief adds updated text for headers or summaries  which were previously spoken
-- @param text - updated text string to be spoken
-- @note precondition: updated strings are correctly sorted in desired speaking order
function PresentationManager:addUpdatedText(text)
  if text and (text ~= "") then
    table.insert(self.updatedText, text)
  end
end

-- @brief stops speaking and cancels any pending timers
-- @note overrides the base class implementation
function PresentationManager:stop()
  -- stop the timer first so it doesn't  trigger while this method is executing
  timer:stop(TIMER_NAME ) 
  -- call the base class stop method
  PresentationManagerAbstract.stop(self)
end -- stop

-- @brief walks up the tree collecting labels for collection containers and other textual elements
-- @param element - the element from whose parent to begin traversal
-- @return table containing unique labels, table containing ids of all found labels
function PresentationManager:buildLabels(element)
      -- helper which gets description,  caption or on-screen text from a given element
  -- returns empty string if the element does not contain  a text label 
  local getLabelText = function(element)
    local props = element:props()
    if props then
      if props.role and ((props.role == "summary") or (props.role == "header")) then
        -- ignore these elements as they are automatically spoken elsewhere
        return ""
      elseif (utilities:isRedundantText(element) == true) then
        return ""
      end 
      if props.description  then
        return props.description
      end
    end
    local text = utilities:getText(element)
    if (text ~= "") then
      return text
    end
    local traits = element:traits()
    if traits and traits.collection and traits.collection.caption  then
      return traits.collection.caption
    end
    -- if we get this far the element does not have any kind of text
    return ""
  end -- getLabelText 
  
  -- start traversal from the element's parent to avoid speaking the element itself
  return self:buildStringTable(element:parent(), self.labels, getLabelText )
end -- buildLabels

-- @brief  helper which extracts any usage hint text from an element
-- @param element - the element to be evaluated
-- @return usage hint text if found, empty string otherwise
local function getUsageHintTextHelper(element)
  local traits = element:traits()
  if traits and traits.hints and traits.hints.usage then
    return traits.hints.usage 
  end
  return ""
end -- getUsageHintTextHelper

-- @brief walks up the tree collecting usage hint text
-- @param element - the element from which to begin traversal
-- @return table containing unique usage hints, table containing ids of all found hints
function PresentationManager:buildUsageHints(element)
  return self:buildStringTable(element, self.usageHints, getUsageHintTextHelper)
end -- buildUsageHints

-- @brief helper which extracts any orientation text from a given element
-- @param element - the element to be evaluated
-- @return orientation text if found, empty string otherwise
function getOrientationTextHelper(element)
  local traits = element:traits()
  if traits and traits.pane and traits.pane.orientationText  then
    return traits.pane.orientationText
  end
  return ""
end -- getOrientationTextHelper

function PresentationManager:buildOrientationText(element)
  local strings = {}
  strings, self.orientationTextIds = self:buildStringTable(element, self.orientationTextIds, getOrientationTextHelper)
  local newHashCount = 0
  for index, string in pairs(strings) do
    local hash = system:hashString(string)
    if not utilities:dictionaryContains(SettingsManager.orientationText, hash)  then
      -- this is orientation text we've never seen; add its hash to the list of seen elements
      table.insert(SettingsManager.orientationText, hash)
      newHashCount = newHashCount + 1
    elseif (SettingsManager.speakScreenDescription == false) then
      -- this orientation text has been seen before and the "speak always" setting is false
      strings[index] = nil
    end
  end
  if (newHashCount > 0) then
    -- write the new hashes to storage
    settings:writeString(SettingsManager.ORIENTATION_TEXT_KEY, utilities:stringifyDictionary(SettingsManager.orientationText, ","))
  end

  return strings
end -- buildOrientationText


-- @brief speaks usage hints, orientation text for the current focus then all the visible content on the screen sequentially
-- @param cursor - the cursor object, used to determine element and window visibility
function PresentationManager:autoRead(cursor)
  -- local helper which returns the text to  speak for each item while traversing the tree
  local getText= function(element)
    local traits = element:traits()
    if traits and traits.relationships and traits.relationships.labeledBy and (0 ~= traits.relationships.labeledBy ) then
      local label = accessibility:requestElement(traits.relationships.labeledBy )
      if label and label:traits() then
        return getText(label)
      end
    end

    local output = {text = "", flags = 0}
    local props = element:props()
    if props and props.description then
      if utilities:isSSML(element) then
        output.flags = output.flags | speechManager.TYPE_SSML
      end
      output.text = props.description
    else 
      local temp = utilities:getText(element) 
      if temp ~= "" then
        output.text = temp
      end
    end
    return output
  end -- getText helper

  local isTransparent = function(element)
    local traits = element:traits()
    if not traits then
      self.log:printf(logger.DBGWARN, "autoRead.isTransparent: element  is nil or invalid")
      return false
    end
    if traits.visibility and traits.visibility.alpha and (0 == traits.visibility.alpha) then
      -- element is completely transparent
      return true
    end
    return false
  end

  -- local helper which determines if the focused element is visible on screen
  local isVisible = function(element)
    local screen = utilities:getScreenDimensions()
    local viewport = { upper = {x = 0, y = 0}, lower = {x = screen.width, y = screen.height}}
    local position = utilities:getPosition(element)
    if position and utilities:areaContainsPoint(viewport.upper, viewport.lower, position) then
      return true
    else
      return false
    end
    return false
  end -- isVisible helper

  -- local helper  which builds a table containing usage hints, orientation text and label for the  input focus element                        
  local getAutoReadContext = function()
    local list = {}
    if self.element and self.element:traits() then
      -- add the focused item
      local flags = 0
      local text, flags = self:getElementSpeechText(self.element)
      table.insert(list, {text = text, flags = flags})

      -- get usage hints
      local hints = self:buildStringTable(self.element, {}, getUsageHintTextHelper)
      for _, hint in pairs(hints) do
        table.insert(list, {text = hint, flags = 0})
      end
      -- add any orientation text
      local orientationText = self:buildStringTable(self.element, {}, getOrientationTextHelper)
      for _, text in pairs(orientationText) do
        table.insert(list, {text = text, flags = 0})
      end
    end -- if element and element:traits()
    return list
  end -- getAutoReadContext

  self.items = {}
  local window = nil
  if self.element and self.element:traits() then
    -- get the label, orientation text and usage hints for the current input focus
    for _, item in pairs(getAutoReadContext()) do
      self:addItem(item.text, speechManager.TYPE_STRING | item.flags)
    end
    window = utilities:getWindow(self.element)
    if window and (utilities:isVisibleWindow(window) == false) then
      window = nil
    end
  else
    self.log:print(logger.DBGWARN, "autoRead: self.element is nil or invalid! input focus context will not be spoken.")
  end

  if not window then
    -- if a window was not found, search for one in the map
    window = cursor:getTopmostWindowFromMap()
  end -- if not window 

  if not window then 
    self.log:print(logger.DBGWARN, "autoRead: could not find top-level window! static on-screen text will not be spoken.")
  end

  -- find the first  child of the window 
  local e = cursor:getNextElementWrapper(window, false)
  if not e then
    self.log:print(logger.DBGWARN, "autoRead: could not find first child of window element")
  end

  local liveRegions = {}
  while (e ~= nil) do
    local traits = e:traits()
    if  not traits then
      self.log:printf(logger.DBGWARN, "autoRead: Element %s is invalid. skipping", utilities:idToString(e:id()))
      e = self:getNextElementWrapper(e, false)
      goto next_iteration
    end

    local isHidden = utilities:isHidden(e)
    -- if the element itself is hidden, skip it and find the next element
    if isHidden == utilities.HIDDEN.SELF then
      self.log:printf(logger.SPAM, "autoRead: Element %s is hidden. skipping", utilities:idToString(e:id()))
      e = self:getNextElementWrapper(e, false)
      goto next_iteration
      -- if the element and its descendants are hidden, skip all of them and find the next element
    elseif isHidden == utilities.HIDDEN.SELF_AND_DESCENDANTS then
      self.log:printf(logger.SPAM, "autoRead: Element %s and its decendants are hidden. find its sibling", utilities:idToString(e:id()))
      e = cursor:getNextElementWrapper(e, true)
      goto next_iteration
    elseif (isTransparent(e) == true) then
      self.log:printf(logger.SPAM, "autoRead: Element %s is transparent. moving to next sibling", utilities:idToString(e:id()))
      -- skip to the next available sibling since we're traversing in tree-order
      e = cursor:getNextElementWrapper(e, true)
      goto next_iteration
    end

    if utilities:isActionable(e) then
      local props = e:props()
      if props and props.role and ("rootWebArea"== props.role) then
        -- allow traversal into WebView documents
      else
        -- don't speak actionable items or their descendants
        self.log:printf(logger.SPAM, "autoRead: element %s is actionable. selecting next sibling", utilities:idToString(e:id()))
        e = cursor:getNextElementWrapper(e, true)
        goto next_iteration
      end
    end

    if ((utilities:speakable(e) == true) and (utilities:isRedundantText(e) == false)) then
      if utilities:getWindow(e) ~= window then
        -- this element is part of another window. stop traversal
        self.log:printf(logger.DBGWARN, "autoRead: element %s not child of current window %s. Halting traversal", utilities:idToString(e:id()), utilities:idToString(window:id()))
        break
      end
      if not isVisible(e) then
        self.log:printf(logger.SPAM, "autoRead: element %s is not visible", utilities:idToString(e:id()))
      elseif traits.live then
        table.insert(liveRegions, e:id())
      else
        self.log:printf(logger.EXTRA, "autoRead: adding element %s to auto-read utterance queue", utilities:idToString(e:id()))
        local item = getText(e)
        self:addItem(item.text, speechManager.TYPE_STRING | item.flags)
      end
    else 
      -- current candidate is not speakable , find a child or sibling
      self.log:printf(logger.SPAM, "autoRead: element %s is not speakable, selecting next candidate", utilities:idToString(e:id()))
    end
    e = cursor:getNextElementWrapper(e, false)
    ::next_iteration::
  end
  
  -- add any live region text to the start of the list
  for index=#liveRegions, 1, -1 do
    -- reverse iterate so live text is added in correct tree order
    self:itemPushFront(liveRegions[index], speechManager.TYPE_STRING )
  end

  -- then speak all the text we found
  self:speak()
end -- autoRead 

-- @brief determines the time to delay between utterances based on the current speech rate
-- @return number of milliseconds to delay before speaking the next utterance
function PresentationManager:calculateTimerDelay()
  -- convert the current speech rate to  decimal
  local speechRate = (SettingsManager.speechRate or SettingsManager.SPEECH_RATE_DEFAULT) / 100.0
  -- then divide the max timer delay by the speech rate and clamp within acceptable range
  return  math.clamp(TIMER_DELAY_MAX / speechRate, TIMER_DELAY_MIN, TIMER_DELAY_MAX)
end

-- @brief callback invoked when TTS finishes speaking an utterance
-- @param event - data containing event name and utterance id
-- @note overrides the base class implementation
function PresentationManager:onSpeechComplete(event)
  if not event.data then
    self.log:print(logger.WARN, "onSpeechComplete: no data included with event?")
    return
  elseif  not self:isSpeaking() then
    -- this module is not currently speaking, thus we are not interested in this event.
    return
  end

  local utteranceId = event.data["id"] or 0
  self.log:printf(logger.SPAM, "onSpeechComplete: self.key = %s, utteranceId = %s", self.key, utteranceId)
  if(self.key == utteranceId) then
    -- advance the index to the next utterance in the list
    self.index = self.index + 1    
    if (self.index > #self.items) then
      -- no more utterances to speak
      self.log:printf(logger.EXTRA, "onSpeechComplete: finished speaking %d items", self.index - 1)
      self:stop()
    else
      -- schedule the next item to speak
      timer:reset(TIMER_NAME, self:calculateTimerDelay())
    end
  end -- if(self.key == utteranceId) 
end -- onSpeechComplete

-- @brief  speaks the next input focus uttarance after the delay timer expires
-- @return always returns true
local function onTimerExpired()
  if this:isSpeaking() then
    this:speakCurrentItem()
  end
  return true
end -- onTimerExpired
addEventBinding(TIMER_EXPIRED_EVENT_NAME, onTimerExpired)

-- required to export this module
return PresentationManager
