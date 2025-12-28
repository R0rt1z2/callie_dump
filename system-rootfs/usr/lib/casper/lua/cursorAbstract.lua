-- Copyright 2021 - 2025 Amazon.com, Inc. or its affiliates. All rights reserved.
--
-- AMAZON PROPRIETARY/CONFIDENTIAL
-- abstract/base definition for device-specific cursor modules
--
-- lua check warning configuration:
--     luacheck: no max line length (suppress line too long warnings)
--     luacheck: globals utf8Iterator cursor utf8Iterator speechManager utilities accessibility sound speech logger (suppress 'setting nonstandard global variable' warnings)
--luacheck: globals log_debug (suppress warnings for methods defined in C++)
--     luacheck: ignore unused self (suppress warning for unused implicit self parameter in class methods)
--      luacheck: ignore 611 612 613 614 (suppress various whitespace warnings)

require ('logger')
require('PresentationManager')
speechManager = require('SpeechManager') --luacheck allow defined
utilities = utilities or require('utilities') --luacheck:allow defined

cursorAbstract  = { 
  granularity = 1,
  presentationManager = nil,
  liveRegions = {},
  -- constants
  DESKTOP_ID = accessibility:desktop():id(),
  VISIBILITY = {NOT_VISIBLE = 1, VISIBLE = 2, SCROLL_REQUIRED = 3},
  NO_EARCON = false,
  NO_SPEECH = false
}


__cursor_id__ = 0 --luacheck: allow defined

function cursorAbstract:new()
  __cursor_id__ = __cursor_id__ + 1
  c = {} --luacheck: allow defined
  setmetatable(c, self)
  self.__index = self
  c.log = logger:new("cursor")
  c['id'] = __cursor_id__
  c.  sortedChildrenMap   = {}

  return c
end
function cursorAbstract:init()
self.log:print(logger.ERROR, "abstract cursor init called. did you forget to implement this in your derived class?")
end

-- cursor target logic
-- tappable is an ancestor of text
-- always speak subtree of focus
-- touch explore:
--   walk up looking for a tappable ancestor, move cursor to it if found, else focus touched element
-- linear nav:
--   forward - find next speakable or tappable, do not search subtree of starting point
--   backward - find prev speakable or tappable, if speakable walk up looking for tappable ancestor, move cursor to it if found, else focus speakable

-- Gets whether a potential linear navigation target can be focused next
--
-- defines rules for navigating inside a pane element, whether to focus elements that are offscreen and whether to scroll to them if possible.
-- @param    targetElement - element being considered for potential focus
-- @return    true if the target can be focused, false otherwise
function cursorAbstract:isValidNavigationTarget(target)
  self.log:print(logger.EXTRA, "isValidNavigationTarget")
  -- when a keyboard or other pane is active, restrict linear navigation to the pane's children.
  -- otherwise the user can  linear nav off the end of the keyboard and onto the background screen.
  -- note: this assumes target and self.element are not nil, which is a valid assumption because of where this function is invoked
  local currentWindowInfo = utilities:getParentWindowInfo(self.element)
  -- get the target's window information
  local targetWindowInfo = utilities:getParentWindowInfo(target)
  if currentWindowInfo then
    self.log:print(logger.EXTRA, "current focus window index:", currentWindowInfo.index )
    if targetWindowInfo then
      self.log:print(logger.EXTRA, "target focus window index:", targetWindowInfo.index )
      if (currentWindowInfo.index < targetWindowInfo.index) then
        -- don't allow navigation away from the top level windows
        return false
      end
    -- if the target window doesn't have an index but the current window is the top most window, don't allow navigation
    elseif currentWindowInfo.index == 0 then
      return false
    end
  -- if the current window info is not set like webview but the target window is not the top most window, don't allow navigation
  elseif targetWindowInfo and targetWindowInfo.index > 0 then
    return false
  end -- test for parent window
  -- if nothing above failed, then the target can be navigated to
  return true
end --isValidNavigationTarget

-- return values for isVisibleWithScroll

-- auto scroll navigation direction
local AUTO_SCROLL = {NEXT = 1, PREVIOUS = 2}
-- return values for isHidden


function cursorAbstract:getScrollable()
  self.log:print(logger.ERROR, "cursorAbstract:getScrollable() called.did you forget to implement this in your derived class?")
  return nil
end

