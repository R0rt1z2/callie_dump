-- Copyright (c) 2023 - 2025 Amazon.com, Inc. or its affiliates. All rights reserved.
--
-- AMAZON PROPRIETARY/CONFIDENTIAL
-- cursor module for tv devices
-- lua check warning configuration:
--     luacheck: no max line length (suppress line too long )
--     luacheck: globals accessibility cursor logger speechManager utilities (suppress 'setting nonstandard global variable' )
--     luacheck: ignore unused self (suppress warning for unused implicit self parameter in class methods)
--      luacheck: ignore 611 612 613 614 (suppress various whitespace warnings)

require('cursorAbstract')
require('PresentationManager')
require('ReviewModeManager')
speechManager = require('SpeechManager') --luacheck allow defined
utilities = utilities or require('utilities') --luacheck:allow defined

cursor = cursorAbstract:new()
-- file local reference to cursor
local this = nil
local INTEGRITY_CHECK_TIMER_NAME = "input_focus_integrity_check"
-- maximum number of times to walk the entire tree looking for input focus
local MAX_RESCAN_COUNT = 3
local ROLE_WEBVIEW_ROOT = "rootWebArea"

function cursor:init()
  ReviewModeManager:init(self)
  self.inputFocusId = 0
  self.inputFocusCandidate = 0
  self.liveRegions = {}
  self.summaryItems = {}
  self.headers ={}
  self.updatedTextIds  = {}
  self.updatedText = {}
  self.updatedWindows = {}
  self.windowMap = {}
  self.hashes = {}
  self.rescanCount = 0
  -- rescan for  header and summary text when Casper first starts
  self.rescanAutomaticText = true 
  self.presentationManager = nil 
  this = self
  timer:set(INTEGRITY_CHECK_TIMER_NAME , 500, true) -- half second expiry, repeating
  self.currentAlexaState = AlexaEventObserver.EventType.IDLE
  self.suspended = false
end -- init

function cursor:getScrollable()
  -- no-op for tv  devices
  return nil
end

-- @brief called from the default context when changeset processing occurs
-- @note just calls cursor:processChangesetListHelper
function cursor:processChangesetCreatedList(list)
  self:processChangesetListHelper(list)
  -- invoke  the base class' processChangesetCreatedList implementation 
  cursorAbstract.processChangesetCreatedList(self, list)
end

-- @brief called from the default context when changeset processing occurs
-- @note just calls cursor:processChangesetList
function cursor:processChangesetUpdatedList(list)
  self:processChangesetListHelper(list)
  -- invoke  the base class' processChangesetUpdatedList implementation 
  cursorAbstract.processChangesetUpdatedList (self, list)
end

-- @brief called from the default context when changeset processing occurs
function cursor:processChangesetDestroyedList(list)
  -- ensure the list is not empty
  if (utilities:isChangesetListEmpty(list) == false) then
    for id, _ in pairs(list) do
      if self.liveRegions[id] then
        self.liveRegions[id] = nil
      end
      if self.windowMap[id] then
        self.windowMap[id] = nil
      end
      if self.hashes[id] then
        self.hashes[id] = nil
      end
    end
    -- invoke  the base class' processChangesetDestroyedList implementation 
    cursorAbstract.processChangesetDestroyedList(self, list)
  end
end

-- @brief iterates through a changeset looking for items of interest
-- @param list - the list on which to iterate
function cursor:processChangesetListHelper(list)
  -- ensure the list is not empty
  if (utilities:isChangesetListEmpty(list) == false) then
    local foundInputFocus = false
    local isUpdatedText = false

    for id, _ in pairs(list) do
      local element = list[id]
      local traits = element.traits
      if (foundInputFocus == false) and traits and  traits.focusable and traits.focusable.focused and  (traits.focusable.focused == true) then
        self.inputFocusCandidate  = id
        foundInputFocus = true
      end

      -- look kfor live region elements
      if (nil ~= self.liveRegions[id]) or (traits and traits.live) then
        -- set the map value to false to indicate this live region has not been spoken
        self.liveRegions[id] = false
      end

      if traits and traits.window  then
        table.insert(self.updatedWindows, id)
      end

      local props = element.props
      isUpdatedText = false
      local updatedTextDiff = ""
      if props  and props.role then
        if props.text and props.old_text then
          updatedTextDiff, _  = utilities:computeTextChunksDiff(props.old_text, props.text, true)
          if (updatedTextDiff == "") then
            -- old_text and new text are identical. ignore 
            goto CONTINUE
          else
            isUpdatedText = true
          end
        end
        if props.role == "header" then
          if (true == isUpdatedText) then
            table.insert(self.updatedTextIds, id)
            self.updatedText[id] = updatedTextDiff
          else
            table.insert(self.headers, id)
          end
        elseif (props.role == "summary") then
          if (true == isUpdatedText) then
            table.insert(self.updatedTextIds, id)
            self.updatedText[id] = updatedTextDiff
          else
            table.insert(self.summaryItems, id) 
          end
        end
      end -- if props and props.role
      ::CONTINUE::
    end -- for element, id in pairs(list)
  end -- if(utilities:isChangesetListEmpty(list) == false)
