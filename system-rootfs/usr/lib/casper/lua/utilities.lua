-- Copyright (c) 2022 - 2025 Amazon.com, Inc. or its affiliates. ALL RIGHTS RESERVED.
--
-- AMAZON PROPRIETARY/CONFIDENTIAL
-- utilities module - common utility functions for use in other Lua modules
--
-- lua check warning configuration:
--   suppress various 'line too long' warnings
--     luacheck: no max line length
--   suppress warnings for setting nonstandard global variables
--     luacheck: globals display logger
--   suppress warnings for unused parameter 'self'  This warning is generated for every class function defined with 'function class:funcName()'
--      luacheck: ignore unused self
logger = logger or require('logger')

local utilities = {
  log = logger:new("utilities"),
  HIDDEN = {NO = 1, SELF = 2, SELF_AND_DESCENDANTS = 3},
  ACTIONABLE_CHILDREN = {NO = 1, YES = 2, SINGLE_REDUNDANT = 3},
  SSML_TAG_MATCH_START = "^<speak>", -- used to find ssml tags in a string
}

-- module-wide variables
local _Screen = {width = 0, height = 0}
local _Zero = {value = 0}


-- the following functions return complex, non-POD values like elements or cartesian points

-- utility to get the offset of a given element
--
-- walks up the tree and accumulates the offset values of each parent
--
-- @param targetElement the element  for which to find  an offset
-- @return an x, y point  representing the current element's screen absolute offset
function utilities:getOffset(targetElement)
  local offset = {x = 0, y = 0}
  if targetElement then
    local currentElement = targetElement:parent() -- start with the target's parent
    while currentElement  do
      local traits = currentElement:traits()
      if traits and traits.visibility and traits.visibility.bounds then
        -- add the upper left bounds to the accumulator, remembering that lua is a stupid one-based array language
        offset.x = offset.x + traits.visibility.bounds[1].x
        offset.y = offset.y + traits.visibility.bounds[1].y

        -- special case for scrollable containers, which have their own offset trait
        -- subtract the offset value to get the current screen offset
        if traits.scrollable and traits.scrollable.offset then
          offset.x = offset.x - traits.scrollable.offset.x
          offset.y = offset.y - traits.scrollable.offset.y
        end
      end
      currentElement = currentElement:parent() -- walk up to the next parent
    end -- while currentElement
  end -- if targetElement
  return offset
end -- getOffset

-- Gets the absolute position of a given element
--
-- Note: gets a point representing the center of the element, not its upper left corner.
--       Output includes the element's offset.
--
-- @param targetElement - the  element for which to obtain a position
-- @return the elements absolute position represented as an x, y point.
function utilities:getPosition(targetElement)
  self.log:print(logger.VERBOSITY_LEVEL.EXTRA, "utilities.getPosition")
  -- lambda helper function
  local getMidpoint = function(a, b)
    return a + ((b - a) / 2)
  end

  local position = {}
  local traits = targetElement:traits()
  if traits and traits.visibility and traits.visibility.bounds then
    position.x = getMidpoint(traits.visibility.bounds[1].x, traits.visibility.bounds[3].x)
    position.y = getMidpoint(traits.visibility.bounds[1].y, traits.visibility.bounds[3].y)
    local offset = utilities:getOffset(targetElement)
    position.x = math.floor(position.x + offset.x)
    position.y = math.floor(position.y + offset.y)
    return position
  end
  self.log:print(logger.VERBOSITY_LEVEL.DEBUGWARN, "utilities.getPosition: target has no positional information. returning nil")
  return nil
end -- getPosition

-- gets the anchor point (upper left corner) of an element
--
-- Note: some elements, like publisher roots, don't have bounding information.
-- Their anchor point is assumed to be at the origin (0, 0).
--
-- @param target - the element for which to return an anchor point
-- @return a cartesian point (x,y) represented as a table object with x and y fields
function utilities:getAnchorPoint(target)
  local anchor = {x= 0, y = 0}
  local bounds  = self:getBoundingBox(target)
  if bounds then
    anchor.x = bounds.upper.x
    anchor.y = bounds.upper.y
  end
  return anchor
end -- getAnchorPoint

-- gets the screen-relative bounds of an element
--
-- Note: assumes bounding polygons are rectangles.
--
-- @param targetElement - the element for which to obtain a bounding box
-- @param offset - optional (x,y) offset to add to the bounding rectangle values
-- @return a table object representing the bounding rectangle for the given object with the following fields:
--            upper.x - upper left x coordinate
--            upper.y - upper left y coordinate
--            lower.x - lower right x coordinate
--            lower.y - lower right y coordinate
-- e.g. use [rValue].upper.x to  obtain the upper left x coordinate
function utilities:getBoundingBox(targetElement, offset)
  local bounds = {}
  bounds. upper = {x = 0, y = 0}
  bounds.lower = {x = 0, y = 0}
  if not offset then
  offset = self:getOffset(targetElement)
