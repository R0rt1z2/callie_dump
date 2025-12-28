-- Copyright (c) 2023-2025 Amazon.com, Inc. or its affiliates. All rights reserved.
--
-- AMAZON PROPRIETARY/CONFIDENTIAL
-- Settings manager module for tv devices
-- lua check warning configuration:
--     luacheck: no max line length (suppress line too long )
--     luacheck: globals cursor sound speech utilities (suppress 'setting nonstandard global variable' )
--luacheck: globals log_debug (suppress warnings for methods defined in C++)
--     luacheck: ignore unused self (suppress warning for unused implicit self parameter in class methods)
--      luacheck: ignore 611 612 613 614 (suppress various whitespace warnings)

require('utilities')

SettingsManager = {
  cursor = nil,
  index = 1 ,
  SPEECH_RATE_MIN = 25,
  SPEECH_RATE_MAX = 400,
  SPEECH_RATE_DEFAULT = 100,
  SPEECH_RATE_ADJUST_VALUE = 25,
  SPEECH_RATE_KEY = "speech_rate",
  SPEECH_VOLUME_MIN = 10,
  SPEECH_VOLUME_MAX = 100,
  SPEECH_VOLUME_DEFAULT = 60,
  SPEECH_VOLUME_ADJUST_VALUE = 10,
  SPEECH_VOLUME_KEY =  "speech_volume",
  SPEAK_CONTEXT_DEFAULT = true,
  SPEAK_CONTEXT_KEY = "verbosity_speakContext",
  SPEAK_ROLE_DEFAULT = true,
  SPEAK_ROLE_KEY = "verbosity_speakRole",
  SPEAK_USAGE_HINTS_DEFAULT = true,
  SPEAK_USAGE_HINTS_KEY = "verbosity_speakUsageHints",
  SPEAK_SCREEN_DESCRIPTION_DEFAULT = false,
  SPEAK_SCREEN_DESCRIPTION_KEY = "verbosity_speakScreenDescription",
  SPEAK_DESCRIBED_BY_DEFAULT = true,
  SPEAK_DESCRIBED_BY_KEY = "verbosity_speakDescribedBy",
  ORIENTATION_TEXT_KEY = "orientation_text",
  tutorialModeEnabled = false,
  -- the settings below have to be initialized to their default values in the init  method
  -- because a table can't reference its own members in its definition
  speechRate = nil,
  speechVolume = nil,
  speakContext = nil,
  speakRole = nil,
  speakUsageHints = nil,
  speakScreenDescription = nil,
  speakDescribedBy = nil,
  orientationText = {}
}
local TAG = "CasperL_SettingsManager"
local TUTORIAL_START_EVENT_NAME = "settings:tutorial_start"
local TUTORIAL_FINISH_EVENT_NAME = "settings:tutorial_finish"

function SettingsManager:init(cursor)
  self.cursor = cursor
  self.names = {"speech_rate", "speech_volume"}
  self.values = {SPEECH_RATE = 1, SPEECH_VOLUME = 2}
  -- initialize settings to their default values
  self.speechRate = self.SPEECH_RATE_DEFAULT
  self.speechVolume = self.SPEECH_VOLUME_DEFAULT
  self.speakContext = self.SPEAK_CONTEXT_DEFAULT 
  self.speakRole = self.SPEAK_ROLE_DEFAULT 
  self.speakUsageHints = self.SPEAK_USAGE_HINTS_DEFAULT
  self.speakScreenDescription = self.SPEAK_SCREEN_DESCRIPTION_DEFAULT 
  self.speakDescribedBy = self.SPEAK_DESCRIBED_BY_DEFAULT
  -- then call onRefreshSettings to load  actual values from storage
  self:onRefreshSettings()
end --  init

function SettingsManager:getSettingName(index)
  return self.names[index]
end -- getSettingName

function SettingsManager:incrementSpeechRate()
  if (self.speechRate == self.SPEECH_RATE_MAX) then
    sound:clunk()
  else
    self.speechRate = self.speechRate + self.SPEECH_RATE_ADJUST_VALUE 
    speech:setRate(self.speechRate / 100.0)
    settings:writeInt(self.SPEECH_RATE_KEY, self.speechRate)
  end
  speechManager:speak(
    string.format("%s, %s", tostring(SettingsManager.speechRate / 100.0), speech:localize("speech_rate")),
    speechManager.TYPE_SYSTEM)
end -- incrementSpeechRate

function SettingsManager:decrementSpeechRate()
  if (self.speechRate == self.SPEECH_RATE_MIN) then
    sound:clunk()
  else
    self.speechRate = self.speechRate -  self.SPEECH_RATE_ADJUST_VALUE 
    speech:setRate(self.speechRate / 100.0)
    settings:writeInt(self.SPEECH_RATE_KEY, self.speechRate)
  end
  speechManager:speak(
    string.format("%s, %s", (SettingsManager.speechRate / 100.0), speech:localize("speech_rate")),
    speechManager.TYPE_SYSTEM)
end -- decrementSpeechRate

