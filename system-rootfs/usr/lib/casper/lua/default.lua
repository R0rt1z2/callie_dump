-- Copyright 2021 - 2025 Amazon.com, Inc. or its affiliates. All rights reserved.
--
-- AMAZON PROPRIETARY/CONFIDENTIAL

-- lua check warning configuration:
--      luacheck: no max line length (suppress line too long)
--      luacheck: globals cursor dump prime speechManager utilities accessibility sound speech (suppress 'setting nonstandard global variable')
--      luacheck: globals addEventBinding (suppress 'accessing undefined global variable' for functions defined or bound in C++)
--     luacheck: ignore unused self (suppress warning for unused implicit self parameter in class methods)

-- tell Lua where to find Casper's lua files
package.path = casperLuaFilesLocation .. '/?.lua;' .. package.path

require ('AlexaEventObserver')
require('cursor')
require('InputHandler')
require('PresentationManager')
speechManager = require('SpeechManager')
require('SettingsManager')
require ('StateChangeEventObserver')
require('utf8')
utilities = require('utilities')
local cursor = cursor:new()
local presentationManager = PresentationManager:new()

editables = {}
local TAG = "CasperL_defaultContext"

-- Runs when context loads
function onLoad()
  if not cursor then
    log_fatal(TAG, "cursor is nil!")
    return
  elseif not speechManager then
    log_fatal(TAG, "speechManager is nil!")
    return
  elseif not presentationManager then
    log_fatal(TAG, "presentationManager is nil!")
    return
  end

  cursor:init()
  cursor.presentationManager = presentationManager
  InputHandler:init(cursor, presentationManager)
  SettingsManager:init(cursor)
  presentationManager:init()    
  AlexaEventObserver:addEventCallback(cursor)
  AlexaEventObserver:addEventCallback(speechManager)
  StateChangeEventObserver:addEventCallback(cursor)
end

-- called when the default context unloads, which is typically when Casper is disabled
function onUnload()
  if (system:isSuspended() == false) then
    --  this method needs to use speech functions directly to avoid an 
    -- unhandled speech event crash
    -- while Lua is shutting down
    speech:stop()
    speech:speakRes("voiceview_stop", 0)
  end
end -- onUnload

-- Action to run when Casper signs on
function signon(e)
  log_debug(TAG, "signOn: Event name is: " .. e.name)
  if (system:isSuspended() == true) then
    -- don't play startup message or chime
    return true
  end

  sound:startup()
  if TV_SUPPORT_ENABLED then
    if (settings:checkLocaleIsSupported(speech:getLocale(), false) == true) then
      speechManager:speak("voiceview_ready_no_tutorial", speechManager.TYPE_UNINTERRUPTABLE | speechManager.TYPE_RES)
      settings:checkTutorial()
    end
  else
    speechManager:speak("voiceview_ready", speechManager.TYPE_UNINTERRUPTABLE | speechManager.TYPE_RES)
  end

  return true
end
-- Bind casper:start event to signon function
addEventBinding("casper:start", signon)

function isHomeLauncherForeground()
  local e = accessibility:desktop()
  if not e then
    return false
  end
  e = e:firstChild()
  while e do
    local traits = e:traits()
    if traits and traits.publisherRoot and traits.publisherRoot.applicationName and
        traits.publisherRoot.applicationName == "com.amazon.homelauncher" then
      local window = e:firstChild()
      if window then
        local traits = window:traits()
        if traits and traits.window and traits.window.index and
            traits.window.index == 0 then
          return true
        end
      end
      return false
    end
    e = e:nextSibling()
  end
  return false
end

function limitedSupportCheck()
  if isHomeLauncherForeground() then
    speechManager:speak("limited_support_warning", speechManager.TYPE_SYSTEM | speechManager.TYPE_RES)
    spokeLimitedSupportWarning = true
    settings:writeBool("spokeLimitedSupportWarning", true)
    timer:remove(limitedSupportTimerName)
    limitedSupportTimerName = nil
  end
  limitedSupportCheckPending = false
  return true
end
addEventBinding("timer:expired:limited_support_warning:foreground_check", limitedSupportCheck)