end -- processChangesetList

-- @brief determines if the text for a given element should be spoken
-- @param id - element Id of the text to consider
-- @param text - the text to consider
-- @return true if the text should be spoken, false otherwise
-- @note  stores  a hash for `text` if not found in the cache
-- @note only used for header/summary elements at the moment
function cursor:shouldSpeakText(id, text)
  local hash = system:hashString(text)
  if self.hashes[id] then
    if (hash == self.hashes[id]) then
      self.log:printf(logger.EXTRA, "shouldSpeakText: text [%s...] from element %s with hash %d has been seen before. suppressing.", text:sub(1, 50), utilities:idToString(id), self.hashes[id])
      return false
    else
      self.hashes[id] = hash
      self.log:printf(logger.EXTRA, "shouldSpeakText: text [%s...] from element %s with hash %d has been updated. allowing.", text:sub(1, 50), utilities:idToString(id), self.hashes[id])
      return true
    end
  end
  self.hashes[id] = hash
  self.log:printf(logger.EXTRA, "shouldSpeakText: text [%s...] from element %s with hash %d is new. allowing.", text:sub(1, 50), utilities:idToString(id), self.hashes[id])
  return true
end

-- @brief preprocesses automatically  spoken text and removes non-visible elements
--       and elements which have already been spoken
-- @param list - list of element Ids for text to be preprocessed
-- @param updated - boolean flag indicating  whether the list contains updated text
-- @note Lua passes table objects by reference 
function cursor:preProcessAutomaticText(list, isUpdated)
  if (next(list) == nil) then
    return
  end

  for index, id in pairs(list) do
    if not isUpdated and (self.presentationManager:find(id) == true) then
      -- ignore items which have already been spoken
      list[index] = nil
      goto CONTINUE
    end
    local element = accessibility:requestElement(id)
    if not element or not element:traits() then
      list[index] = nil
      goto CONTINUE
    end
    -- get the element's parent window to determine  if it is in the foreground
    local windowInfo = utilities:getParentWindowInfo(element)
    if not windowInfo.canSpeak then
      list[index] = nil
      goto CONTINUE
    end

    -- determine if the  automatic text is visible
    if (utilities:isSelfOrAncestryHidden(element) == true) then
      list[index] = nil
      goto CONTINUE
    end

    -- determine if the text is identical to what was previously seen
    local text, _ = self.presentationManager:getElementSpeechText(element)
    if (text == "") or not self:shouldSpeakText(id, text) then
      -- remove this text if it's empty or has been spoken before
      list[index] = nil
      goto CONTINUE
    end
    ::CONTINUE::
  end 
end -- preProcessAutomaticText

-- @brief queues valid header or summary text to be spoken
-- @return true if any text was queued, false otherwise
function cursor:handleAutomaticText()
  local retVal = false
  -- remove any header items which should not be spoken
  self:preProcessAutomaticText(self.headers)
  if (next(self.headers) ~= nil) then
    -- queue any headers which remain
    self.presentationManager:addHeaders(self.headers)
    self.headers = {}
    retVal = true
  end
  -- remove any summary elements which should not be spoken
  self:preProcessAutomaticText(self.summaryItems )
  if (next(self.summaryItems) ~= nil) then
    -- queue any summaries which remain
    self.presentationManager:addSummaries(self.summaryItems )
    self.summaryItems  = {}
    retVal = true
  end
  -- determine if any previously seen headers or summaries should be spoken
  self:preProcessAutomaticText(self.updatedTextIds, true)
  if (next(self.updatedTextIds) ~= nil) then
    -- sort the remaining  headers/summaries by ElementId so they speak in  on-screen order
    table.sort(self.updatedTextIds)
    for _, id in pairs(self.updatedTextIds) do
      -- then queue the actual text item 
      self.presentationManager:addUpdatedText(self.updatedText[id])
    end
    self.updatedTextIds = {}
    self.updatedText = {}
    retVal = true
  end
  return retVal