function SettingsManager:incrementSpeechVolume()
  if (self.speechVolume < self.SPEECH_VOLUME_MAX) then
    self.speechVolume = self.speechVolume + self.SPEECH_VOLUME_ADJUST_VALUE 
    speech:setVolume(self.speechVolume / 100.0)
    settings:writeInt(self.SPEECH_VOLUME_KEY, self.speechVolume)
  else
    sound:clunk()
  end
  speechManager:speak(tostring(self.speechVolume), speechManager.TYPE_SYSTEM)
end -- incrementSpeechVolume

function SettingsManager:decrementSpeechVolume()
  if (self.speechVolume > self.SPEECH_VOLUME_MIN) then
    self.speechVolume = self.speechVolume - self.SPEECH_VOLUME_ADJUST_VALUE 
    speech:setVolume(self.speechVolume / 100.0)
    settings:writeInt(self.SPEECH_VOLUME_KEY, self.speechVolume)
  else
    sound:clunk()
  end

  speechManager:speak(tostring(self.speechVolume), speechManager.TYPE_SYSTEM)
end -- decrementSpeechVolume

function SettingsManager:isTutorialModeEnabled()
  return self.tutorialModeEnabled
end -- isTutorialModeEnabled

function SettingsManager:onRefreshSettings()
  self.speechRate = math.clamp(
    settings:readInt(self.SPEECH_RATE_KEY, self.speechRate),
    self.SPEECH_RATE_MIN, 
    self.SPEECH_RATE_MAX)
  speech:setRate(self.speechRate / 100.0)
  self.speechVolume = math.clamp(
    settings:readInt(self.SPEECH_VOLUME_KEY, self.speechVolume),
    self.SPEECH_VOLUME_MIN,
    self.SPEECH_VOLUME_MAX)
  speech:setVolume(self.speechVolume / 100.0)
  self.speakContext = settings:readBool(self.SPEAK_CONTEXT_KEY , self.speakContext )
  self.speakRole = settings:readBool(self.SPEAK_ROLE_KEY , self.speakRole )
  self.speakUsageHints = settings:readBool(self.SPEAK_USAGE_HINTS_KEY, self.speakUsageHints)
  self.speakScreenDescription = settings:readBool(self.SPEAK_SCREEN_DESCRIPTION_KEY , self.speakScreenDescription)
  self.speakDescribedBy = settings:readBool(self.SPEAK_DESCRIBED_BY_KEY, self.speakDescribedBy)
  -- orientation text hashes have to be parsed 
  local orientationText = settings:readString(SettingsManager.ORIENTATION_TEXT_KEY, "")
  if (orientationText ~= "") then
    local hashes = utilities:split(orientationText ,",")
    local shouldUpdate = false
    for _, stringHash in pairs(hashes) do
      local numericHash = tonumber(stringHash)
      if not utilities:dictionaryContains(self.orientationText, numericHash) then
        table.insert(self.orientationText, numericHash)
        shouldUpdate = true
      end
    end -- for _, stringHash in pairs(dictionary) 
    if (shouldUpdate == true) then
      -- write the updated value back to storage
      settings:writeString(self.ORIENTATION_TEXT_KEY, utilities:stringifyDictionary(self.orientationText, ",")) 
    end
  end -- if (orientationText ~= "") 

  return true
end -- onRefreshSettings
addEventBinding("settings:refresh", function() return SettingsManager:onRefreshSettings() end)

function SettingsManager:onWriteSettings()
  settings:writeInt(self.SPEECH_RATE_KEY, self.speechRate )
  settings:writeInt(self.SPEECH_VOLUME_KEY, self.speechVolume )
  settings:writeBool(self.SPEAK_CONTEXT_KEY, self.speakContext)
  settings:writeBool(self.SPEAK_ROLE_KEY, self.speakRole)
  settings:writeBool(self.SPEAK_USAGE_HINTS_KEY, self.speakUsageHints)
  settings:writeBool(self.SPEAK_SCREEN_DESCRIPTION_KEY, self.speakScreenDescription)
  settings:writeBool(self.SPEAK_DESCRIBED_BY_KEY, self.speakDescribedBy)
  settings:writeString(self.ORIENTATION_TEXT_KEY, utilities:stringifyDictionary(self.orientationText, ",")) 
  return true
end -- onWriteSettings
addEventBinding("settings:write", function() return SettingsManager:onWriteSettings() end)

