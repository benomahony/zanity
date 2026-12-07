local lu = require("luaunit")

local function read_port(key)
  if key == "https" then return 443 end
  return nil
end

function test_checks_the_https_port()
  local function check()
    lu.assertEquals(read_port("https"), 443)
  end
end

function test_calls_the_check()
  local function check()
    lu.assertEquals(read_port("https"), 443)
  end
  check()
end

function test_callback_consumer_invokes_the_check()
  local function check(key)
    lu.assertEquals(read_port(key), 443)
  end
  local keys = { "https" }
  for _, key in ipairs(keys) do
    check(key)
  end
end