end

  local traits = targetElement:traits()
  if traits and traits.visibility and traits.visibility.bounds then
    -- remember that Lua has one-based arrays for some dumb reason
    bounds.upper.x = offset.x + traits.visibility.bounds[1].x
    bounds.upper.y = offset.y + traits.visibility.bounds[1].y
    bounds.lower.x = offset.x + traits.visibility.bounds[3].x
    bounds.lower.y = offset.y + traits.visibility.bounds[3].y
  end
  return bounds
end -- getBoundingBox

-- wrapper function for display:getWidth and display:getHeight
--
-- @return the lower right most visible point on the device display,
--         represented as a table object with x and y coordinate fields
function utilities:getScreenDimensions()
  if ((_Zero.value == _Screen.width) or (_Zero.value == _Screen.height))  then
    if display then
      _Screen.width = display:getWidth()
      _Screen.height = display:getHeight()
    else
      self.log:print(logger.VERBOSITY_LEVEL.WARNING, "display info object is nil!")
    end -- if display
  end
  return _Screen
end -- getScreenDimensions

-- walks up the tree and looks for the first parent with the collection trait
--
-- @param element the element  for which to find  a  parent with the collection trait
-- @return ancestor with collection trait if found, nil otherwise
function utilities:getNearestCollection(target)
  if target then
    local currentElement = target:parent() -- start with the target's parent
    while currentElement  do
      local traits = currentElement:traits()
      if traits and traits.collection then
        return currentElement
      end
    currentElement = currentElement:parent() -- walk up to the next parent
    end
    -- if we run out of parents and get  here, the target is not contained within a collection
    return nil
  end
  self.log:print(logger.VERBOSITY_LEVEL.WARNING, "getNearestCollection: targetElement is nil")
  return nil
end -- getNearestCollection

-- walks up the tree and looks for a parent with the scrollable trait
--
-- @param element the element  for which to find  a scrollable parent
-- @return scrollable ancestor if found, nil otherwise
function utilities:getScrollableParent(target)
  if target then
    local currentElement = target:parent() -- start with the target's parent
    while currentElement  do
      local traits = currentElement:traits()
      if traits and traits.scrollable and traits.scrollable.offset then
        return currentElement
      end
    currentElement = currentElement:parent() -- walk up to the next parent
    end
    -- if we run out of parents and get  here, the target is not contained in a scrollable element
    return nil
  end
  self.log:print(logger.VERBOSITY_LEVEL.WARNING, "getScrollableParent: targetElement is nil")
  return nil
end -- getScrollableParent


function utilities:getScrollDirections(scrollable)
  self.log:print(logger.DEBUG, "utilities.getScrollDirections")
  if scrollable then
    self.log:print(logger.EXTRA, "utilities.getScrollDirection: scrollable  = ", scrollable:id())
    local traits = scrollable:traits()
    if traits and traits .scrollable and traits.scrollable.directions then
      return traits.scrollable.directions
    end
  end
  self.log:print(logger.EXTRA, "utilities.getScrollDirection: scrollable is nill.")
  return nil
end -- getScrollDirections

-- Gets the publisher root for a given element
-- walks up the tree from a given element looking for the publisher root element.
--
-- @param element - the element at which to begin searching for a publisher root.
-- @return the element's publisher root if found, nil otherwise
function utilities:getPublisherRootForElement(element)
  if element then
    -- start with the element's parent
    local current = element:parent()
    while current do
local traits = current:traits()
      if traits and traits.publisherRoot  then
        return current
      end
    current = current:parent()
    end -- while current do
  end
-- something's wrong if we can't find a publisher root
  --print("[WARNING] could not locate publisher root for element ", element:id())
  self.log:print(logger.VERBOSITY_LEVEL.WARNING, "could not locate publisher root for element " ..tostring(  element:id()))

  return nil
end -- getPublisherRootForElement

function utilities:getWindowInfoFromTraits( traits)
  --set defaults to not visible and max window index value
  local info = {canSpeak  = false, index = 2147483647}
  if traits and traits.window then
    info.canSpeak = true
    if traits.window.index then
      info.index = traits.window.index
      if (info.index ~= 0) then
        info.canSpeak = false
      end
    else
      -- window is a child modal and has no index in the tree
      info.index = -1
    end
  end
  return info
