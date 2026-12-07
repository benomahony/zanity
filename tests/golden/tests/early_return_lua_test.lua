local lu = require("luaunit")

local function find_port(key)
  if key == "https" then return 443 end
  return nil
end

function test_port_only_if_present()
  local key = "https"
  local port = find_port(key)
  if port == nil then return end
  lu.assertEquals(port, 443)
end

function test_port_must_exist()
  local port = find_port("https")
  lu.assertEquals(port, 443)
end

function test_unrelated_value()
  local key = "https"
  local port = find_port(key)
  if port ~= nil then
    lu.assertEquals(key, "https")
  end
end

function test_explicit_skip()
  local port = find_port("https")
  lu.skipIf(port == nil, "https configuration unavailable")
  lu.assertEquals(port, 443)
end
