local lu = require("luaunit")

local function find_port(key)
  if key == "https" then return 443 end
  return nil
end

function test_port_check_is_discarded()
  coroutine.create(function()
    lu.assertEquals(find_port("https"), 443)
  end)
end

function test_wrapped_port_check_is_discarded()
  coroutine.wrap(function()
    lu.assertEquals(find_port("https"), 443)
  end)
end

function test_port_check_runs_when_resumed()
  local thread = coroutine.create(function()
    lu.assertEquals(find_port("https"), 443)
  end)
  local ran, err = coroutine.resume(thread)
  lu.assertTrue(ran, err)
end

function test_wrapped_check_runs_when_called()
  local check_port = coroutine.wrap(function()
    lu.assertEquals(find_port("https"), 443)
  end)
  check_port()
end

function test_wrapped_check_runs_when_called_immediately()
  coroutine.wrap(function()
    lu.assertEquals(find_port("https"), 443)
  end)()
end

function test_local_coroutine_calls_its_work()
  local coroutine = { create = function(run) run() end }
  coroutine.create(function()
    lu.assertEquals(find_port("https"), 443)
  end)
end

function test_injected_coroutine_calls_its_work(coroutine)
  coroutine.wrap(function()
    lu.assertEquals(find_port("https"), 443)
  end)
end