end -- getWindowInfo
-- Gets the parent window for a given element
-- walks up the tree from a given element looking for the window element.
--
-- @param element - the element at which to begin searching for a window.
-- @return the element's parent windowif found, nil otherwise
function utilities:getParentWindowInfo(element)
  if element then
    -- start with the element's parent
    local current = element:parent()
    while current do
      local traits = current:traits()
      if traits and traits.window then
        local  info = self:getWindowInfoFromTraits(traits)
        info.element = current
        info.id = current:id()
        self.log:printf(logger.EXTRA, "getParentWindowInfo: returning info: id = %d, canSpeak = %s, index = %s", info.id, tostring(info.canSpeak), tostring(info.index))
        return info
      end
    current = current:parent()
    end -- while current do
  end
  return nil
end -- getParentWindowInfo

-- gets the last top-level child of a scrollable container
--
-- @param scrollable - the element whose last child to find
-- @return child element if found, nil otherwise
function utilities:getLastListItem(scrollable)
  local last = nil
  if scrollable then
    local current = scrollable:firstChild()
      while current do
      last = current
      current = current:nextSibling()
    end -- while current
  end
    -- once we run out of siblings, we've found the last item in the list. it could be nil if the list is broken somehow
  return last
end -- getLastListItem

-- @brief gets the displayed or description text for an element
--
-- @param element - the element from which to extract text
--
--@return the element's descriptive text if found, empty string otherwise
function utilities:getText(element)
  local text = ""
  local props = element:props()
  if props and props.text then
    for _, v in pairs(props.text) do
      local t = v["text"]
      if t and t ~= "" then
        text = (text == "") and t or (text .. " " .. t)
      end
    end
  end
  return text
end -- getText

-- @brief given an element, walks up the tree looking for the nearest node with the window trait
--
-- @param element - the node from which to begin searching
function utilities:getWindow(element)
  local current = element
  while current do
    self.log:printf(logger.SPAM, "getWindow() - checking element %d ", current:id())
    local traits = current:traits()
    if traits and traits.window then
      self.log:printf(logger.EXTRA, "getWindow() - element has window trait, returning %s", utilities:idToString(current:id()))
      return current
    end
    current = current:parent()
  end -- while current
  self.log:printf(logger.DBGWARN , "getWindow() - element %s has no parent window? returning nil!", utilities:idToString(element:id()))
  return nil
end -- getWindow

-- @brief computes the string difference between two text chunk vectors
-- @param oldText - the first text chunk vector to compare
-- @param newText - the second text chunk vector to compare
-- @param isEdit - boolean indicating whether the text  is from an editable text field
-- @return  a string containing the difference between the text chunk vectors, may be empty
-- @return  integer indicating by how many characters the  text size increased or decreased, may be zero
function utilities:computeTextChunksDiff(oldText, newText, isEdit)
  local ot = ""
  for k, v in pairs(oldText) do
    local t = v["text"]
    if t and t ~= "" then
      ot = (ot == "") and t or (ot .. " " .. t)
    end
  end
  local nt = ""
  for _, v in pairs(newText) do
    local t = v["text"]
    if t and t ~= "" then
      nt = (nt == "") and t or (nt .. " " .. t)
    end
  end
  local diff = ""
  local sizeChange = 0
  if isEdit then
    diff = self:computeEditTextDiff(ot, nt)
    sizeChange = utf8.len(nt) - utf8.len(ot)
  elseif ot ~= nt then
    diff = nt
    sizeChange = utf8.len(nt) 
  end
  return diff, sizeChange
end -- function computeTextChunksDiff

-- @brief Find the characters that the user inputs or deletes in an edit field
-- @Return string containing the new text str2 if more than one substring in str2 is different than str1
-- @note Examples:
--   computeEditTextDiff("", "a") => "a"
--   computeEditTextDiff("a", "ab") => "b"
--   computeEditTextDiff("a", "ba") => "b"
--   computeEditTextDiff("abc", "adefbc") => "def"
--   computeEditTextDiff("abc", "ab") => "c"
--   computeEditTextDiff("abc", "ac") => "b"
--   computeEditTextDiff("ab", "b") => "a"
--   computeEditTextDiff("ab", "") => "ab"
function utilities:computeEditTextDiff(str1, str2)
  if str1 == "" then
    return str2
  end
  if str2 == "" then
    return str1
  end
  local s = ""
  local deleted = false
  if string.len(str1) > string.len(str2) then
    s = str2
    str2 = str1
    str1 = s
    deleted = true
  end
  local j = 1
  local diff = ""
  for i = 1, string.len(str1) do
    if j <= string.len(str2) then
      if string.sub(str1, i , i) == string.sub(str2, j, j) then
        j = j + 1
      else
        -- if there are more than one substring that is different between str1 and str2,
        -- which shouldn't happen, return the new text.
        if diff ~= "" then
          diff = deleted and str1 or str2
          break
        end
        local temp = string.sub(str1, i, i)
        while j <= string.len(str2) and string.sub(str2, j , j) ~= temp do
          diff = diff .. string.sub(str2, j, j)
          j = j + 1
        end
        j = j + 1
      end
    else
      -- return the new text if iterating new text reaches the end but the old text still has characters.
      diff = deleted and str1 or str2
      break
    end
  end
  if j <= string.len(str2) then
    if diff == "" then
      diff = string.sub(str2, j)
    else
      -- if there are more than one substring that is different between str1 and str2,
      -- which shouldn't happen, return the new text.
      diff = deleted and str1 or str2
    end
  end
  -- if the text is changed from "abe" to "cd", return the new text.
  if diff == str2 and deleted then
    diff = str1
  end
  return diff
