-- Copyright (c) 2022 - 2024 Amazon.com, Inc. or its affiliates. ALL RIGHTS RESERVED.
--
-- AMAZON PROPRIETARY/CONFIDENTIAL
-- logging module:
-- a more sophisticated alternative to the standard print debug logging facilities
--
-- lua check warning configuration:
--   suppress various 'line too long' warnings
--     luacheck: no max line length
--   suppress 'setting nonstandard global variable'
--     luacheck: globals logger log_debug log_error log_warning log_info
--   suppress warnings for unused parameter 'self'  This warning is generated for every class function defined with 'function class:funcName()'
--     luacheck: ignore unused self
--    suppress  line contains only whitespace, line contains trailing whitespace, trailing whitespace in string, trailing whitespace in comment  warnings, respectively
--luacheck: ignore 611 612 613 614

-- the basic logger object
logger = {
  -- verbosity levels
  VERBOSITY_LEVEL = {
      INVALID = -1
    ,  ALWAYS = 1 -- always prints
    , ERROR = 2 -- prints to log_error
    , WARNING = 3 -- prints to log_warn
    , INFO = 4 -- prints to log_info
    , DEBUGWARNING = 5  -- prints a warning to log_debug
    , DEBUG = 6 -- prints to log_debug
    , EXTRA = 7 -- prints extra debugging info to log_debug
    , SPAM = 8 -- prints copious extra info to log_debug
    , OFF = 9 -- suppresses output
  } -- VERBOSITY_LEVEL
}

__logging_id__ = 0 --luacheck: allow defined (the instance ID)

-- logging module constructor
--
-- @param moduleName - the text label to assign to this logger instance. Outputted with each log print Can be nil.
-- @return a logger instance
function logger:new(moduleName, logToFile)
  logToFile = logToFile or false -- default parameter
  __logging_id__ = __logging_id__ + 1
  _this = {} --luacheck: allow defined
  setmetatable(_this, self)
  self.__index = self -- no idea what this does, but other modules do it, so why not?
  _this._Verbosity = {} -- verbosity stack for this instance

  filePath = "/tmp/"
  if (moduleName and (type(moduleName) == "string")) then
    _this._ModuleName = moduleName
    filePath = filePath .. moduleName
  else
    _this._ModuleName = ""
    filePath = filePath .. "unnamed"
  end
  filePath = filePath .. "-" .. tostring(__logging_id__) .. ".txt"
  _this['id'] = __logging_id__

  --log a debug only file to disk, helpful for dropped journald traces
  if(logToFile == true) then
    _this.logFile = io.open(filePath, "w")
    --define a pseudo-destructor to close the log file at unload
    self.__gc = function(_this)
      print("logger: destructor")
      _this.logFile.close()
    end
  end -- if(logToFile == true)

  -- find out if there's a config file on disk
  verbosity = logger:readConfig(moduleName)
  if (verbosity > 0) then
    table.insert(_this._Verbosity, verbosity)
  else
    -- default verbosity to debug
    table.insert(_this._Verbosity, self.VERBOSITY_LEVEL.DEBUG)
  end
  -- aliases for frequently used verbosity levels
  self.ERROR= self.VERBOSITY_LEVEL.ERROR
  self.WARN = self.VERBOSITY_LEVEL.WARNING
  self.DBGWARN = self.VERBOSITY_LEVEL.DEBUGWARNING
  self.INFO =self.VERBOSITY_LEVEL.INFO
  self.DEBUG = self.VERBOSITY_LEVEL.DEBUG
  self.EXTRA = self.VERBOSITY_LEVEL.EXTRA
  self.SPAM = self.VERBOSITY_LEVEL.SPAM

  return _this
end -- new (logger "constructor")

-- gets the current verbosity level from the stack
--
-- @return the currently set logger.VERBOSITY_LEVEL value
function logger:getVerbosity()
  local count = #self._Verbosity -- gets the number of items in the stack
  return self._Verbosity[count] -- get the top of the stack
end -- getVerbosity

-- local helper which converts verbosity levels into strings
--
-- @param verbosity - the logger.VERBOSITY_LEVEL value to convert to string
-- @return the stringified verbosity level or an empty string if the provided verbosity parameter is invalid
local function convertVerbosityToString(verbosity)
  local output = ""
  -- ALWAYS verbosity doesn' shouldn't print a verbosity label
  if (logger.VERBOSITY_LEVEL.ERROR == verbosity) then
    output = "[ERROR]"
  elseif (logger.VERBOSITY_LEVEL.WARNING == verbosity) then
    output = "[WARN]"
  elseif (logger.VERBOSITY_LEVEL.DEBUG == verbosity) then
    output = "[DEBUG]"
  elseif (logger.VERBOSITY_LEVEL.INFO == verbosity) then
    output = "[INFO]"
  elseif (logger.VERBOSITY_LEVEL.DEBUGWARN== verbosity) then
    output = "[DBG_WARN]"
  elseif (logger.VERBOSITY_LEVEL.EXTRA== verbosity) then
    output = "[EXTRA]"
  elseif (logger.VERBOSITY_LEVEL.SPAM== verbosity) then
    output = "[SPAM]"
  end
  return output
end -- convertVerbosityToString

-- gets a logging function from C++ for use with print methods
-- precondition: verbosity is not nil
--
-- @param verbosity - the verbosity level for use in  selecting a logging method
-- @return a C++ bbound logging method
function logger:getPrinter(verbosity)
  -- default to using the debug log unless one of the more severe  verbosity levels is selected
  local retVal = log_debug
  if logger.VERBOSITY_LEVEL.ERROR == verbosity then
    retVal = log_error
  elseif logger.VERBOSITY_LEVEL.WARNING== verbosity then
    retVal = log_warning
  elseif logger.VERBOSITY_LEVEL.INFO== verbosity then
    retVal = log_info
  end
  return retVal
