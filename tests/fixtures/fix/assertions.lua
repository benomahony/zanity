local value = setmetatable({}, { __tostring = function()
  error("formatting a successful assertion must not run")
end })
local function pair()
  return true, "original value"
end

assert(value ~= nil)
local _, unchanged = assert(pair())
if unchanged ~= "original value" then error("assert must preserve results") end