end -- function computeEditTextDiff

-- the following functions return boolean values and generally assert some sort of condition

-- determines if an element is visible on screen
--
-- Note: considers the element's midpoint position when calculating visibility.
--
-- @param targetElement - the element for which to test
-- @return true if visible, false otherwise
function utilities:isVisible(targetElement)
  self.log:print(logger.VERBOSITY_LEVEL.SPAM, "utilities.isVisible")
  local position = self:getPosition(targetElement)
  if not position.x or not position.y then
    --print("[WARN] utilities.isVisible: position is invalid. target is not visible.")
    self.log:print(logger.VERBOSITY_LEVEL.WARNING, "utilities.isVisible: target position is invalid. returning isVisible = false.")
    return false
  end
  local screen = self:getScreenDimensions()

  self.log:print(logger.VERBOSITY_LEVEL.SPAM, "screen dimensions = " .. self:convertPointToString(screen))

  local origin = {x = 0, y = 0}

  -- special case for items in scrollable containers
  local scrollable = self:getScrollableParent(targetElement)
  if scrollable then
    ---[[ debug
    self.log:print(logger.VERBOSITY_LEVEL.SPAM, "target is descendant of a scrollable")
    --]]
    -- if the target belongs to a scrollable, reduce the "screen dimensions" to fit the scrollable
    local anchor = self:getAnchorPoint(scrollable)
    local bounds = self:getBoundingBox(scrollable)
    origin.x = anchor.x
    origin.y = anchor.y

    screen.x = anchor.x + (bounds.lower.x - bounds.upper.x)
    screen.y = anchor.y + (bounds.lower.y - bounds.upper.y)
  end -- if scrollable

  ---[[ debug
  self.log:print(logger.VERBOSITY_LEVEL.SPAM,"viewport = " .. self:convertPointToString(origin) .. ", " .. self:convertPointToString(screen))
  self.log:print(logger.VERBOSITY_LEVEL.SPAM, "position = " .. self:convertPointToString(position))
  --]]
  -- order of  the followingt if statements matters for optimization.
  -- The screen height (vertical scrolling) test is most likely to fail,
  -- so it will short-circuit the rest of the logic and should come first.
  if position.y < screen.height and position.y >= origin.y then
    if position.x < screen.width and position.x >= origin.x then
      ---[[ debug
      self.log:print(logger.VERBOSITY_LEVEL.SPAM, "target is visible")
      --]]
      return true
    end
  end
  ---[[ debug
  self.log:print(logger.VERBOSITY_LEVEL.SPAM, "target is not visible")
  --]]
  return false
end -- isVisible

-- Determines if a given point is contained within a specific element's bounding box
--
-- @param target - the element whose bounding box to test.
-- @param point - the point to validate against.
-- @param offset - [OPTIONAL] an offset value to use instead of the target parameter's default offset
-- @return true if point is contain within target's bounds, false otherwise
function utilities:elementBoundsContainPoint(target, point, offset)
  ---[[ debug
  self.log:print(logger.VERBOSITY_LEVEL.SPAM, "utilities.elementBoundsContainPoint")
  --]]

    -- local helper which does the heavy lifting
  local contains = function (_target, _point, _offset)
    -- offset is an optional parameter. get a value if one is not provided
    _offset = _offset or self:getOffset(_target)

    local traits = _target:traits()
    if traits and traits.visibility and traits.visibility.bounds then
      local bounds = traits.visibility.bounds
      -- for some reason, _target:traits() fails in certain situations when called from self:getBoundingBox
      -- I think it has to do with a C++/Lua stack overflow/corruption issue
      -- when containsPoint is called from a C++ initiated callstack.
      ---[[ debug
      self.log:print(logger.VERBOSITY_LEVEL.SPAM, "target bounds = " .. self:convertPointToString(bounds[1]) .. ", " .. self:convertPointToString(bounds[3]))
      self.log:print(logger.VERBOSITY_LEVEL.SPAM, "point = " .. self:convertPointToString(_point))
      --]]
      if (_point.x >= (bounds[1].x + _offset.x)) and (_point.x <= (bounds[3].x + _offset.x)) then
        if(_point.y >= (bounds[1].y + _offset.y)) and (_point.y <= (bounds[3].y + _offset.y)) then
          return true
        end
      end
    end
    return false
  end -- local contains helper

  if target then
    local scrollable = self:getScrollableParent(target)
    if scrollable then
      ---[[ debug
      self.log:print(logger.VERBOSITY_LEVEL.SPAM, "target is descendant of a scrollable")
      --]]
      -- make sure the point is inside the scrollable, even if it may be inside the target
      -- this addresses the situation where the target may be occluded due to the scrollable offset when it is scrolled
      -- but the touch point may still be inside the occluded target
      if (false == contains(scrollable, point)) then
        return false
      end
    end -- if scrollable
    -- normal hit detection
    if (true == contains(target, point, offset)) then
      return true
    end
  end -- if target
  return false