-- determines if an element is visible and attempts to automatically scroll its scrollable ancestor if not
--
-- @param target - the element to test for visibility
-- @param navDirection - the direction in which the user is linear navigating, next or previous
-- @return one of three "enum" values:
--            VISIBILITY.SCROLL_REQUIRED:  returned if the element is not visible but can be made visible with a scroll action
--            VISIBILITY.NOT_VISIBLE: element is not visible and can't be scrolled to
-- VISIBILITY.VISIBLE: element is visible
function cursorAbstract:autoScroll(target, navDirection)
  self.log:print(logger.DEBUG, "cursor.AutoScroll")

  -- lambda helper
  local invokeAutoScroll = function(direction, navDirection, scrollable)
    if not self.scrollPending then
      self.scrollPending = true
      self.scrollElement = self.element
      self.scrollAncestor = scrollable
      self.autoScrollDirection = navDirection
      self:scroll(direction, scrollable)
    end
    return self.VISIBILITY.SCROLL_REQUIRED
  end -- invokeAutoScroll

  local currentScrollable = self:getScrollable(self.element) -- may be nil
  local targetScrollable = self:getScrollable(target) -- may be nil
  local directions = utilities:getScrollDirections(currentScrollable) -- may be nil
  if (currentScrollable == targetScrollable) then
    -- not refreshing a scrolling list. skip to regular scroll visibility testing
    self.log:print(logger.EXTRA, "not a scrollable list or list is not pagable")
    goto is_visible
  elseif(currentScrollable == nil)  then
    -- navigating INTO a scrollable area, no scroll needed.
    self.log:print(logger.EXTRA, "entering scrollable area. no scroll required") 
    goto is_visible
  elseif (TV_SUPPORT_ENABLED == true) then
    -- auto scrolling is not supported on tv
    self.log:print(logger.DBGWARN, "auto scrolling not supported for TV. performing standard visibility test")
    goto is_visible
    elseif ((navDirection == AUTO_SCROLL.NEXT) and utilities:dictionaryContains(directions, "down")) then
    self.log:print(logger.DEBUG, "attempting to update refreshable list by scrolling down ")
    return invokeAutoScroll("down", navDirection, currentScrollable)
  elseif ((navDirection == AUTO_SCROLL.NEXT) and utilities:dictionaryContains(directions, "right")) then
    self.log:print(logger.DEBUG, "attempting to update refreshable list by scrolling right")
    return invokeAutoScroll("right", navDirection, currentScrollable)
  elseif ((navDirection == AUTO_SCROLL.PREVIOUS) and utilities:dictionaryContains(directions, "up")) then
    self.log:print(logger.DEBUG, "attempting to update refreshable list by scrolling up")
    return invokeAutoScroll("up", navDirection, currentScrollable)
  elseif ((navDirection == AUTO_SCROLL.PREVIOUS) and utilities:dictionaryContains(directions, "left")) then
    self.log:print(logger.DEBUG, "attempting to update refreshable list by scrolling left")
    return invokeAutoScroll("left", navDirection, currentScrollable)
  end

  ::is_visible::
  if target then
    self.log:printf(logger.DEBUG, "testing visibility for element %s", utilities:idToString(target:id()))
    local screen = utilities:getScreenDimensions()
    local viewport = { upper = {x = 0, y = 0}, lower = {x = screen.width, y = screen.height}}

    if targetScrollable then
      viewport = utilities:getBoundingBox(targetScrollable)
    end -- find viewport
    local position = utilities:getPosition(target)
    self.log:print(logger.EXTRA, "target position: ", utilities:convertPointToString(position))
    self.log:printf(logger.EXTRA, "viewport bounds: [%s, %s]", utilities:convertPointToString(viewport.upper), utilities:convertPointToString(viewport.lower))
    -- only consider scrolling if both the target and the current element are descendants of the same scrollable ancestor 
    if (position and targetScrollable and (targetScrollable == currentScrollable) and (not TV_SUPPORT_ENABLED)) then
      -- attempt to scroll the viewport if the target is offscreen for a non-refreshable list

      -- vertical test
      if position.y > viewport.lower.y then
        self.log:print(logger.DEBUG, "target is not visible. scrolling down")
        return invokeAutoScroll("down", navDirection, currentScrollable)
      elseif position.y < viewport.upper.y then
        self.log:print(logger.DEBUG, "target is not visible. scrolling up")
        return invokeAutoScroll("up", navDirection, currentScrollable)
      end
      -- horizontal test
      if position.x > viewport.lower.x then
        self.log:print(logger.DEBUG, "target is not visible. scrolling right")
        return invokeAutoScroll("right", navDirection, currentScrollable)
      elseif position.x < viewport.upper.x then
        self.log:print(logger.DEBUG, "target is not visible. scrolling left")
        return invokeAutoScroll("left", navDirection, currentScrollable)
      end -- horizontal test
    end -- if (currentScrollable == targetScrollable)

    -- check for visibility without scrolling
    self.log:printf(logger.EXTRA, "standard visibility test for element %s", utilities:idToString(target:id()))
    if position and utilities:areaContainsPoint(viewport.upper, viewport.lower, position) then
      self.log:printf(logger.DEBUG, "element %s is visible.", utilities:idToString(target:id()))
      return self.VISIBILITY.VISIBLE
    else
      self.log:printf(logger.DEBUG, "element %s is NOT visible.", utilities:idToString(target:id()))
      return self.VISIBILITY.NOT_VISIBLE
    end
  end -- if target 
  self.log:print(logger.DEBUG, "target is nil. returning VISIBILITY.NOT_VISIBLE")
  return self.VISIBILITY.NOT_VISIBLE
end -- autoScroll