function changeset(e)
  c = e.changeset

  if MULTIPANEL_HOME then
    if spokeLimitedSupportWarning == nil then
      spokeLimitedSupportWarning = settings:readBool("spokeLimitedSupportWarning", false)
    end
    if not spokeLimitedSupportWarning and not limitedSupportCheckPending then
      if not limitedSupportTimerName then
        limitedSupportTimerName = "limited_support_warning:foreground_check"
        timer:set(limitedSupportTimerName, 3000, false)
      else
        timer:reset(limitedSupportTimerName)
      end
      limitedSupportCheckPending = true
    end
  end

  -- Prepare utterances for tts pre-caching
  prepareSpeechCache(c.created, c.updated)

  -- let the cursor process the individual changeset lists
  cursor:processChangesetCreatedList(c.created)
  cursor:processChangesetUpdatedList(c.updated)
  cursor:processChangesetDestroyedList(c.destroyed)

  -- Speak the changed text in an edit field.
  -- Remove the edit field from the tracking list if itself or any ancestor is
  -- in the "destroyed" list of the changeset
  for id, parents in pairs(editables) do
    local t = c.updated[id]
    if t and t.props and t.props.old_text and t.props.text then
      for _, pId in ipairs(parents) do
        local elem = accessibility:requestElement(pId)
        if elem then
          local traits = elem:traits()
          if traits and traits.window and traits.window.index then
            if traits.window.index == 0 then
              local diff, sizeChange  = utilities:computeTextChunksDiff(t.props.old_text, t.props.text, true)
              if diff ~= "" then
                if TV_SUPPORT_ENABLED then
                  if (sizeChange > 0) then
                    -- play a click sound when the  editable text increases in size
                    sound:click()                              
                    goto continue2
                  elseif (sizeChange == 0) then 
                    -- don't do anything when the editable size stays the same
                    goto continue2
                  elseif (utf8.len(diff) ~= math.abs(sizeChange)) then
                    -- play a click sound when sizeChange  is negative  and the  diff  length and  sizeChange don't match
                    -- which indicates the editable default text was replaced with new text
                    sound:click()                              
                    goto continue2
                  end
                else -- if TV_SUPPORT_ENABLED 
                  speechManager:stop()
                end
                speechManager:speak(diff, speechManager.TYPE_STRING | speechManager.TYPE_UPDATE)
              end
              -- No need to process other editable
              goto continue2
            end
          end
        end
      end
    end
    -- if destroyed list has a element with id 0, which means the changeset doesn't have destroyed elements,
    -- don't process the editable
    if utilities:isChangesetListEmpty(c.destroyed) then
      goto continue1
    end
    t = c.destroyed[id]
    if t then
      editables[id] = nil
    else
      -- iterate the parents array from the end
      for i = #parents, 1, -1 do
        t = c.destroyed[parents[i]]
        if t then
          editables[id] = nil
          goto continue1
        end
      end
    end
    ::continue1::
  end
  ::continue2::

  -- If any created id is a descendant of cursor, speak the created element
  -- unless  a webViewRoot is focused
  if (true == cursor.isWebViewRoot) then
    log_debug(TAG, "not speaking created children of webView root")
  else
    local e = cursor.element
    if e and e ~= accessibility:desktop() then
      local skipChildren = false
      repeat
        e = utilities:getNextElement(e, cursor.element, skipChildren)
        if e then
          if c.created[e:id()] then
            presentationManager:setDirty(PresentationManager.DIRTY.LABEL, e:id())
            skipChildren = true
          else
            skipChildren = false
          end
        end
      until not e
    end
  end
  -- If any updated id is a descendant of cursor, speak...
  --   updated text (if any)
  --   updated checked/selected state (if any)
  -- Expect typically fewer descendants of cursor than updated items in a changeset,
  -- so walk cursor's subtree rather than whole updated list.
  -- Do not cache cursor's subtree as an element may newly be a descendant of the cursor.
  e = cursor.element
  -- Cursor focus will be reset to desktop when a window is up. Should not speak changeset in the new window
  if e == accessibility:desktop() then
    -- notify the cursor in case anything important was calculated above 
    goto PROCESS_COMPLETE
  end

  while e do
    local t = c.updated[e:id()]
    if t and t.props and t.props.text and t.props.old_text and (utilities:computeTextChunksDiff(t.props.old_text, t.props.text, true) ~= "") then
      presentationManager:setDirty(PresentationManager.DIRTY.LABEL, e:id())
    end

    if t and t.traits and t.traits.switchable and t.traits.switchable.on ~= nil then
      presentationManager:setDirty(PresentationManager.DIRTY.STATE)
    elseif t and t.traits and t.traits.checkable and t.traits.checkable.checked ~= nil then
      presentationManager:setDirty(PresentationManager.DIRTY.STATE)
    end
    if t and t.traits and t.traits.selectable and t.traits.selectable.selected ~= nil then
      presentationManager:setDirty(PresentationManager.DIRTY.STATE)
    end

    if t and t.traits and t.traits.value then
      presentationManager:setDirty(PresentationManager.DIRTY.VALUE)
    end

    local n = e:firstChild()
    if not n then
      if e == cursor.element then
        goto PROCESS_COMPLETE
      end
      while (e and not n) do
        n = e:nextSibling()
        if not n then
          e = e:parent()
          if e == cursor.element then
            goto PROCESS_COMPLETE
          end
        end
      end
    end
    e = n
  end
  ::PROCESS_COMPLETE::
  -- notify the cursor that changeset processing is finished
  cursor:onChangesetProcessComplete()
  -- then notify presentation manager
  presentationManager:processComplete()
  return true