end -- elementBoundsContainPoint

-- determines if a point  is contained in a rectangle defined by two given corners
--
-- @param upperLeft - the upper left corner of the rectangle, represented as an x, y pair
-- @param lowerRight - the lower right corner of the rectangle, represented as an x, y pair
-- @param point - the point represented as an x, y pair to test
-- @param offset - [OPTIONAL] offset to add to the values of the upper and lower corner parameters
--                 [NOTE] if first three parameters (upperLeft, lowerRight, point) are in screen-relative
--                        coordinates, you probably shouldn't pass an offset
function utilities:areaContainsPoint(upperLeft, lowerRight, point, offset)
  self.log:print(logger.VERBOSITY_LEVEL.SPAM, "utilities.areaContainsPoint")
  offset = offset or {x =0, y = 0}
  self.log:print(logger.VERBOSITY_LEVEL.SPAM, "test point = " .. self:convertPointToString(point))
  self.log:print(logger.VERBOSITY_LEVEL.SPAM, "area bounds= [" .. self:convertPointToString(upperLeft) .. ", " .. self:convertPointToString(lowerRight) .. "]")
  self.log:print(logger.VERBOSITY_LEVEL.SPAM, "offset = " .. self:convertPointToString(offset))
  if upperLeft and lowerRight and point then
    if ((upperLeft.x + offset.x) <= point.x)
    and ((upperLeft.y + offset.y) <= point.y)
    and ((lowerRight.x + offset.x) >  point.x)
    and ((lowerRight.y + offset.y) >  point.y)  then
      self.log:print(logger.VERBOSITY_LEVEL.SPAM, "point is contained within area")
      return true
    end
  end
    self.log:print(logger.VERBOSITY_LEVEL.SPAM, "point is NOT contained within area")
    return false
end -- areaContainsPoint

-- Determines if an element's ancestor is scrollable
--
-- @param element the element  for which to find  a scrollable parent
-- @return true if a scrollable parent is found, false otherwise
function utilities:hasScrollableParent(targetElement)
  if targetElement then
    local scrollable = utilities:getScrollableParent(targetElement)
    if scrollable then
      return true
    else
    return false
  end
  end -- if targetElement
  self.log:print(logger.VERBOSITY_LEVEL.WARNING, "hasScrollableParent: targetElement is nil")
  return true
end -- hasScrollableParent

-- Determines if the given element is a descendent of a specific element
-- walks up the tree from the descendent looking for the given ancestor element
--
-- @param descendent - the element with which to begin searching
-- @param ancestor - the element to search for
-- @return true if descendent belongs to a subtree of ancestor, false otherwise
function utilities:isDescendentOf(descendent, ancestor)
  if ancestor and descendent then
    local ancestorId = ancestor:id()
    local current = descendent:parent()
    while current do
      local currentId = current:id()
      if ancestorId == currentId then
        return true
      end
      current = current:parent()
    end -- while current do
  end
  return false
end -- isDescendentOf

-- determines if a dictionary contains a given key
--
-- @param dictionary - the dictionary (table) to search
-- @param lookup - the value to search for
-- @return true if lookup is found in the dictionary, false otherwise
function utilities:dictionaryContains(dictionary, lookup)
  if dictionary then
    for _, value  in pairs(dictionary) do
      if (value == lookup) then
        return true
      end
    end -- for key, _ in pairs(dictionary)
  end
  return false
end -- dictionaryContains

function utilities:isInRange(val, min, max)
  return (val >= min and val <= max)
end -- isInRange

