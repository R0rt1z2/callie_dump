-- Copyright (c) 2023 - 2025 Amazon.com, Inc. or its affiliates. All rights reserved.
--
-- AMAZON PROPRIETARY/CONFIDENTIAL
-- contains definitions for handling input events  from the FTV remote
-- lua check warning configuration:
--     luacheck: no max line length (suppress line too long )
--     luacheck: globals cursor speech (suppress 'setting nonstandard global variable' )
--luacheck: globals log_debug (suppress warnings for methods defined in C++)
--     luacheck: ignore unused self (suppress warning for unused implicit self parameter in class methods)
--      luacheck: ignore 611 612 613 614 (suppress various whitespace warnings)
require ('KeyCodes')

InputHandler = {
    cursor = nil,
  presentationManager = nil
}

-- @brief assigns a cursor instance to this object on which to invoke actions
function InputHandler:init(cursor, presentationManager)
  self.cursor = cursor
  self.presentationManager = presentationManager
end -- setCursorInstance

function stopSpeech(e)
  speechManager:stop(speechManager.STOP_USER_ACTION)
  InputHandler.presentationManager:stop()
  return true
end
addEventBinding("input:button:chord:stop_speech", stopSpeech)

function InputHandler:onKeyPress(event)
  local code = event.data["code"] or 0
  local shouldStopSpeech = true
  if (KeyCodes.VOICE_SEARCH ~= code) then
    speechManager.alexaActive  = false
  end
  if (KeyCodes.REWIND == code) then
    self.presentationManager:previous()
    shouldStopSpeech = false
  elseif (KeyCodes.FAST_FORWARD == code) then
    self.presentationManager:next()
    shouldStopSpeech = false
  elseif (KeyCodes.VOLUME_UP == code) then
    shouldStopSpeech = false
  elseif (KeyCodes.VOLUME_DOWN == code) then
    shouldStopSpeech = false
  elseif (KeyCodes.MUTE == code) then
    shouldStopSpeech = false
  elseif (KeyCodes.PLAY == code) then
    -- play button is handled by input:button:chord:stop_speech event
    shouldStopSpeech = false
  elseif (KeyCodes.DEBUG_CLICK== code) then
    -- only used for UI pattern tests
    self.cursor:click()
  end

  if shouldStopSpeech then
    stopSpeech()
  end
  
  return true
end -- onKeyPress
addEventBinding("input:button:key_pressed", function(event ) return InputHandler:onKeyPress(event) end)

function autoRead()
  InputHandler.presentationManager:autoRead(InputHandler.cursor)
  return true
end -- function autoRead
addEventBinding("input:button:chord:auto_read", autoRead)

-- required to export this module
return InputHandler