end
addEventBinding("accessibility:changeset", changeset)


-- Pre-cache utterances from created,updated tables in changeset
function prepareSpeechCache(created, updated)
  local utterances = {}
  local res = {}
  res["no_text"] = true
  prepare(created, utterances, res)
  prepare(updated, utterances, res)
  if not TV_SUPPORT_ENABLED then
    speechManager:prepare(utterances)
    speechManager:prepareRes(res)
  end
end

-- Helper method for pre-caching
function prepare(tbl, utterances, res)
  for key,_ in pairs(tbl) do
    local t = tbl[key]
    if t and t.props then
      local props = t.props
      local traits = t.traits
      if props.description then
        if props.description ~= "" then
          utterances[props.description] = true;
        end
      else
        if props.text then
          local text = ""
          for _, v in pairs(props.text) do
            local tt = v["text"]
            if tt and tt ~= "" then
              text = (text == "") and tt or (text .. " " .. tt)
            end
          end
          if text ~= "" then
            utterances[text] = true;
          end
        end
      end
      -- special case for switches
      if t and (props and props.role and props.role == "switch")  then
        if traits and traits.checkable and traits.checkable.checked ~= nil then
          if traits.checkable.checked then
            res["selected"] = true
          else
            res["not_selected"] = true
          end
        elseif traits and traits.switchable and traits.switchable.on~= nil then
          if traits.switchable.on then
            res["selected"] = true
          else
            res["not_selected"] = true
          end
        end
      end
      -- end special case for switches      
      if t and traits and traits.checkable and traits.checkable.checked ~= nil then
        if traits.checkable.checked then
          res["checked"] = true
        else
          res["not_checked"] = true
        end
      end
      if t and traits and traits.selectable and traits.selectable.selected ~= nil then
        if traits.selectable.selected then
          res["selected"] = true
        else
          res["not_selected"] = true
        end
      end
      if t and traits then
        if traits.visibility and traits.visibility.zOrder then
          cursor.zOrderUpdated = true
        end
        if traits.window then
          cursor.windowUpdated = true
        end
        if traits.editable then
          res["edit"] = true
          -- piggyback pre-caching process to track the created editable in the changeset and its ancestors
          if editables[key] == nil then
            local elem = accessibility:requestElement(key)
            if elem then
              local parent = elem:parent()
              local parents = {}
              while parent do
                table.insert(parents, parent:id())
                parent = parent:parent()
              end
              editables[key] = parents
            end
          end
        elseif traits.tappable then
          if props and isTappableRole(props.role) then
            res[props.role] = true
          end
        elseif traits.checkable then
          if props and isCheckableRole(props.role) then
            res[props.role] = true
          end
        end
      end
    end
  end
end

function computeTextDiff(oldText, newText)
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
  if ot ~= nt then
    diff = nt
  end
  return diff
end
