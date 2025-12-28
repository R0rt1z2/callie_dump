-- Copyright (c) 2024 - 2025 Amazon.com, Inc. or its affiliates. ALL RIGHTS RESERVED.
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

require ('logger')
settingsManager = require ('SettingsManager') -- luacheck allow defined
speechManager = require('SpeechManager') --luacheck allow defined
utilities = utilities or require('utilities') --luacheck:allow defined

-- forward declare 
labelGenerator = { name = "label" }
roleGenerator = { name = "role" }
stateGenerator = { name = "state "}
valueGenerator = { name = "value"}
local generateTextHelper = nil
local this = nil

PresentationManagerAbstract = {
  element = nil,
  items = {},
  index = 0,
  timestamp = 0,
  key = 0,
  log = nil,
  labelDirty = false,
  updatedLabels = {},
  roleDirty = false,
  stateDirty = false,
  valueDirty = false,
  DIRTY = {LABEL = 1, ROLE = 2, STATE = 3, VALUE = 4}
}

__presentation_manager_id__ = 0 --luacheck: allow defined
local TAG = "PresentationManager"
function PresentationManagerAbstract:new() 
  __presentation_manager_id__ = __presentation_manager_id__ + 1
  local _this = {}
  setmetatable(_this, self)
  self.__index = self
  _this['id'] = __presentation_manager_id__ 

  _this.element = nil
  _this.items = {}
  _this.index = 0
  _this.timestamp = 0
  _this.key = 0
  _this.cache = {}
  _this.cache[labelGenerator.name] = ""
  _this.cache[roleGenerator.name] = ""
  _this.cache[stateGenerator.name] = ""
  _this.cache[valueGenerator.name] = ""
  this = _this
  _this.log = logger:new(TAG)

  -- register for speech event callbacks
  speechManager:addEventCallback(_this)

return _this
end -- constructor

function PresentationManagerAbstract:init()
  self.log:print(logger.DBGWARN, "init method is abstract! Did you forget to add a definition in your concrete implementation?")
end

-- @brief reset the utterance list
function PresentationManagerAbstract:clearFocus()
  self.log:print(logger.SPAM, "clearFocus")
  self:stop()
  self.element = nil
  -- clear the focus cache
  for _, generator in ipairs({labelGenerator, roleGenerator, stateGenerator, valueGenerator}) do
    self.cache[generator.name] = ""
  end
end -- clear

-- @brief speaks the provided element after caching its label, role, state and value prop/trait values
-- @param element - the  element to speak
function PresentationManagerAbstract:setFocus(element, shouldSpeak)
  if (shouldSpeak == nil) then
    shouldSpeak = true
  end
  if element:traits() then 
    local item = self.items[self.index]
    if (self:isSpeaking() ~= true) or (item and item.type ~= speechManager.TYPE_AUTOMATIC)then
      self:clearFocus()
    end

    self.element = element
    local id = element:id()
    self:buildUtteranceList()

    if shouldSpeak and self:shouldSpeakQueue() then
      self:speak()
      return true
    else
      return false
    end
  end
  -- element   is invalid
  return false
end -- setFocus

function PresentationManagerAbstract:buildUtteranceList()
-- this method should be overriden for more customized speech behavior
  self:addFocusLabel()
end

-- @brief method which determines  if the utterance list should be spoken when setFocus is called
-- @return true if the utterance list should be spoken, false otherwise
-- @note this method is meant to be overriden by the concrete implementation
function PresentationManagerAbstract:shouldSpeakQueue()
  return true
end

-- @brief speaks all items in the utterance list
function PresentationManagerAbstract:speak()
  if self:isSpeaking() then
    -- already speaking. do nothing
    return
  elseif (next(self.items) ~= nil) then
    self.index = 1
    -- speak the first item, then  let the speech event callbacks handle any pauses
    self:speakCurrentItem()
  else
    self.log:print(logger.DBGWARN, "speak: no items to speak.")
  end