-- Invoked after a scroll operation succeeds and the UCC tree is updated accordingly.
--
-- IMPORTANT NOTE: this method should ONLY be called by code in default.lua after an onChangeset event is received.
-- Note: calling this method from inside the changeset callback method from default.lua seems to invalidate self.element in that callstack.
--          The "correct" way to resolve this issue is to set a flag on the cursor object, then process pending flags in an update loop which runs outside of event received callstacks.
--          Consider revisiting at some point.
--
-- @param element - the element which was focused prior to the scroll invocation.
function cursorAbstract:onScrollPending(element)
  self.log:print(logger.VERBOSITY_LEVEL.DEBUG, "onScrollPending")
  if not self.element then 
    self.element = element
  end
  -- this should only be called from default.lua when we set the scrollPending flag, so this should always be true, but check anyway
  if (true == self.scrollPending) then
    -- we previously called next or prev but were waiting for the result of a scroll before trying again
    -- However, refreshable lists create and delete list items as they scroll,
    --which complicates focusing next items after the scroll completes.

    if(AUTO_SCROLL.NEXT == self.autoScrollDirection) then
      self.log:print(logger.VERBOSITY_LEVEL.DEBUG, "onScrollPending:  navigating to next item")
      -- navigating to the next item is mostly straightforward in a refreshable list
      if self.scrollAncestor and not self.element:parent() then
        self.log:print(logger.DEBUG, "self.element is an orphan.")
        -- if self.element is an orphan, it means the list destroyed the previously focused element when scrolling. focus the scrollable container, then call next to get to the first item
        self.element = self.scrollAncestor
      end
      -- call next whether self.element is an orphan or not
      if not self:next() then
        -- scrolling has yet to bring the target into view
        -- wait for more updates to the scrollable
        return
      end
    else
      -- scrolling backwards in a refreshable list is more complicated.
      self.log:print(logger.VERBOSITY_LEVEL.DEBUG, "onScrollPending:  navigating to previous item")
      if self.scrollAncestor and not self.element:parent() then
        self.log:print(logger.DEBUG, "self.element is an orphan")
        -- if self.element is an orphan, it means the list destroyed the previously focused element when scrolling. find the last child of the scrollable and focus it
        local lastItem = utilities:getLastListItem(self.scrollAncestor)
        self.element = lastItem
        if utilities:isActionable(self.element) and utilities:isAnyChildActionable(self.element) ~= utilities.ACTIONABLE_CHILDREN.YES then
          sound:select()
          self.presentationManager:setFocus(self.element)
        else
          -- call next to actually select the focusable element of the last item
          self:next()
        end
      else 
        -- if the previous focus is not an orphan, just call prev as normal
        if not self:prev() then
          -- scrolling has yet to bring the target into view
          -- wait for more updates to the scrollable
          return
        end
      end -- if self.scrollAncestor and not self.element:parent()
    end
    -- reset the scrolling flags
    self.scrollPending = false
    self.scrollElement = nil
    self.scrollAncestor = nil
  end --if (true == self.scrollPending) 
end -- onScrollPending

-- searches for the next child or sibling of the passed in element
-- if the input parameter is nil, returns a reference to the accessibility desktop root
-- @param e  the starting element with which to search. May be nil.
-- @param skipChildren  indicates whether to skip the children of the passed in element. True to skip.
-- @param stopAtElementId An element ID to stop search at. If not provided, the default ID is desktop element id.
-- @return the input element's first child node or its next available sibling if one exists, nil otherwise.
function cursorAbstract:getNextElement(e, skipChildren, stopAtElementId)
  stopAtElementId = stopAtElementId or self.DESKTOP_ID
  if not e then
    return accessibility:desktop()
  end

  if skipChildren then
    goto get_next_sibling
  end
  if e:id() == self.DESKTOP_ID then
    local firstChild = e:firstChild()
    if firstChild then
      return firstChild
    else
      return nil
    end
  end
  -- Add a do-block to restrict the scope of the local variable
  -- children because "goto" cannot skip past a local definition.
  do
    local children = self:getSortedChildren(e)
    if #children > 0 then
      return children[1]
    end
  end
  ::get_next_sibling::
  local sibling = nil --luacheck: ignore 311
  repeat
    local siblings = self:getSortedChildren(e:parent())
    for k,v in ipairs(siblings) do
      if v:id() == e:id() and k < #siblings then
          sibling = siblings[k+1]
          return sibling
      end
    end
    e = e:parent()
  until not e or e:id() == stopAtElementId
  return nil
end