end -- getPrinter

-- prints a debug string if the given verbosity
-- is equal to or higher than the currently set verbosity priority level
--
-- @param verbosity - the verbosity level for this string
-- @param ... - a varargs list of parameters
function logger:print(verbosity, ...)
  if (type(verbosity) ~= "number") then
    return
  end
  -- only print if this string has high enough priority
  if (verbosity <= self:getVerbosity()) then
    local output = string.format(" %s ", convertVerbosityToString(verbosity) ) -- append the verbosity level
    -- loop over the varargs
    for i = 1, select('#', ...) do
      output = output .. tostring(select(i, ...)) -- stringify and append this arg to the output string
    end
    -- regular print the output string after processing all the args
    local printer = self:getPrinter(verbosity)
    printer(self._ModuleName , output)
    self:logToFileIfEnabled(output)
  end -- if (self:getVerbosity() <= verbosity)
end -- print

-- A C-style printf function that outputs formatted strings if the given verbosity
-- is equal to or higher than the currently set verbosity priority level
--
-- @param verbosity - the verbosity level for this string
-- @param format - the formatted string
-- @param ... - a varargs list of parameters
function logger:printf(verbosity, format, ...)
  if (type(verbosity) ~= "number") then
    return
  end
  -- only print if this string has high enough priority
  if (verbosity <= self:getVerbosity()) then
    -- add the verbosity level 
    local output = string.format(" %s ", convertVerbosityToString(verbosity)) 
    -- then add the formatted args
    output = output .. string.format(format, ...)
    -- print the output string after processing all the args
    local printer = self:getPrinter(verbosity)
    printer(self._ModuleName, output)
    self:logToFileIfEnabled(output)
  end -- if (self:getVerbosity() <= verbosity)
end -- printf

-- formats the output with a timestamp and writes to the log file if it is available
--
-- @param output - the output string to write to the log file
function logger:logToFileIfEnabled(output)
  if(self.logFile) then
    --output = os.date("%b %d %y %X ") .. "[" .. self._ModuleName .. "]" .. output .. "\n"
    output  = string.format("%s [%s] %s\n", os.date("%b %d %y %X "), self._ModuleName, output)
    self.logFile:write(output)
  end -- if self.logFile
end -- logToFileIfEnabled

-- pushes a new level onto the internal stack,
-- changing the verbosity filtering for the print function
--
-- Note: no-ops if the provided level is equivalent to the stack top
--
-- @param verbosity - the verbosity level to push
function logger:pushVerbosity(verbosity)
  if verbosity
    and (self:getVerbosity() ~= verbosity) -- don't do anything if the current verbosity is the same
    and ((self.VERBOSITY_LEVEL.ERROR == verbosity)
    or (self.VERBOSITY_LEVEL.WARNING == verbosity)
    or (self.VERBOSITY_LEVEL.DEBUG == verbosity)
    or (self.VERBOSITY_LEVEL.INFO == verbosity)
    or (self.VERBOSITY_LEVEL.DEBUGWARN == verbosity)
    or (self.VERBOSITY_LEVEL.EXTRA== verbosity)
    or (self.VERBOSITY_LEVEL.SPAM== verbosity)
    or (self.VERBOSITY_LEVEL.OFF== verbosity))
    -- can't push the ALWAYS level; it prints no matter what
  then
      table.insert(self._Verbosity, verbosity) -- push onto the front of the stack
    end
end -- pushVerbosity

-- pops the current verbosity off of the internal stack
--
-- Note: no-ops if only the default verbosity level is left on the stack
function logger:popVerbosity()
  local count = #self._Verbosity -- gets the number of items in the stack
  -- only pop if there is more than one item in the stack
  if(1 < count) then
    table.remove(self._Verbosity) -- remove from the top of the stack
  else
    -- special case where we ignore  the verbosity setting and print an error anyway
    print("[logger][ERROR] popVerbosity: can't pop verbosity - stack is empty.")
  end
end -- popVerbosity

-- @brief reads a logger configuration file from disk
-- @param moduleName - the name of this logger instance
-- @note config file is located at /data/a11y/casper_debug_logger.config, containing the following format
--       <module_name>=<verbosity_level>
--        e.g.:
--        cursor=7
--        utilities=5
--
--        this method has limited error checking and assumes the config file is formatted correctly
-- @return verbosity setting  for this module retrieved from the config if found, INVALID verbosity otherwise
function logger:readConfig(moduleName)
  moduleName = moduleName or ""
  local verbosity = self.VERBOSITY_LEVEL.INVALID
  if ((A11y_DEBUG == true) and (moduleName ~= "")) then
    local config = io.open("/data/a11y/casper_debug_logger.config", "r")
    if config then
      -- read  each line in the config file looking for moduleName
      local line = config:read("*line")
      while line  do
        if (line:sub(1) == "#") then
          -- ignore lines which begin with a comment
        else
          local result = string.find(line, moduleName)
          if result then
            -- if the module name was found, look for the equals sign
            local position = string.find(line, "=")
            -- verbosity level must immediately follow the equals sign
            local value = tonumber(string.sub(line, position + 1))
            if (type(value) == "number") then
              verbosity = value
            end
            break
          end 
        end
        line = config:read("*line")
      end -- while (line ~= "")
      config:close()
    end
  end -- if ((A11y_DEBUG == true) and (moduleName ~= ""))
  return verbosity
end -- readConfig

-- instantiate a global logger
logger.global= logger:new() -- don't include a module name

-- required to export this module
return logger