end --  speak

-- @brief adds a single item to the list of utterances
-- @param item - the item to add
-- @param type - type of SpeechManager utterance
function PresentationManagerAbstract:addItem(item, flags)
  flags = flags or speechManager.TYPE_NONE
  table.insert(self.items, {data = item, type = flags}) 
end -- addItem
-- @brief adds an item to the front of the item list
-- @param item - the item to add
-- @param flags - type of SpeechManager utterance
function PresentationManagerAbstract:itemPushFront(item, flags)
  flags = flags or speechManager.TYPE_NONE
  table.insert(self.items, 1, {data = item, type = flags}) 
end -- itemPushFront

-- @brief adds a list of elements to speak
-- @param  a list of element ids to speak
-- @param type - type of SpeechManager utterance
function PresentationManagerAbstract:addList(list, type)
  type = type or speechManager.TYPE_NONE
  for _, item in pairs(list) do
    table.insert(self.items, {data = item, type = type}) 
  end
end -- addList

function PresentationManagerAbstract:addFocusLabel()
  local flags  = 0
  local label, flags  = self:getElementSpeechText(self.element, true)

  if (type(label) == "string") and (label ~= "")then
    self:addItem(label, speechManager.TYPE_FOCUS | flags)
  elseif(type(label) == "table") and (next(label) ~= nil) then
    self:addItem(label, speechManager.TYPE_FOCUS | flags)
  end
end

-- @brief get  a reference to the currently focused element
--
-- @return a reference to the focused element if it exists
function PresentationManagerAbstract:getElement()
  return self.element
end -- getElement

-- @brief get the item  in the utterance list referenced by self.index
-- @return an item from the utterance list
function PresentationManagerAbstract:getCurrentItem()
  local item = self.items[self.index]
  if item and (type(item.data) == "number") then
    local  id = tonumber(item.data)
    local element = accessibility:requestElement(id)
    local flags = 0
    local text, flags  = self:getElementSpeechText(element)
    if (text ~= "") then 
      return {data = text, type = item.type | flags}
    end
    return nil
  end
  return item
end