-- selects the next element when linear navigating to the right
-- when no next element is available, plays clunk earcon and reads current element if text is available.
-- If currently focused element is an orphan, resets to the accessibility desktop root and speaks the first available element
function cursorAbstract:next(speakElement)
  print("Cursor.next")

  -- speakElement is required to support TV review mode
  if (speakElement == nil) then
    speakElement = true
  end
  
  local e = self.element
  if not e then
    e = accessibility:desktop()
  end
  if e then
    -- if the element is an orphan, reposition the cursor to the desktop element
    if not e:parent() and e:id() ~= self.DESKTOP_ID then
      e = accessibility:desktop()
      print("element is an orphan! resetting to the accessibility desktop root")
    elseif utilities:isActionable(e) and utilities:isAnyChildActionable(e) ~= utilities.ACTIONABLE_CHILDREN.YES then
      -- do not traverse the children of actionable items if there are no children actionable,
      -- or only a single redundant actionable child
      e = self:getNextElement(e, true)
    else
      -- look for a sibling or child of the selected element
      e = self:getNextElement(e, false)
    end
  end
  while true do
    if not e then
      -- if e is nil, see if we can auto scroll to get more items
      if (self.VISIBILITY.SCROLL_REQUIRED == self:autoScroll(e, AUTO_SCROLL.NEXT )) then
        -- abort and wait for the auto scroll to complete
        return false
      end
  
      -- bonk
      sound:clunk()
      print("Cursor.next - no next element")
      -- since we didn't navigate anywhere, speak the current element again if we can
      if self.element and (speakElement == true) then
        local flags = 0
        local text, flags  = self.presentationManager:getElementSpeechText(self.element)
        speechManager:speak(text, speechManager.TYPE_FOCUS | flags)
      end
      return false
    end
    local isHidden = utilities:isHidden(e)
    -- if the element itself is hidden, skip it and find the next element
    if isHidden == utilities.HIDDEN.SELF then
      self.log:print(logger.VERBOSITY_LEVEL.DEBUG, "Element " .. e:id() .. " is hidden so skip")
      e = self:getNextElement(e, false)
      goto next_iteration
    -- if the element and its descendants are hidden, skip it and its descendants and find the next element
    elseif isHidden == utilities.HIDDEN.SELF_AND_DESCENDANTS then
      self.log:print(logger.VERBOSITY_LEVEL.DEBUG, "Element " .. e:id() .. " and its decendants are hidden so find its sibling")
      e = self:getNextElement(e, true);
      goto next_iteration
    end
    if (utilities:isActionable(e) or utilities:speakable(e)) and (true == self:isValidNavigationTarget(e)) and (false == utilities:isRedundantText(e)) then
      local targetVisibility = self:autoScroll(e, AUTO_SCROLL.NEXT)        
      if (self.VISIBILITY.SCROLL_REQUIRED == targetVisibility) then
        -- a scroll is pending. just bail and wait for onScrollComplete to resume the linear navigation
        return false
      elseif (targetVisibility == self.VISIBILITY.VISIBLE) then
        self.element = e
        self:clearTextCursor()
        break
      end
    end
    -- current selection is not actionable or speakable, find a child or sibling
    e = self:getNextElement(e, false)
    ::next_iteration::
  end
  -- if we get this far, we must have selected a new element
  sound:select()
  self.presentationManager:setFocus(self.element, speakElement)
  return true
end