end -- handleAutomaticText

-- @brief called from the default context when changeset processing is complete
function cursor:onChangesetProcessComplete()
  -- invoke  the base class' onChangesetProcessComplete
  cursorAbstract.onChangesetProcessComplete(self)
  local resetTimer = false

  -- handle updated windows
  if (next(self.updatedWindows) ~= nil) then
    local newWindow = false
    for _, id in pairs(self.updatedWindows) do
      local window = accessibility:requestElement(id)
      if (self:handleWindowUpdate(window, id) == true) then
        newWindow = true
      end
    end
    if (true == newWindow) and (self.inputFocusCandidate == 0) then
      -- when a new window is foregrounded and there is no pending input focus candidate,
      -- search the tree for a new input focus
      local focus  = self:rescanTree()
      if (focus ~= 0 and focus ~= self.inputFocusId) then
        -- stop speech if there's a new input focus element found after rescanning the tree
        self.presentationManager:stop()
        speechManager:stop(speechManager.STOP_WINDOW)
        self.presentationManager:clearContext()
        self.inputFocusId = 0
        self.element = nil
        self.inputFocusCandidate = focus
      end
      resetTimer = true
    end
    self.updatedWindows = {}
  end
  -- queue any valid headers or  summaries  
  resetTimer  = self:handleAutomaticText() or resetTimer 
  
  -- handle inputFocus processing 
  if (self.inputFocusCandidate == 0) and self.element and not self.element:traits() and (MAX_RESCAN_COUNT > self.rescanCount) then
    -- the previous input focus has been destroyed. scan the tree for  something to focus by default
    self.log:print(logger.DEBUG, "self.element  is invalid. rescan for input focus")
    if not self.presentationManager:isSpeaking() then
      self.presentationManager:clearFocus()
    end
    self.element = nil
    self.isWebViewRoot = nil 
    self.inputFocusCandidate = self:rescanTree()
    self.rescanCount = self.rescanCount + 1
  end
  resetTimer = self:handleInputFocus() or resetTimer

  -- prune stale elements from the cache lists
  for _, cache in ipairs({self.hashes, self.windowMap}) do
    for id, _ in pairs(cache) do
      local element = accessibility:requestElement(id)
      if not element or not element:traits() then
        cache[id] = nil
      end
    end
  end -- for _, cache in pairs({self.hashes, self.windowMap}) 

  if resetTimer then
    timer:reset(INTEGRITY_CHECK_TIMER_NAME )
  end
end-- onChangesetProcessComplete

-- @brief sets a new input focus element based on the contents of created or  updated changeset lists
-- @return true if a new input focus was set, false otherwise
function cursor:handleInputFocus()
  local retVal = false
  if (self.inputFocusCandidate  ~= 0) then
    self.log:printf(logger.SPAM, "received potential input focus candidate with id = %s", utilities:idToString(self.inputFocusCandidate))
    if (self.inputFocusId ~= self.inputFocusCandidate) then
      self.log:printf(logger.SPAM, "attempting to speak input focus candidate with id = %s", utilities:idToString(self.inputFocusCandidate))
      local candidate = accessibility:requestElement(self.inputFocusCandidate )
      if not candidate or not candidate:traits() then
        self.log:printf(logger.EXTRA, "input candidate element %s is nil or invalid", utilities:idToString(self.inputFocusCandidate))
      elseif not utilities:belongsToForegroundWindow(candidate) then
        self.log:printf(logger.EXTRA, "input candidate element %s is not foregrounded", utilities:idToString(self.inputFocusCandidate))
      else
        self.log:printf(logger.DEBUG, "new input focus = %s", utilities:idToString(self.inputFocusCandidate))
        local props = candidate:props()
        if props and props.role and (ROLE_WEBVIEW_ROOT == props.role) then
          self.isWebViewRoot = true
        else
          self.isWebViewRoot = nil
        end
        self:clearTextCursor()
        self.element = candidate
        self.inputFocusId = self.inputFocusCandidate
        self.rescanCount = 0
        -- speak the focused element
        self.presentationManager:setFocus(self.element)
        retVal = true
      end
    else
      self.log:printf(logger.EXTRA, "ignoring input focus request for element %s because it's already focused", utilities:idToString(self.inputFocusCandidate ))
    end
    self.inputFocusCandidate = 0
  end
  return retVal