-- @brief helper function which determines if a changeset list is empty
-- @note necessary because all changeset lists include at least one item,
--       but empty changeset list's sole items have an id of zero
-- @param list - one of created, updated or destroyed from a changeset object
-- @return true if the list is empty, false otherwise
function  utilities:isChangesetListEmpty(list)
  if not list then
    return true
  elseif (list[0] ~= nil) and (#list == 1) then
    -- list only contains element with ID 0
    return true
  else
    return false
  end
end -- isChangesetListEmpty

-- @brief determines if the contents of a window element can be spoken 
-- @return true if the element is a window and has no index or index = 0, false otherwise
function utilities:isVisibleWindow(window)
  local traits = window:traits()
  if traits and traits.window then
    if traits.window.index  and (traits.window.index   ~= 0) then
      -- if the window index is non-zero, the window contents should not be spoken
      self.log:printf(logger.EXTRA, "window %d with index %d is in the background.  returning false", window:id(), traits.window.index  )
      return false
    end
    -- allow windows  with index == 0 or without an index (such as child modals) to be spoken
    self.log:printf(logger.EXTRA, "window %d is speakable", window:id())
    return true
  end
  -- this is not a window
  self.log:printf(logger.WARN, "element %d is not a window", window:id())
  return false
end -- isVisibleWindow
-- @brief determines if an element is focused
-- @param  element - the element to inspect
-- @return true if the element has a  focusable trait set to true, false otherwise
function utilities:isElementFocused(element)
  if element  then
    local traits = element:traits()
    if traits and traits.focusable and traits.focusable.focused then
      return traits.focusable.focused
    end
  end
  return false
end -- isElementFocused

-- @brief determines if an element contains ssml text
-- @param element - the element to inspect 
-- @return true if the element has the ssml role and a non-empty description, false otherwise
function utilities:isSSML(element)
  if not element  or not element:traits() then
    self.log:print(logger.DBGWARN, "isSSML: element is nil or invalid, returning false")
    return false
  end

  local retVal = true
  local props = element:props()
  local id = utilities:idToString(element:id())
  if not props then
    self.log:printf(logger.SPAM, "isSSML: element %s does not contain props", id)
    retVal = false
  elseif not props.description then
    self.log:printf(logger.SPAM, "isSSML: element %s does not contain description property", id)
    retVal = false
  elseif ("" == props.description) then
    self.log:printf(logger.SPAM, "isSSML: description for element %s is empty", id)
    retVal = false
  elseif (props.description:match(self.SSML_TAG_MATCH_START) == nil) then
    self.log:printf(logger.SPAM, "isSSML: description for element %s does not begin with SSML speak tag", id)
    retVal = false
  end

  if not retVal then
    self.log:printf(logger.EXTRA, "isSSML: element %s is NOT SSML, returning false.", id)
    return false
  else
    self.log:printf(logger.EXTRA, "isSSML: element %s contains SSML, returning true.", id)
    return true
  end
end

-- @brief determines whether  an element or any of its descendants are not visible
-- @param element - the element whose ancestry to check
-- @param eldestAncestor[DEFAULT] - optional element where the ancestry search should terminate
-- @ return true if the element or any of its ancestors are transparent/hidden, false otherwise
function utilities:isSelfOrAncestryHidden(element, eldestAncestor)
  local traits = element:traits()
  if traits then
    if traits.hidden and traits.hidden.containerBehavior  then
      -- element is marked hidden
      self.log:printf(logger.EXTRA, "isSelfOrAncestryHidden: element %s  has hidden trait", utilities:idToString(currentElement:id()))
      return true
    end
  else
    self.log:printf(logger.DBGWARN, "isSelfOrAncestryHidden: element %s is invalid. aborting.", utilities:idToString(element:id()))
    return false
  end

  eldestAncestor = eldestAncestor or nil
  local currentElement = element
  while (currentElement ~= eldestAncestor) do
    traits = currentElement:traits()

    if traits then
      if traits.visibility and traits.visibility.alpha and (0 == traits.visibility.alpha) then
        -- currentElement is completely transparent
        self.log:printf(logger.EXTRA, "isSelfOrAncestryHidden: element %s  has alpha of zero", utilities:idToString(currentElement:id()))
        return true
      end
      if traits.hidden and traits.hidden.containerBehavior and
      (1 == traits.hidden.containerBehavior) then
        -- currentElement and its children are marked hidden
        self.log:printf(logger.EXTRA, "isSelfOrAncestryHidden: element %s  has hidden trait", utilities:idToString(currentElement:id()))
        return true
      end
    else
      -- if there are no traits then currentElement is invalid and we can't continue
      self.log:printf(logger.DBGWARN, "isSelfOrAncestryHidden: ancestor of element %s is invalid. aborting.", utilities:idToString(element:id()))
      return false
    end
    -- walk up to the next parent
    currentElement = currentElement:parent() 
  end
  -- if we run out of parents and get  here, none of the target's ancestry (or itself) is hidden
  self.log:printf(logger.EXTRA, "isSelfOrAncestryHidden: element %s and its ancestors are NOT hidden.", utilities:idToString(element:id()))
  return false
end -- isSelfOrAncestryHidden

-- @brief determines if the given element is a descendant of a foregrounded window
-- @param element - the node from which to begin searching
function utilities:belongsToForegroundWindow(element)
  local current = element
  local modal = false

  while current do
    local traits = current:traits()
    if traits and traits.window then
      if traits.window.index then
        if (0 == traits.window.index)then
          -- foreground windows are at index 0
          return true
        else 
          return false
        end
      end
      -- windows without an index property are most likely modal
      modal = true
    end
    current = current:parent()
  end -- while current
  -- if we rrun out of legitimate windows, return whether a potential modal was found
  return (false~= modal)
end

-- the following methods transform their input in some way

-- splits a string into pieces based on a given delimiter
--
-- @param input - the string to potentially split
-- @param seperator - the delimiter with which to explode the string
-- @return a dictionary containing zero or more values
function utilities:split(input, seperator)
  local output = {}
  if not seperator  then
    seperator = "%s" -- any whitespace
  end

  for part in string.gmatch(input, "([^" .. seperator .. "]+)") do
    table.insert(output, part)
  end
  return output
end -- split

-- comparator for determining higher z-order between two elements
--
-- @param e1 - first element whose z-order to compare
-- @param e2 - second element whose z-order to compare
-- @return true if the z-order of element 2 is less than the z-order of element 1, false otherwise
function utilities:sortZorder(e1, e2)
  local t1 = e1:traits()
  local t2 = e2:traits()
  if t1 and t1.visibility and t1.visibility.zOrder then
    if t2 and t2.visibility and t2.visibility.zOrder then
      return t1.visibility.zOrder < t2.visibility.zOrder
    else
      return true
    end
  end
  return false
end -- sortZOrder

-- comparator for sorting two elements by z-order and the index in the tree
--
-- @param c1 - first object containing an element whose z-order to compare
-- @param c2 - second object containing an element whose z-order to compare
-- @return true if:
-- 1. element 1 has a lower z-order than element 2
-- 2. element 1 and element 2 have the same z-order, and element 1 has a lower index than element 2
-- 3. element 1 and element 2 both don't a z-order, and element 1 has a lower index than element 2
-- 4. element 1 has a z-order, and element 2 doesn't have a z-order
-- Otherwise, return false.
function utilities:sortElementWithZorder(c1, c2)
  local e1 = c1.element
  local e2 = c2.element
  local t1 = e1:traits()
  local t2 = e2:traits()
  if t1 and t1.visibility and t1.visibility.zOrder then
    if t2 and t2.visibility and t2.visibility.zOrder then
      if t1.visibility.zOrder < t2.visibility.zOrder then
        return true
      elseif t1.visibility.zOrder == t2.visibility.zOrder then
        return c1.index < c2.index
      else
        return false
      end
    else
        return true
    end
  elseif t2 and t2.visibility and t2.visibility.zOrder then
    return false
  end
  return c1.index < c2.index
end

-- @brief merges a dictionary into a single string value
--
-- @param  dictionary - the dictionary on which to operate
-- @param delimiter - separator to insert between values
-- @return a string containing the dictionary values separated by the delimiter
function utilities:stringifyDictionary(dictionary, delimiter)
  local output = ""
  if dictionary then
    for _, value in pairs(dictionary) do
      output = output .. tostring(value) .. delimiter
    end
  end -- if dictionary
  return output
end -- stringifyDictionary

-- the following methods are used for debugging, like printing values, etc.

-- Debug function that prints the bounding box of a given element
--
-- Note: doesn't actually print, instead returns a printable string
-- @param targetElement - the element whose boundigng box to print
-- @return  A string with the format "(upperLeft.X, upperLeft.Y), (lowerRight.X, lowerRight.Y)"
function utilities:printBoundingBox(targetElement)
  local bounds = self:getBoundingBox(targetElement)
  local retVal = "(" ..bounds.upper.x .. ", " .. bounds.upper.y .. "), (" .. bounds.lower.x .. ", " .. bounds.lower.y .. ")"
  return retVal
end -- printBoundingBox

-- Converts a given x,y point to printable string
--
-- @param point - the point whose elements to return
--@return a printable string formatted as such: "(x,y)" where x and y are real values
function utilities:convertPointToString(point)
  if(point and point.x and point.y)  then
    return "(" .. point.x .. ", " .. point.y ..")"
  end
  return "nil"
end -- function convertPointToString

-- prints the key value pairs in a given dictionary
--
-- @param dict - the dictionary whose values to print
function utilities:printDictionary(dict)
  if dict and (type(dict) == "table")then
    for key, value in pairs(dict) do
      log_debug("[" .. tostring(key) .. "] = " .. tostring(value))
    end
  end
end -- printDictionary

-- @brief converts a UCC element ID to its decimal equivalent                                                                                                                                                   
-- @param UCC element ID represented as an unsigned int64                                                                                                                                                       
-- @return string formatted as publisherId.elementId, i.e. "01.57"                                                                                                                                              
function utilities:idToString(id) 
  return string.format("%02d.%d", 0x00000000FFFFFFFF & (id >> 32), (0x00000000FFFFFFFF & id))                                                                                                                   
end                                                                                                                                                                                                             

-- @brief converts a UCC element ID to its decimal equivalent and appends the original  ID                                                                                                                      
-- @return string formatted as publisherId.elementId (UCC element Id), i.e. "01.57(4294967353) "                                                                                                                
function utilities:idToStringEx(id)
  return string.format("%02d.%d(%d)", 0x00000000FFFFFFFF & (id >> 32), (0x00000000FFFFFFFF & id), id)                                                                                                           
end                                                                                                                                                                                                             

-- the following methods extend the math library to include common functions missing in our version of Lua

-- @brief standard clamping function
math.clamp = function(val, min, max)
  if (val < min) then
    return min
  elseif (val > max) then
    return max
  else
    return val
  end
end -- math.clamp

-- @clamping function which returns min when value > max, max when value < min 
-- @note used to implement circular lists/looping
math.reverseClamp = function(val, min, max)
  if (val < min) then
    return max
  elseif (val > max) then
    return min
  else
    return val
  end
end -- math.reverseClamp

function utilities:speakable(e)
  local props = e:props()
  if not props then
    return false
  end
  if props.description then
    return true
  end
  if props.text then
    for _, v in pairs(props.text) do
      for innerK, innerV in pairs(v) do
        return true;
      end
    end
  end
  return false
end

-- Determine whether the element is a redundant text element in the context of webview.
-- A redundant text element is defined as an element which has role "staticText" or "inlineTextBox"
-- and is the only child of its parent which has text.
function utilities:isRedundantText(e)
  local props = e:props()
  local sibling = e:nextSibling()
  local parent = e:parent()
  if props and props.role and (props.role == "staticText" or props.role == "inlineTextBox" or props.role == "genericContainer") and not sibling and parent and self:speakable(parent) then
    return true
  end
  return false
end

function utilities:isHidden(e)
  local traits = e:traits()
  if not traits then
    return self.HIDDEN.NO
  end
  if traits.hidden and traits.hidden.containerBehavior then
    if traits.hidden.containerBehavior == 0 then
      return self.HIDDEN.SELF
    elseif traits.hidden.containerBehavior == 1 then
      return self.HIDDEN.SELF_AND_DESCENDANTS
    end
  end
  return self.HIDDEN.NO
end

function utilities:isActionable(e)
  if not e then
    return false
  end
  local traits = e:traits()
  if not traits then
    return false
  end
  if traits.tappable or (TV_SUPPORT_ENABLED and traits.focusable) or traits.longPress or traits.checkable or traits.switchable or traits.adjustable then
    return true
  end
  local props = e:props()
  if props and props.actions then
    local actions = props.actions
    if #actions > 0 then
      for i,v in ipairs(actions) do
        if v.name == "longpress" or v.name == "activate" then
          return true
        end
      end
    end
  end
  return false
end

function utilities:isAnyChildActionable(element)
  local count = 0
  local e = element
  local firstChild = e:firstChild()
  if not firstChild then
    return self.ACTIONABLE_CHILDREN.NO
  else
    e = firstChild
    repeat
      if self:isActionable(e) then
        count = count + 1
        if count > 1 then
          return self.ACTIONABLE_CHILDREN.YES
        end
        local traits = e:traits()
        if not traits or (not traits.checkable and not traits.switchable) then
          return self.ACTIONABLE_CHILDREN.YES
        end
      end
      local firstChild = e:firstChild()
      if firstChild then
        e = firstChild
      else
        local sibling = nil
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
    until (not e or e == element)
  end
  if count == 1 then
    return self.ACTIONABLE_CHILDREN.SINGLE_REDUNDANT
  end
  return self.ACTIONABLE_CHILDREN.NO
end

function utilities:getNextElement(element, root, skipChildren)
  if not element or not root then
   return nil
  end
  local firstChild = nil
  local hidden = nil
  local sibling = nil
  repeat
    if not skipChildren then
      repeat
        firstChild = element:firstChild()
        if firstChild then
          hidden = self:isHidden(firstChild)
          element = firstChild
        end
      until not firstChild or hidden == self.HIDDEN.NO or hidden == self.HIDDEN.SELF_AND_DESCENDANTS
      if firstChild and hidden == self.HIDDEN.NO then
          return firstChild
      end
    end
    skipChildren = false
    while element and element ~= root do
      sibling = element:nextSibling()
      if not sibling then
        element = element:parent()
      else
        hidden = self:isHidden(sibling)
        if hidden == self.HIDDEN.NO then
          return sibling
        else
          element = sibling
          if hidden == self.HIDDEN.SELF then
            break
          end
        end
      end
    end
  until not element or element == root
  return nil
end

-- required  to import this file into other modules
return utilities