function cursorAbstract:getPrevElement(e)
  if not e then
    return nil
  end
  local sibling = nil --luacheck: ignore 311
  local siblings = self:getSortedChildren(e:parent())
  for k,v in ipairs(siblings) do
    if v:id() == e:id() and k > 1 then
        sibling = siblings[k-1]
    end
  end
  if not sibling then
    return e:parent()
  end
  e = sibling
  -- if an element and its children are hidden, do not find the deepest last child
  if utilities:isHidden(e) == utilities.HIDDEN.SELF_AND_DESCENDANTS then
    return e
  end
  local candidate = nil --luacheck: ignore 311
  repeat
    candidate = e
    local children = self:getSortedChildren(e)
    if #children == 0 then
      e = nil
    end
    e = children[#children]
  until not e
  return candidate
end

-- selects the previous focusable element in the tree and speaks it if possible
-- if no previous element is available, plays the clunk earcon and speaks the focused element if possible
-- if the current element is an orphan, resets to the desktop root and speaks the first element available
function cursorAbstract:prev(speakElement)
  print("Cursor.prev")

  -- speakElement is required to support TV review mode
  if (speakElement == nil) then
    speakElement = true
  end

  -- if the element is an orphan, call cursor.next instead
  -- this seems counterintuitive, but cursor.next will reset to the desktop root and correctly select the first speakable element
  if self.element then
    if not self.element:parent() and self.element:id() ~= self.DESKTOP_ID then
      print("element is an orphan! resetting to the accessibility desktop root")
      self:next()
      return
    end
  end
  local e = self:getPrevElement(self.element)
  while true do
    if not e then
      -- if e is nil, see if there we can get more items by auto scrolling
      if (self.VISIBILITY.SCROLL_REQUIRED == self:autoScroll(e, AUTO_SCROLL.PREVIOUS)) then
        -- abort and wait for the auto scroll to complete
        return false
      end

      -- bonk
      sound:clunk()
      print("Cursor.prev - no prev element")
      if self.element and (speakElement == true) then
        local flags = 0
        local text, flags  = self.presentationManager:getElementSpeechText(self.element)
        speechManager:speak(text, speechManager.TYPE_FOCUS | flags)
      end
      return false
    end
    if utilities:isHidden(e) == utilities.HIDDEN.NO and (utilities:isActionable(e) or utilities:speakable(e)) and (true == self:isValidNavigationTarget(e)) and (false == utilities:isRedundantText(e)) then
      local targetVisibility = self:autoScroll(e, AUTO_SCROLL.PREVIOUS)
      if (targetVisibility == self.VISIBILITY.SCROLL_REQUIRED) then
        -- a scroll is pending. just bail and wait for onScrollComplete to resume the linear navigation 
        return false
      elseif (targetVisibility == self.VISIBILITY.VISIBLE) then
        self.element = e
        self.textCursor = nil
        break
      end
    end
    e = self:getPrevElement(e)
  end
  repeat
    local traits = e:traits()
    if utilities:isActionable(e) and (not traits or (not traits.checkable and not traits.switchable)) then
      break
    end
    e = e:parent()
  until not e
  -- only speak the actionable parent of a textual element if the actionable parent doesn't have actionable children,
  -- or only a single redundant actionable child
  if e and utilities:isAnyChildActionable(e) ~= utilities.ACTIONABLE_CHILDREN.YES then
    self.element = e
    self:clearTextCursor()
  end
  sound:select()
  self.presentationManager:setFocus(self.element, speakElement)
  return true
end

function cursorAbstract:click()
  print("Cursor.click")
  if not self.element then
    sound:clunk()
    print("Cursor.click - no current element")
    return false
  end
  local traits = self.element:traits()
  if not traits then
    sound:clunk()
    print("Cursor.click - element has no traits")
    return false
  end
  if traits.tappable and traits.tappable.handler then
    sound:click()
    traits.tappable.handler()
    return true
  elseif traits.editable and traits.editable.editFunction then
    sound:click()
    traits.editable.editFunction()
    return true
  elseif traits.checkable and traits.checkable.toggleFunction then
    sound:click()
    traits.checkable.toggleFunction()
    return true
  elseif traits.switchable and traits.switchable.toggleFunction then
    sound:click()
    traits.switchable.toggleFunction()
    return true
  end
  sound:clunk()
  print("Cursor.click - element not clickable")
  return false
end

function cursorAbstract:longClick()
  print("Cursor.longClick")
  if not self.element then
    print("Cursor.longClick - no current element")
    return false
  end
  local e = self.element
  while e do
    local traits = e:traits()
    if traits and traits.longPress and traits.longPress.handler then
      sound:click()
      traits.longPress.handler()
      return true
    end
    local props = e:props()
    if props and props.actions then
      local actions = props.actions
      if #actions > 0 then
        for i,v in ipairs(actions) do
          if v.name == "longpress" then
            print("Cursor.longClick - find longpress custom action")
            sound:click()
            v.invokeFunction()
            return true
          end
        end
      end
    end
    -- traverse up the tree to find a long-pressable ancestor to perform the long click
    e = e:parent()
    if self:isEmbeddedPublisherRoot(e) then
      local traits = e:traits()
      e = accessibility:requestElement(traits.publisherRoot.parentElementId)
    end
  end
  print("Cursor.longClick - element not longClickable")
  return false
end

function cursorAbstract:tappable(e)
  local traits = e:traits()
  if not traits then
    return false
  end
  local props = e:props()
  if traits.tappable then
    -- special handle the tappable container in webview
    if props and props.role and props.role == "genericContainer" then
      return false
    end
    return true
  end
  return false
end

function cursorAbstract:isEmbeddedPublisherRoot(e)
  if not e then
    return false
  end
  local parent = e:parent()
  if parent and parent:id() ~= 1 then
    local traits = e:traits()
    if traits and traits.publisherRoot then
      return true
    end
  end
  return false
end

-- performs a scroll action in the given direction
--
-- @param direction - the cardinal direction in which to scroll
-- @param scrollable - [OPTIONAL] the scrollable element on which to perform the scroll operation
-- @return true if the scroll can be performed, false otherwise
function cursorAbstract:scroll(direction, scrollable)
  local traits = nil --luacheck: ignore 311
  
  if not scrollable then
    self.log:printf(logger.DEBUG, "cursor.scroll(%s)", direction)
    -- walk up the tree and find a scrollable ancestor to act upon
    scrollable = self.element
    while scrollable do
      traits = scrollable:traits()  
      if traits and traits.scrollable then
        self.log:print(logger.DEBUG, "found scrollable with ID = ", scrollable:id())
        break
      end
      -- check the element's parent
      scrollable = scrollable:parent()
    end
  else
    -- the optional parameter is non-nil, so use that
    self.log:printf(logger.DEBUG, "cursor.scroll(%s, %s)", direction, utilities:idToString(scrollable:id()))
  end

  if scrollable then
    -- reuse the traits from the search above if possible
    traits = traits or scrollable:traits()  
    -- make sure the direction we want to scroll in is contained in the scrollable's directions trait
    if traits and traits.scrollable and traits.scrollable.directions and utilities:dictionaryContains(traits.scrollable.directions, direction) then
      self.log:print(logger.DEBUG, "scrolling in direction: ", direction)
      traits.scrollable.pageFunction("string", "direction", direction)
      self.element = nil
      self:clearTextCursor()
      sound:scroll()
      return true
    end
  end
  -- can't scroll for whatever reason
  sound:clunk()
  return false
end -- scroll

function cursorAbstract:scrollUp(scrollable)
  print("Cursor.scrollUp")
  self:scroll("up", scrollable)
end

function cursorAbstract:scrollDown(scrollable)
  print("Cursor.scrollDown")
  self:scroll("down", scrollable)
end

function cursorAbstract:scrollRight(scrollable)
  print("Cursor.scrollRight")
  self:scroll("right", scrollable)
end

function cursorAbstract:scrollLeft(scrollable)
  print("Cursor.scrollLeft")
  self:scroll("left", scrollable)
end

-- sort the children of an element by zOrder
function cursorAbstract:getSortedChildren(element)
  if not element then
    return {}
  end
  local sortedChildren = {}
  local cached = self.sortedChildrenMap[element:id()]
  if cached then
    local requestedElement = nil
    for k,v in ipairs(cached) do
      requestedElement = accessibility:requestElement(v)
      if requestedElement then
        table.insert(sortedChildren, requestedElement)
      end
    end
    return sortedChildren
  else
    self.sortedChildrenMap[element:id()] = {}
  end
  local children = {}
  local e = element:firstChild()
  local index = 1
  while e do
    local child = {}
    child.element = e
    child.index = index
    table.insert(children, child)
    e = e:nextSibling()
    index = index + 1
  end
  table.sort(children, function(c1, c2) return utilities:sortElementWithZorder(c1, c2) end)
  for i,_  in ipairs(children) do
    table.insert(sortedChildren, children[i].element)
    table.insert(self.sortedChildrenMap[element:id()], children[i].element:id())
  end
  return sortedChildren
end

-- @brief called by the default context  in its changeset processing method
--        used  by the cursor to iterate over the created changeset  
-- @param list - the created elements list from the changeset
function cursorAbstract:processChangesetCreatedList(list)
  -- no-op
end

-- @brief called by the default context  in its changeset processing method
--        used  by the cursor to iterate over the updated changeset  
-- @param list - the updated elements list from the changeset
function cursorAbstract:processChangesetUpdatedList(list)
  --no-op
end

-- @brief called by the default context  in its changeset processing method
--        used  by the cursor to iterate over the deleted changeset  
-- @param list - the deleted elements list from the changeset
function cursorAbstract:processChangesetDestroyedList(list)
  --no-op
end

-- @brief called from the default context when changeset processing is complete
function cursorAbstract:onChangesetProcessComplete()
  -- only put functionality which is common to all device profiles here

  -- process live regions
  local liveRegionCandidates = {}
  for id, _ in pairs(self.liveRegions) do
    table.insert(liveRegionCandidates, id)
  end
  table.sort(liveRegionCandidates)
  for _, id in pairs(liveRegionCandidates) do
    local element = accessibility:requestElement(id)
    local traits = element:traits()
    if not traits or not traits.live then 
      -- element is invalid, remove it from the map
      self.liveRegions[id] = nil
      goto CONTINUE
    end
    if (true == self.liveRegions[id]) then
      -- this live region element was previously spoken
      goto CONTINUE
    end

    -- ensure this element is in the foreground
    if not utilities:belongsToForegroundWindow(element) then
      -- this element is not in the foreground. skip it.
      goto CONTINUE
    end
    if (utilities:isSelfOrAncestryHidden(element) == true) then
      -- this element is not visible. skip it.
      goto CONTINUE
    end

    local mode = traits.live.mode or "off"
    local flags  = 0
    local text, flags = self.presentationManager:getElementSpeechText(element)
    if (mode == "polite") then
      -- queue this utterance
      speechManager:speak(text,  speechManager.TYPE_ALERT_POLITE | flags)
    elseif (mode == "assertive") then
      -- interrupt the current utterance and speak immediately
      if (speechManager:speak(text,  speechManager.TYPE_ALERT_ASSERTIVE | flags)  ~= speechManager.INVALID_ID) then
        self.presentationManager:stop()
      end
    end
    -- set this element's map value to true so it isn't spoken  redundantly
    self.liveRegions[id] = true
    ::CONTINUE::
  end

  self.sortedChildrenMap = {}
end -- onChangesetUpdated

function cursorAbstract:getOnScreenText(e)
  local onScreenText = ""
  local text = utilities:getText(e)
  if text ~= "" or not e:firstChild() then
    onScreenText = text
  else
    local element = e
    repeat
      text = utilities:getText(e)
      if text ~= "" then
        onScreenText = onScreenText .. text
      end
      local firstChild = e:firstChild()
      if firstChild then
        e = firstChild
      else
        local sibling = nil --luacheck: ignore 311 (luacheck reports variable unused, but it's assigned two lines later)
        while e do
          sibling = e:nextSibling()
          if sibling then
            e = sibling
            break
          else
            if e == element then
              break
            end
            e = e:parent()
            if e == element then
              break
            end
          end
        end
      end
    until not e or e == element
  end
  if ("" == onScreenText) then
    local props = e:props()
    if (props and props.description and("" ~= props.description))then
      onScreenText = props.description -- this might also be an empty string
    end
  end

  log_debug("CasperL_cursor", "Cursor.getOnScreenText", onScreenText)
  return onScreenText
end

-- @brief  prepares the text_iterator  to operate on the current element
-- @return true if the text_iterator is ready to process text, false otherwise
-- @note returns true if the text iterator was previously initialized for the current  element
function cursorAbstract:initializeTextCursor()
  if not self.element or not self.element:traits() or (self.element:id() == self.DESKTOP_ID ) then
    return false
  end
  if not self.textCursor then
    self.textCursor = {}
    local traits = self.element:traits()
    self.textCursor.traits = traits
    self.textCursor.isEditable = (traits and traits.editable ) ~= nil
    self.textCursor.text = self:getOnScreenText(self.element)
    text_iterator:setText(self.textCursor.text )
    if traits and traits.editable and traits.editable.selectionStart and traits.editable.selectionStart > 0 then
      text_iterator:setPosition(traits.editable.selectionStart)
    end
  end
  return true
end

function cursorAbstract:clearTextCursor()
  self.textCursor = nil
  text_iterator:setText("")
end

-- @brief updates the current editable with the text_iterator's position
function cursorAbstract:updateEditable()
  if self.textCursor.isEditable   and
  self.textCursor.text  and (self.textCursor.text ~= "") and 
  self.textCursor.traits.editable.selectFunction then
    -- clamp since text_iterator can set  it's position to -1 in some cases if it's out of bounds
    local cursorPosition = math.clamp(text_iterator:getPosition(), 0, self.textCursor.text :len()) 
    self.textCursor.traits.editable.selectFunction("integer", 
                                                    "selectionStart", cursorPosition, 
                                                    "selectionEnd", cursorPosition)
  end
end

-- @brief speaks the previous text at the current granularity level
-- @param playSound - flag indicating whether to play an earCon when there's no more text to speak
-- @brief getTextFunction - method  called to get the previous text at the current granularity level
function cursorAbstract:granularityMovePrevious(playSound, getTextFunction)
  local caller = tostring(debug.getinfo(2).name)
  if not self.element then
    sound:clunk()
    self.log:printf(logger.ERROR, "%s - self.element is nil", caller)
    return false
  end

  -- playSound is required to support  review mode for TV devices
  if (playSound == nil) then
    playSound = true
  end
  
  if (self:initializeTextCursor() == true) then
    -- get the text to speak from the text iterator function
    local text = getTextFunction()
    if (text ~= "") then
      self.log:printf(logger.DEBUG, "%s: speaking %s", caller, text) 
      speechManager:speak(text,  speechManager.TYPE_STRING)
      self:updateEditable()
      return true
    elseif self.textCursor.isEditable then
      -- moving the cursor to the very beginning of an editable produces no text 
      -- but updateEditable still needs to be called
      self:updateEditable()
      end
  end
  if playSound then
    sound:clunk()
  end
  return false
end

-- @brief speaks the next text at the current granularity level
-- @param playSound - flag indicating whether to play an earCon when there's no more text to speak
-- @brief getTextFunction - method  called to get the next text at the current granularity level
function cursorAbstract:granularityMoveNext(playSound, getTextFunction)
  local caller = tostring(debug.getinfo(2).name)
  self.log:printf(logger.EXTRA, "%s", caller)
  if not self.element then
    sound:clunk()
    self.log:printf(logger.ERROR, "%s - self.element is nil", caller)
    return false
  end
  
  -- playSound is required to support  review mode for TV devices
  if (playSound == nil) then
    playSound = true
  end
  if (self:initializeTextCursor() == true) then
    local text = getTextFunction()
    if (text ~= "") then
      speechManager:speak(text, speechManager.TYPE_STRING)
      self:updateEditable()
      self.log:printf(logger.DEBUG, "%s: speaking %s", caller, text) 
      return true
    elseif self.textCursor.isEditable then
      -- moving the cursor to the very end of an editable produces no text 
      -- but updateEditable still needs to be called
      self:updateEditable()
    end
  end
  if playSound then
    sound:clunk()
  end
  return false
end

-- @brief speaks the current word when switching to word granularity mode
function cursorAbstract:setWordGranularityMode()
  if self:initializeTextCursor() then
    if (self.textCursor.isEditable == true) then
      -- don't do anything if self.element is an editable
      return
    end

    -- speak the current word
    speechManager:speak(text_iterator:currentWord(), speechManager.TYPE_STRING)
    self:updateEditable()
  end
end

-- @brief speaks the first character of the current word when switching to character granularity mode
function cursorAbstract:setCharacterGranularityMode()
  if self:initializeTextCursor() then
    if (self.textCursor.isEditable == true) then
      -- don't do anything if self.element is an editable
      return
    end
  
    -- move to the current word
    text_iterator:currentWord()
    -- then speak the first character
    speechManager:speak(text_iterator:getCurrentChar(), speechManager.TYPE_STRING)
    self:updateEditable()
  end
end

function cursorAbstract:prevChar(playSound)
  local getText = function()
    return text_iterator:prevChar()
  end
  return self:granularityMovePrevious(playSound, getText)
end

function cursorAbstract:nextChar(playSound)
  local getText = function()
    return text_iterator:nextChar()
  end
  return self:granularityMoveNext(playSound, getText)
end

-- @brief moves to and speaks the last character of the current element
function cursorAbstract:lastChar()
  if not self.element or not self.element:traits() then
    sound:clunk()
    self.log:print(logger.DBGWARN , "Cursor.lastChar - element is nil or invalid")
    return false
  end
  if (self:initializeTextCursor() == true)  and
  self.textCursor.text ~= "" then
    -- move the iterator to the last byte of the text
    text_iterator:setPosition(self.textCursor.text:len())
    -- get the previous char since the iterator is at the end of the string
    local char = text_iterator:prevChar()
    speechManager:speak(char, speechManager.TYPE_STRING)
    self:updateEditable()
    return true
  end
  sound:clunk()
  self.log:print(logger.ERROR, "lastChar - no last character")
  return false
end

function cursorAbstract:prevWord(playSound)
  local getText = function()
    return text_iterator:prevWord()
  end
  return self:granularityMovePrevious(playSound, getText)
end

function cursorAbstract:nextWord(playSound)
  local getText = function()
    return text_iterator:nextWord()
  end
  return self:granularityMoveNext(playSound, getText)
end

-- @brief moves to and speaks the last word of the current element
function cursorAbstract:lastWord()
  if not self.element or not self.element:traits() then
    sound:clunk()
    self.log:print(logger.DBGWARN , "lastWord: element is nil or invalid")
    return false
  end
  if (self:initializeTextCursor() == true)  and
  self.textCursor.text ~= "" then
    -- move the iterator to the last byte of the text
    text_iterator:setPosition(self.textCursor.text:len())
    -- get the previous word since the iterator is at the end of the string
    local word = text_iterator:prevWord()
    speechManager:speak(word, speechManager.TYPE_STRING)
    self:updateEditable()
    return true
  end
  sound:clunk()
  self.log:print(logger.ERROR, "lastWord- no last word")
  return false
end

function cursorAbstract:prevSentence(playSound)
  local getText = function()
    return text_iterator:prevSentence()
  end
  return self:granularityMovePrevious(playSound, getText)
end

function cursorAbstract:nextSentence(playSound)
  local getText = function()
    return text_iterator:nextSentence()
  end
  return self:granularityMoveNext(playSound, getText)
end

-- @brief moves to and speaks the last sentence of the current element
function cursorAbstract:lastSentence()
  if not self.element or not self.element:traits() then
    sound:clunk()
    self.log:print(logger.DBGWARN , "lastSentence: element is nil or invalid")
    return false
  end
  if (self:initializeTextCursor() == true)  and
  self.textCursor.text ~= "" then
    -- move the iterator to the last byte of the text
    text_iterator:setPosition(self.textCursor.text:len())
    -- get the previous sentence since the iterator is at the end of the string
    local sentence = text_iterator:prevSentence()
    speechManager:speak(sentence, speechManager.TYPE_STRING)
    self:updateEditable()
    return true
  end
  sound:clunk()
  self.log:print(logger.ERROR, "lastSentence: no last sentence")
  return false
end

-- Increment the adjustable by a certain amount
-- @param value The value to adjust. It's optional. If not specified, the default value is 1.
--              The actual value to be adjust is the maximum between the value and minimum step
--              size if the adjustable has a minimum step size.
function cursorAbstract:incrementAdjustable(value)
  value = value or 1
  if self.element
    and self.element:id() ~= self.DESKTOP_ID then
    local traits = self.element:traits()
    if traits and traits.adjustable and traits.adjustable.incrementFunction then
      if traits.adjustable.minStepSize then
        value = math.max(value, traits.adjustable.minStepSize)
      end
      traits.adjustable.incrementFunction("double", "value", value)
      return true
    end
  end
  return false
end

-- Decrement the adjustable by a certain amount
-- @param value The value to adjust. It's optional. If not specified, the default value is 1.
--              The actual value to be adjust is the maximum between the value and minimum step
--              size if the adjustable has a minimum step size.
function cursorAbstract:decrementAdjustable(value)
  value = value or 1
  if self.element
    and self.element:id() ~= self.DESKTOP_ID then
    local traits = self.element:traits()
    if traits and traits.adjustable and traits.adjustable.decrementFunction then
      if traits.adjustable.minStepSize then
        value = math.max(value, traits.adjustable.minStepSize)
      end
      traits.adjustable.decrementFunction("double", "value", value)
      return true
    end
  end
  return false
end

--[[
 * @brief callback method invoked when an AlexaEventObserver event is received
 * @param eventType - the type of Alexa event received
 * @note this is a no-op. override this method in profile specific  cursor implementations.
 --]]
function cursorAbstract:onAlexaEvent(eventType)
self.log:print(logger.SPAM, "onAlexaEvent: abstract method invoked. Did you forget to define this method in your concrete implementation?")
end -- onAlexaEvent

--[[
 * @brief callback method invoked when a StateChangeEventObserver event is received
 * @param eventType - the type of state change event received
 * @note this is a no-op. override this method in profile specific  cursor implementations.
 --]]
 function cursorAbstract:onStateChangeEvent(eventType)
  self.log:print(logger.SPAM, "onStateChangeEvent: abstract method invoked. Did you forget to define this method in your concrete implementation?")
  end -- onStateChangeEvent

-- required to export this module
return cursorAbstract