end

-- @brief updates the window map for a given element
-- @param window - the window element to check
-- @param id - element  id of the window
-- @return true if thewindow is added to the map, false otherwise 
function cursor:handleWindowUpdate(window, id)
  local traits = window:traits()
  if traits and traits.window then
    local info = utilities:getWindowInfoFromTraits( traits)
    if (true == info.canSpeak) then
      if (self.windowMap[id] == nil) then
        self.windowMap[id] = info
        return  true
      end
    else
      -- remove windows which are not visible
      self.windowMap[id] = nil
    end
  else
    -- remove invalid window elements 
    self.windowMap[id] = nil
  end
  return false
end

-- @brief walks the tree from the root looking for a valid input focus
-- @return element Id of an input focus if found, 0 otherwise
-- @note also populates the window map as a side-effect
function cursor:rescanTree()
  -- helper which searches a sub-tree for a valid  input focus element
  local searchSubTreeForInputFocus = function(element)
    local current = element
    local stopAtElementId = element:id()
    while (current ~= nil) do
      local traits = current:traits()
      if traits then 
        self.log:printf(logger.SPAM, "rescanTree: considering element with id %s", utilities:idToString(current:id()))
        if (utilities:isElementFocused(current)  == true) then
          local id = current:id()
          self.log:printf(logger.EXTRA, "rescanTree: found input focus element with id %s", utilities:idToString(id))
          return id
        end -- if traits.focusable and traits.focusable.focused and  (traits.focusable.focused == true)
      end -- if traits
      current = self:getNextElementWrapper(current, false, stopAtElementId)
    end -- while (current ~= nil)
    return 0
  end -- searchSubTreeForInputFocus

  -- helper which searches a sub-tree for headers and summaries
  local searchSubTreeForAutomaticText = function(subTreeRoot)
    self.log:print(logger.EXTRA, "searchSubTreeForAutomaticText ")
    local current = subTreeRoot
    while (current ~= nil) do
      local traits = current:traits()
      if traits then 
        local id = current:id()
        local props = current:props()
        if props and props.role then
          if (props.role == "header") then
            table.insert(self.headers, id)
          elseif (props.role == "summary") then
            table.insert(self.summaryItems, id)
          end
        end -- if props and props.role
      end -- if traits
      current = self:getNextElementWrapper(current, false)
    end -- while (current ~= nil)
  end -- searchSubTreeForAutomaticText

  local populateWindowMap = function()
    local publisher = accessibility:desktop():firstChild()
    -- find top level windows
    while publisher    and publisher:traits() do
      self.log:printf(logger.SPAM, "rescanTree: checking publisher %s", utilities:idToString(publisher:id()))
      local current = publisher:firstChild()
      while current do
        if utilities:isVisibleWindow(current) then 
          self.windowMap[current:id()] = true
        end -- if utilities:isVisibleWindow(current) 
        current = self:getNextElementWrapper(current, false)
      end -- while current
      publisher = publisher:nextSibling()
    end -- while publisher
  end

  -- prune stale elements from the map
  for id, _ in pairs(self.windowMap) do
    local window = accessibility:requestElement(id)
    local traits = window:traits()
    if not traits  then
      -- window is invalid. remove it from the map
      self.windowMap[id] = nil
    elseif not utilities:isVisibleWindow(window) then
      -- window is no longer in the foreground. remove it from the map
      self.windowMap[id] = nil
    end
  end

  local window = self:getTopmostWindowFromMap()
  if (not window) or (next(self.windowMap) == nil) then
    -- window map is empty
    populateWindowMap()
    window = self:getTopmostWindowFromMap()
  end
  
  if window then
    if (true == self.rescanAutomaticText) then
      searchSubTreeForAutomaticText(window)
      self.rescanAutomaticText = false
    end
    return searchSubTreeForInputFocus(window)
  end
  return 0