-- @brief speaks  an item from the utterance list
function PresentationManagerAbstract:speakCurrentItem()
  local key = speechManager.INVALID_ID
  local item = nil
  while (key == speechManager.INVALID_ID) and (self.index <= #self.items)do
    item = self:getCurrentItem()
    if item then
      key = speechManager:speak(item.data, item.type)
    end
    if (key == speechManager.INVALID_ID) then
      self.log:printf(logger.DBGWARN, "speakCurrentItem: failed to speak item %d, speechManager returned  invalid utterance ID", self.index)
      self.index = self.index + 1
    else
      break
    end
  end
  if (key ~= speechManager.INVALID_ID) then
    self.key = key
    local text =item.data
    if (type(text) == "table") then
      text = table.concat(text, ", ")
    end
    -- use gsub to remove newline and line feed characters from the log message
    self.log:printf(logger.EXTRA, "speakCurrentItem: scheduling item %d with utterance [%d] = [%s] ", self.index, self.key, string.gsub(text, "[\n\r]", ", "))
  else
    self.log:print(logger.ERROR, "speakCurrentItem: no speakable text items in queue")
    self:stop()
  end
end -- speakCurrentItem

-- @brief determines whether this module is currently speaking
-- @return true if  speech is in progress, false otherwise
function PresentationManagerAbstract:isSpeaking()
  return   (0 < self.index) 
end

-- @brief speaks the previous utterance in the list if one exists
function PresentationManagerAbstract:previous()
if  not self:isSpeaking() then 
    -- index is out of range
    speechManager:stop(speechManager.STOP_USER_ACTION)
    return false
  end
  -- get the current time so we can determine how much to rewind
  local currentTime = system:getMillisecondsSinceEpoch()
  -- eventually make the threshold configurable somehow?
  local  threshold = 500
  -- if the utterance has recently started,  skip to the previous one if possible
  -- otherwise, just restart  the current utterance 
  if ((currentTime - self.timestamp) < threshold) then
    self.index = self.index - 1
  end
  -- keep the index within a valid range
  self.index = math.clamp(self.index, 1, #self.items) 
  speechManager:stop(speechManager.STOP_USER_ACTION)
  self:speakCurrentItem()
end -- previous

-- @brief speak the next utterance in the list if one exists
function PresentationManagerAbstract:next()
  if not self:isSpeaking() then
    -- index is out of range
    speechManager:stop(speechManager.STOP_USER_ACTION)
    return false
  end

  self.index = self.index + 1
  -- if the customer  moves to the next utterance when the last one is speaking, stop speaking the list
  if (self.index > #self.items) then
    self:stop()
  else
    speechManager:stop(speechManager.STOP_USER_ACTION)
    self:speakCurrentItem()
  end
  return true
end -- next

-- @brief stops speaking and clears the queue
function PresentationManagerAbstract:stop()
  self.timestamp = 0
  self.index = 0
  self.key = 0
  self.items = {}
  self.updatedLabels = {}
  self.labelDirty = false
  self.roleDirty = false
  self.stateDirty = false
  self.valueDirty = false
end -- stop

-- @brief gets the number of items in the  utterance list
-- @return the number of items in the list
function PresentationManagerAbstract:getCount()
  return #self.items
end -- getCount

-- @brief searches the item  queue for the given data
-- @param data - data payload for which to search
-- @return true if any payload in the queue matches, false otherwise
function PresentationManagerAbstract:find(data)
  for _, item in pairs(self.items) do
    if item and item.data and (item.data == data) then
      return true
    end
  end
  return false
end

-- @brief walks up the tree  collecting text strings,
--        removing previously seen strings from the output
-- @param element - the element from which to begin traversal
-- @param omitIds - table containing  IDs of  strings to omit from the  output
-- @param stringFunc - arbitrary function which is applied to each element traversed
-- @return - table containing unique strings, table containing ids of all found strings
function PresentationManagerAbstract:buildStringTable(element,  omitIds, getStringFunc)
  -- helper which returns the difference between two tables
  -- note: inputs are NOT communatative and thus non-interchangable  
  local tableSubtract = function(t1, t2)
    local difference = {}
    local found =  false
    for index =1, #t1 do
      local value1 = t1[index]
      for index = 1, #t2 do
        local value2 = t2[index]
        if (value1 ==value2) then
          found = true
          break
        end
      end -- for index =1, #t2 
      if not found then
        -- if  the value from t1 was not found in t2, add it to  the difference table
        table.insert(difference, value1)
      end
      found = false
    end
    return difference
  end -- tableSubtract

  local strings= {}
  local newStringIds= {}
  local candidate = element
  while candidate do
    local string = getStringFunc(candidate)
    if (string ~= "") then
      local id = candidate:id()
      strings[id] = string
      table.insert(newStringIds, 1, id) -- equivalent to push_front, needed to preserve ordering
    end
    candidate = candidate:parent()
  end

  local difference = tableSubtract(newStringIds, omitIds)

  local output = {}
  for _, key in pairs(difference) do
    table.insert(output, strings[key])
  end
  
  -- return both the different strings and the Ids of ALL the new strings
  return output, newStringIds
end -- buildStringTable 

-- @brief generates the utterance text  for an  arbitrary element
-- @param element - element for which to generate text
-- @param updateCache - boolean indicating whether to update the internal focus cache
-- @return string containing element's label, role, state and  value if  found, empty string otherwise
function PresentationManagerAbstract:getElementSpeechText(element, updateCache)
  local flags = 0
  if element and (type(element) == "number") then
    element = accessibility:requestElement(element)
  end
  if not element or not element:traits() then
    -- element is nil or invalid
    return "", flags
  end
  local output = {}
  updateCache = updateCache or false
  -- only allow  cache updates  for the focused element
  updateCache = updateCache and (self.element == element)
  for _, generator in ipairs({labelGenerator, valueGenerator, roleGenerator, stateGenerator}) do
    local text = generateTextHelper (element, generator)
    if (text ~= "") then
      table.insert(output, text)

      if updateCache then
        self.cache[generator.name] = text
      end
    end
  end
  if (utilities:isSSML(element) == true) then
    flags = flags | speechManager.TYPE_SSML
  end
  if TV_SUPPORT_ENABLED then 
    -- concatenate all the output into a single string
    -- TO-DO: replace  the comma delimiter with ssml pause tag
    return table.concat(output, ", "), flags
  else
    -- TO-DO: remove this block when multimodal integrates minimal TTS support
    return output, flags
  end
end

-- @brief invoked when the main changeset processing loop is complete
function PresentationManagerAbstract:processComplete()
  if not self.element then
    return
  end

  if (self.labelDirty == true) then
    self.labelDirty = false
    local updated = self:updateLabel()
    if updated  then
      local count = 0
      for id, _ in pairs(self.updatedLabels) do
        local element =  accessibility:requestElement(id)
        if element and element:traits() then
          local flags = 0
          if utilities:isSSML(element) then
            flags = speechManager.TYPE_SSML
          end
          local label = generateTextHelper (element, labelGenerator)
          if ("" ~= label) then
            speechManager:speak(label, speechManager.TYPE_UPDATE | flags)
            count = count + 1
          end
        end
      end
      self.updatedLabels = {}
      self.log:printf(logger.EXTRA, "processComplete: speaking %d updated label elements ", count)

    end
  end
  
  if (self.roleDirty == true) then
    self.roleDirty = false
    local newRole = self:updateRole()
    if (newRole ~= "") then
      self.log:printf(logger.EXTRA, "processComplete: updated role = [%s]", newRole)
      speechManager:speak(newRole, speechManager.TYPE_UPDATE)
    end
  end
  
  if (self.stateDirty == true) then
    self.stateDirty = false
    local newState = self:updateState(false)
    if (newState ~= "") then
      self.log:printf(logger.EXTRA, "processComplete: updated state = [%s]", newState)
      speechManager:speak(newState, speechManager.TYPE_UPDATE)
    end
  end

  if (self.valueDirty == true) then
    self.valueDirty = false
    local newValue = self:updateValue(false)
    if (newValue ~= "") then
      self.log:printf(logger.EXTRA, "processComplete: updated value = [%s]", newValue)
      speechManager:speak(newValue, speechManager.TYPE_UPDATE)
    end
  end
end

-- @brief marks the focused element's label, role, state or value data as dirty
-- @param type - enum indicating which element component is dirty. One of DIRTY.LABEL, DIRTY.ROLE, DIRTY.STATE or DIRTY.VALUE
-- @param id - [OPTIONAL] element id of the dirty label element
function PresentationManagerAbstract:setDirty(type, id)
  if (type == self.DIRTY.LABEL) and id then
    self.labelDirty = true
    self.updatedLabels[id] = true
    self.log:printf(logger.SPAM, "setDirty: label for element %s marked dirty", utilities:idToString(id))
  elseif (type == self.DIRTY.ROLE) then
    self.roleDirty = true
  elseif (type == self.DIRTY.STATE) then
    self.stateDirty = true
  elseif (type == self.DIRTY.VALUE) then
    self.valueDirty = true
  else
    self.log:printf(logger.DBGWARN, "setDirty: unhandled type %s", tonumber(type))
  end
end

-- @brief local helper which maps a text generator function  to the sub-tree of a given element
-- @param element - element to whose sub-tree the generator will be mapped
-- @param generator - the text generator to apply to the given sub-tree
-- @return concatenated list of output from the map function. may be empty
generateTextHelper = function(element, generator)  
  -- gather speakable data from element (and its subtree, as needed)
  local actionable = utilities:isActionable(element)
  local speakAllDescendants = TV_SUPPORT_ENABLED or (actionable and utilities:isAnyChildActionable(element) ~= utilities.ACTIONABLE_CHILDREN.YES)
  local speakOnlyStaticDescendants = not speakAllDescendants and actionable and not utilities:speakable(element)
  local results = {}
  if not generator:preProcess(element, results) then
    local e = element
    repeat
      if not utilities:isSelfOrAncestryHidden(e, element) then
        local tmpList = generator:generate(e)
        for _, u in pairs(tmpList) do
          if u.s ~= "" then
            table.insert(results, u)
          end
        end
      end

      if not (speakAllDescendants or speakOnlyStaticDescendants) then
        break
      end
      actionable = false
      repeat
        e = utilities:getNextElement(e, element, actionable and speakOnlyStaticDescendants)
        actionable = utilities:isActionable(e)
      until not (e and (utilities:isRedundantText(e) or (actionable and speakOnlyStaticDescendants)))
    until not e

    -- resolve any conflicts, such as a checkbox claiming to also be a slider
    results  = generator:resolveConflicts(results)
  end

  local output = {}
  for _, u in pairs(results) do
    if u.isRes and ("" ~= u.s) then
      table.insert(output, speech:localize(u.s))
    else
      table.insert(output, u.s)
    end
  end
  return table.concat(output, ", ")
end

-- @brief updates the cached label data for the focused element
-- @return true if the cache was updated, false otherwise
function PresentationManagerAbstract:updateLabel()
  if not self.element then
    return false
  end
  
  local newLabel = generateTextHelper (self.element, labelGenerator)
  local cached = self.cache[labelGenerator.name]
  if (cached ~= newLabel) then
    self.cache[labelGenerator.name] = newLabel
    return true
  end
  return false
end

-- @brief updates the cached role data for the focused element
-- @return true if the cache was updated, false otherwise
function PresentationManagerAbstract:updateRole()
  if not self.element then
    return ""
  end
  if (SettingsManager.speakRole  == false) then
    -- this block will not execute for  profiles where SettingsManager.speakRole   is undefined/nil
    return ""
  end
  local newRole = generateTextHelper (self.element, roleGenerator)
  if (self.cache[roleGenerator.name] ~=  newRole) then
    self.cache[roleGenerator.name] = newRole
    return newRole
  end
  return ""
end

-- @brief updates the cached state data for the focused element
-- @return the new state if the cache was updated, empty string otherwise
function PresentationManagerAbstract:updateState()
  if not self.element then
    return ""
  end
  local newState = generateTextHelper (self.element, stateGenerator)
  if (self.cache[stateGenerator.name] ~= newState) then
    self.cache[stateGenerator.name] = newState
    return newState
  end
  return ""
end

-- @brief updates the cached value data for the focused element
-- @return the new value if the cache was updated, empty string otherwise
function PresentationManagerAbstract:updateValue()
  if not self.element then
    return ""
  end
  local newValue = generateTextHelper (self.element, valueGenerator)
  if (self.cache[valueGenerator.name] ~= newValue) then
    self.cache[valueGenerator.name] = newValue
    return newValue
  end
  return ""
end

--@brief callback invoked when TTS begins speaking an utterance 
-- @param data containing event name and utterance id
function PresentationManagerAbstract:onSpeechStarted(event)
  if not event.data then
    self.log:print(logger.WARN, "onSpeechStarted: no data included with event")
    return
  elseif(self.index < 1) then
    -- this module is not currently speaking
    return
  end

  local utteranceId = event.data["id"] or 0
  self.log:printf(logger.SPAM, "onSpeechStarted: self.key = %s, utteranceId = %s", self.key, utteranceId)
  -- make sure this callback was invoked for the current utterance in the list
  if (utteranceId == self.key) then
    self.timestamp = system:getMillisecondsSinceEpoch()
  end -- if (utteranceId == self.key) then
end -- onSpeechStarted

-- @brief callback invoked when TTS finishes speaking an utterance
-- @param event - data containing event name and utterance id
function PresentationManagerAbstract:onSpeechComplete(event)
  if not event.data then
    self.log:print(logger.WARN, "onSpeechComplete: no data included with event")
    return
  elseif (self.index < 1) then
    -- this module is not currently speaking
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
      self:speakCurrentItem()
    end
  end -- if(self.key == utteranceId) 
end -- onSpeechComplete

-- @brief callback invoked when an utterance is canceled 
-- @param event - data containing event name and utterance id
function PresentationManagerAbstract:onSpeechCanceled(event)
  if not event.data then
    self.log:print(logger.WARN, "onSpeechCanceled: no data included with event")
    return
  elseif(self.index < 1) then
    -- this module is not currently speaking
    return
  end

  local utteranceId = event.data["id"] or 0
  self.log:printf(logger.SPAM, "onSpeechCanceled: self.key = %s, utteranceId = %s", self.key, utteranceId)

  -- make sure this  callback was invoked for the  current utterance
  if (utteranceId == self.key) then
    self:stop()
  end 
end -- onSpeechCanceled

-- @brief callback method  invoked from speechManager  when a speech event occurs
-- @param event - data containing  event name and utterance id
-- @param type - the type of callback, one of STARTED, COMPLETED or CANCELED 
function PresentationManagerAbstract:onSpeechEvent(event, type)
  if (type == speechManager.CallbackType.STARTED) then
    self:onSpeechStarted(event)
  elseif (type == speechManager.CallbackType.COMPLETED) then
    self:onSpeechComplete(event)
  elseif (type == speechManager.CallbackType.CANCELED) then
    self:onSpeechCanceled(event)
  end
end -- onSpeechEvent

-- local helper functions used with the various generator methods below
function isTappableRole(role)
  if role and (role == "button" or role == "imagebutton" or role == "link") then
    return true
  end
  return false
end

function isCheckableRole(role)
  if role and (role == "checkbox" or role == "radiobutton") then
    return true
  end
  return false
end

-- determines if an element is   switchable 
-- @param role - the role of the element to check
--@return true if the element can be toggled, false otherwise
function isSwitchableRole(role)
  if role and role == "switch" then
    return true
  end
  return false
end

-- determines if a speakable element is disabled
--
-- @param the element being spoken
-- @return true if it or one of its children (likely a text label) is disabled, false otherwise
function isDisabled(element)
  -- first consider the element itself
  while element do
    local traits = element:traits()
    if traits and traits.enableable and traits.enableable.enabled == false then
      return true
    end
    -- next, check its child to see if it is disabled. button labels are typically children of the button element and have no siblings
    element = element:firstChild()
  end
  return false
end -- isDisabledRole

-- @brief removes duplicate  items from an utterance list
-- @param list - utterance list to de-duplicate
-- @return  utterance list with duplicates removed
-- @note this is not a general purpose function and only works with output from  speech generators, thus it is file-local scope only
local function removeDuplicates(list)
  local map = {}
  local output = {}
  for _, u in ipairs(list) do
    if not map[u.s] then
      map[u.s] = true
      table.insert(output, u)
    end
  end
  return output
end

--@brief short circuits label generator processing if the top level element has a non-empty description prop
-- @param element - the element to pre-process
--@param output - table to populate with preprocessing results, may be empty
--@return true if processing should be short-circuited, false otherwise
function labelGenerator:preProcess(element, output)
  if not element then
    return false
  end
  output = output or {}
  local props = element:props() 
  if props and props.description and (props.description ~= "") then
    table.insert(output, {s = props.description , isRes = false})
    return true
  end
  return false
end

-- @brief generates label data for the given element
-- @param element - element for which to generate label data
-- @return table containing individual labels
function labelGenerator:generate(element)
  local result = ""
  local isDescription = false
  local props = element:props() 
  local traits = element:traits()
  if traits and traits.relationships and traits.relationships.labeledBy and (0 ~= traits.relationships.labeledBy ) then
    local label = accessibility:requestElement(traits.relationships.labeledBy )
    if label and label:traits() then
      return self:generate(label)
    end
  end

  if props then
    if props.description and (props.description ~= "") then
      result = props.description
      isDescription = true
    else
      if props.text then
        for _, v in pairs(props.text) do
          local t = v["text"]
          if t and t ~= "" then
            result = (result == "") and t or (result .. " " .. t)
          end
        end
      end
    end
  end
  this.log:printf(logger.SPAM, "labelGenerator - id : %s label: |%s|", utilities:idToString(element:id()), result)
  local u = {}
  u.s = result
  u.isRes = false
  u.isDescription = isDescription
  return {u}
end

-- @brief sanitizes the label output for the given  utterance list, removing redundant or conflicting utterances
-- @param utteranceList - list of labels to be sanitized
--@return the sanitized utterance list
function labelGenerator:resolveConflicts(utteranceList)
  -- if the text and description are effectively equivalent, opt for the description
  local description = {}
  local text = {}
  for _, u in pairs(utteranceList) do
    if u.isDescription then
      table.insert(description, u)
    else
      table.insert(text, u)
    end
  end
  if #description == #text then
    for i=1,#text do
      if string.gsub(string.lower(description[i].s), "%s+", "") ~= string.gsub(string.lower(text[i].s), "%s+", "") then
        break
      end
      if i == #text then
        utteranceList = description
      end
    end
  end
  -- multiple labels do not generally conflict, just concatenate them
  local tmp = {}
  tmp.s = ""
  tmp.isRes = false
  for _, u in pairs(utteranceList) do
    tmp.s = (tmp.s == "") and u.s or (tmp.s .. " " .. u.s)
  end
  return {tmp}
end

-- @brief no-op function
-- @return always returns false
function roleGenerator:preProcess()
  return false
end

-- @brief generates  a role utterance for the given element
-- @param element - element for which to generate role data
-- @return a list containing the role text, may be an empty string
function roleGenerator:generate(element)
  local result = ""
  local role = ""
  local props = element:props()
  if props and props.role then
    role = props.role:lower()
  end
  local traits = element:traits()
  if traits then
    if traits.editable then
      result = "edit"
    elseif (traits.tappable and traits.checkable) then 
      if isSwitchableRole(role) or isCheckableRole(role) then
        result = role
      end
    elseif traits.tappable then
      if isTappableRole(role) then
        result = role
      end
    elseif traits.checkable then
      if isCheckableRole(role) then
        result = role
      end
    elseif traits.switchable then
      if props and isSwitchableRole(role) then
        result = role
      end
    elseif traits.adjustable then
      result = role
    end
  end
  
  this.log:printf(logger.SPAM, "roleGenerator - id: %s role: |%s|", utilities:idToString(element:id()), result)
  local u = {s = result, isRes = true}
  return {u}
end

-- @brief sanitizes the role output for the given  utterance list, removing redundant or conflicting utterances
-- @param utteranceList - list of roles to be sanitized
--@return the sanitized utterance list
function roleGenerator:resolveConflicts(utteranceList)
  -- multiple roles tend to be redundant or conflicting
  -- examples: a checkbox claiming to also be a button is redundant
  --           a checkbox claiming to also be a slider is nonsense
  -- for now, do not hide most of these inconsistencies such that app/toolkit teams can fix them,
  -- with the exception of "button" which is reasonably usurped by most other roles
  local tmp = {}
  tmp.s = ""
  tmp.isRes = true
  for _, u in pairs(utteranceList) do
    if tmp.s == "" or tmp.s == "button" then
      tmp = u
    end
  end
  return {tmp}
end

-- @brief no-op function
-- @return always returns false
function stateGenerator:preProcess()
  return false
end

-- @brief generates a state utterance for the given element, i.e. 'checked,' 'selected,' etc.
-- @param element - element for which to generate state data
-- @return table containing the state utterance for this element, may be an empty string
function stateGenerator:generate(element)
  local result = ""
  local traits = element:traits()
  local props = element:props()
  local role = ""
  if props and props.role then
    role = props.role:lower()
  end
  if traits and props then
    if traits.checkable and isCheckableRole(role) then
      if traits.checkable.checked == false then
        result = "not_checked"
      elseif traits.checkable.checked == true then
        result = "checked"
      elseif traits.checkable.mixed == true then
        result = "mixed"
      end
    elseif (traits.checkable or traits.switchable)and isSwitchableRole(role) then
      -- APL currently does not support switches correctly, so they have a checkable trait instead of switchable 
      local checked = traits.checkable and traits.checkable.checked
      local switched = traits.switchable and traits.switchable.on

      if checked ~= nil then
        result = checked and "selected" or "not_selected"
      -- even though switches are supposed to have on/off states, Josh Miele wants them to speak selected/not-selected instead
      elseif switched ~= nil then
        result = switched and "selected" or "not_selected"
      end
    elseif traits.selectable then
      if traits.selectable.selected == false then
        result = "not_selected"
      elseif traits.selectable.selected == true then
        result = "selected"
      end
    end
  end
  this.log:printf(logger.SPAM, "stateGenerator - id: %s state: |%s|", utilities:idToString(element:id()), result)
  local u = {}
  u.s = result
  u.isRes = true
  local retVal = { u }
  if isDisabled(element) then
    table.insert(retVal, {s = "disabled", isRes = true})
  end

  return retVal
end

-- @brief sanitizes the state output for the given  utterance list, removing redundant or conflicting utterances
-- @param utteranceList - list of states to be sanitized
--@return the sanitized utterance list
-- @note this method removes redundant items, preventing things like "not selected" from speaking twice 
function stateGenerator:resolveConflicts(utteranceList)
  -- multiple states are likely to conflict
  -- example: a single item claiming to be 'not_selected' and 'checked' is likely nonsense
  -- for now, do not hide most of these inconsistencies such that app/toolkit teams can fix them,
  -- with the exception of consolidating redundant 'disabled' states
  local addedDisabled = false
  local tmpList = {}
  for _, u in pairs(utteranceList) do
    local shouldAdd = true
    if u.s == "disabled" then
      if addedDisabled then
        shouldAdd = false
      else
        addedDisabled = true
      end
    end
    if shouldAdd then
      table.insert(tmpList, u)
    end
  end
  -- remove duplicated states from the list, which causes things like
  -- "Screen Magnifier, switch, NOT SELECTED, NOT SELECTED"
  -- to speak as "Screen Magnifier, switch, NOT SELECTED"
  return removeDuplicates(tmpList)
end

-- @brief no-op function
-- @return always returns false
function valueGenerator:preProcess()
  return false
end

-- @brief generates a value utterance for the given element, i.e. 'volume 50' for a volume slider, etc.
-- @param element - element for which to generate value data
-- @return table containing the value utterance, may be an empty string
function valueGenerator:generate(element)
  local result = ""
  local u = {}
  local traits = element:traits()
  if traits and traits.value then
    if traits.value.text then
      result = traits.value.text
    elseif traits.value.current then
      result = tostring(traits.value.current)
    end
  end
  this.log:printf(logger.SPAM, "valueGenerator - id: %s value: |%s|", utilities:idToString(element:id()), result)
  u.s = result
  u.isRes = false
  return {u}
end
-- @brief sanitizes the value output for the given  utterance list, removing redundant or conflicting utterances
-- @param utteranceList - list of values to be sanitized
--@return the utterance list parameter as-is
-- @note for now, this is functionally a no-op 
function valueGenerator:resolveConflicts(utteranceList)
  -- multiple values do not necessarily conflict
  return utteranceList
end

-- required to export this module
return PresentationManagerAbstract