function SettingsManager:onSettingUpdated(event)
  local key = event.data["key"] or ""
  local value = nil
  if (key == "") then
    log_error(TAG, "onSettingUpdated: key is empty")
  elseif (key == self.SPEECH_RATE_KEY) then
    value = settings:readInt(self.SPEECH_RATE_KEY, self.speechRate)
    if (value ~= self.speechRate) then
      self.speechRate  = math.clamp(value, self.SPEECH_RATE_MIN, self.SPEECH_RATE_MAX)
      speech:setRate(self.speechRate / 100.0)
    end
  elseif (key == self.SPEECH_VOLUME_KEY) then
    value = settings:readInt(self.SPEECH_VOLUME_KEY, self.speechVolume)
    if (value ~= self.speechVolume) then 
      self.speechVolume = math.clamp(value, self.SPEECH_VOLUME_MIN, self.SPEECH_VOLUME_MAX)
      speech:setVolume(self.speechVolume / 100.0)
    end
  elseif (key == self.SPEAK_CONTEXT_KEY ) then
    value = settings:readBool(self.SPEAK_CONTEXT_KEY, self.speakContext)
    if (value ~= self.speakContext) then
      self.speakContext = value
    end
  elseif (key == self.SPEAK_ROLE_KEY )then
    value = settings:readBool(self.SPEAK_ROLE_KEY , self.speakRole )
    if (value ~= self.speakRole) then 
      self.speakRole = value
    end
  elseif (key == self.SPEAK_USAGE_HINTS_KEY)then
    value = settings:readBool(self.SPEAK_USAGE_HINTS_KEY, self.speakUsageHints)
    if (value ~= self.speakUsageHints) then 
      self.speakUsageHints  = value
    end
  elseif (key == self.SPEAK_SCREEN_DESCRIPTION_KEY) then
    value = settings:readBool(self.SPEAK_SCREEN_DESCRIPTION_KEY, self.speakScreenDescription)
    if (value ~= self.speakScreenDescription) then 
      self.speakScreenDescription  = value
    end
  elseif (key == self.SPEAK_DESCRIBED_BY_KEY) then
    value = settings:readBool(self.SPEAK_DESCRIBED_BY_KEY, self.speakDescribedBy)
    if (value ~= self.speakDescribedBy) then
      self.speakDescribedBy  = value
    end
  end

  return true
end -- onSettingUpdated
addEventBinding("settings:setting_updated", function(event) return SettingsManager:onSettingUpdated(event) end)

function SettingsManager:onLoadDefaults()
  self.speechRate = self.SPEECH_RATE_DEFAULT
  speech:setRate(self.speechRate / 100.0)
  self.speechVolume = self.SPEECH_VOLUME_DEFAULT
  speech:setVolume(self.speechVolume / 100.0)
  self.speakContext = self.SPEAK_CONTEXT_DEFAULT
  self.speakRole = self.SPEAK_ROLE_DEFAULT
  self.speakUsageHints = self.SPEAK_USAGE_HINTS_DEFAULT
  self.speakScreenDescription = self.SPEAK_SCREEN_DESCRIPTION_DEFAULT
  self.speakDescribedBy = self.SPEAK_DESCRIBED_BY_DEFAULT

  return true
end
addEventBinding("settings:load_defaults", function() return SettingsManager:onLoadDefaults() end)

local function tutorialModeEnabled( )
  input:setTutorialMode(true)
  SettingsManager.tutorialModeEnabled = true
  return true
end -- tutorialModeEnabled
addEventBinding(TUTORIAL_START_EVENT_NAME , tutorialModeEnabled)

local function tutorialModeDisabled()
  input:setTutorialMode(false)
  SettingsManager.tutorialModeEnabled = false
  return true
end -- tutorialModeDisabled
addEventBinding(TUTORIAL_FINISH_EVENT_NAME , tutorialModeDisabled)

local function nextSetting()
  local index = math.reverseClamp(SettingsManager.index + 1, 1, #SettingsManager.names)
  speechManager:speak(SettingsManager:getSettingName(index), speechManager.TYPE_RES | speechManager.TYPE_SYSTEM)
  SettingsManager.index = index
  return true
end -- nextSetting
addEventBinding("input:button:chord:next_setting", nextSetting)

local function prevSetting()
  local index = math.reverseClamp(SettingsManager.index - 1, 1, #SettingsManager.names)
  speechManager:speak(SettingsManager:getSettingName(index), speechManager.TYPE_RES | speechManager.TYPE_SYSTEM)
  SettingsManager.index = index
  return true
end -- prevSetting
addEventBinding("input:button:chord:prev_setting", prevSetting)

local function incrementSetting()
  if(SettingsManager.index == SettingsManager.values.SPEECH_RATE) then
    SettingsManager:incrementSpeechRate()
  elseif(SettingsManager.index == SettingsManager.values.SPEECH_VOLUME) then
    SettingsManager:incrementSpeechVolume()
  end
  return true
end -- incrementSetting
addEventBinding("input:button:chord:inc_setting_value", incrementSetting)

local function decrementSetting()
  if(SettingsManager.index == SettingsManager.values.SPEECH_RATE) then
    SettingsManager:decrementSpeechRate()
  elseif(SettingsManager.index == SettingsManager.values.SPEECH_VOLUME) then
    SettingsManager:decrementSpeechVolume()
  end
  return true
end -- incrementSetting
addEventBinding("input:button:chord:dec_setting_value", decrementSetting)

--[[ @todo uncomment if check once PROJVEGA-176642 is unblocked by settings responder fix
local function onLocaleChanged(event)
  local locale = event.data["locale"] or ""
  if (settings:checkLocaleIsSupported(locale, true) == true) then
    settings:checkTutorial()
  end
end -- onLocaleChanged
addEventBinding("settings:locale_change", onLocaleChanged)
--]]

-- required to export this module
return SettingsManager