end -- rescanTree

-- @brief helper which finds the next on-screen element in the tree
-- @param element - tree node from which to begin searching
-- @param skipChildren - flag indicating whether to skip searching children of hidden elements
-- @param stopAtElementId An element ID to stop search at.
-- @return next element if found, nil otherwise
function cursor:getNextElementWrapper(element, skipChildren, stopAtElementId)
  -- this is a wrapper for self:getNextElement
  element = self:getNextElement(element, skipChildren, stopAtElementId)
  if element and (element:id() == self.DESKTOP_ID) then
    return nil
  end
  return element
end -- getNextElementWrapper

function cursor:getTopmostWindowFromMap()
  if (next(self.windowMap) == nil) then
    return nil
  end

  local tuples = {}
  for id, _ in pairs(self.windowMap) do
    local window = accessibility:requestElement(id)
    local traits = window:traits()
    if traits then
      local tuple = {
        window = window,
        index = utilities:getWindowInfoFromTraits(traits).index
      }
      table.insert(tuples, tuple)
    end
  end

  table.sort(tuples, function (t1, t2) return t1.index < t2.index end)
  return tuples[1].window
end -- getTopmostWindowFromMap

--[[
 * @brief callback method invoked when an AlexaEventObserver event is received
 * @param eventType - the type of Alexa event received
 --]]
function cursor:onAlexaEvent(eventType)
  if (AlexaEventObserver.EventType.IDLE== eventType) and
  ((AlexaEventObserver.EventType.THINKING == self.currentAlexaState) or 
  (AlexaEventObserver.EventType.SPEAKING == self.currentAlexaState)) then 
    -- if Alexa changes from thinking or speaking to idle,
    -- reset the current input focus so it is spoken again
    self.element = nil
    -- also clear  PresentationManager context so usage hints , etc. will be spoken again
    self.presentationManager:clearContext()
    self.log:print(logger.DEBUG, "onAlexaEvent: resetting input focus")
  end
  self.currentAlexaState = eventType
end -- onAlexaEvent

--[[
 * @brief callback method invoked when a StateChangeEventObserver event is received
 * @param eventType - the type of state change event received
 --]]
 function cursor:onStateChangeEvent(eventType)
  if (StateChangeEventObserver.EventType.ACTIVATE == eventType) then
    self.suspended  = false
    -- reset the current input focus so it is spoken again
    self.element = nil
    -- also clear  PresentationManager context so usage hints , etc. will be spoken again
    self.presentationManager:clearContext()
    -- clear the string hash cache so known headers and summaries can be spoken again if necessary
    self.hashes = {}
    -- resume tree rescanning
    timer:reset(INTEGRITY_CHECK_TIMER_NAME)
  else
    self.suspended  = true
    -- stop the timer from constantly rescanning the tree for input focus while suspended
    timer:stop(INTEGRITY_CHECK_TIMER_NAME)
  end
end -- onStateChangeEvent

-- @brief called  when the input focus integrity timer expires, used to check for new input focus  elements
-- @param event - object containing timer event data
-- @return always returns true
-- @note this is a file local function and cannot access implicit self references like other methods
local function onIntegrityCheckTimerExpired(event)
  local rescan = false
  if not this.element then
    -- no input focus set
    rescan = true
  elseif not this.element:traits() then
    -- input focus element is invalid
    rescan = true
  else
    local windowInfo = utilities:getParentWindowInfo(this.element)
    if not windowInfo then
      -- parent window of input focus is invalid for some reason?
      rescan = true
    elseif not windowInfo.canSpeak then
      -- parent window of current input focus is backgrounded
      rescan = true
    end
  end
  if (rescan == true) then
    -- current input focus is backgrounded or otherwise invalid, find a new focus element
    this.element = nil
    this.isWebViewRoot = nil
    this.inputFocusId = 0
    this.inputFocusCandidate = this:rescanTree()
    if (this.inputFocusCandidate ~= 0) then
      if not this.presentationManager:isSpeaking() then
        this.presentationManager:clearFocus()
      end
      this:handleAutomaticText()
      this:handleInputFocus()
    end
  end
  return true
end
addEventBinding(string.format("timer:expired:%s", INTEGRITY_CHECK_TIMER_NAME ), onIntegrityCheckTimerExpired)

-- required to export this module
return cursor
