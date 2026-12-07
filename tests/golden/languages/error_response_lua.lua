_G.require("resty.core")

local function handles(load)
  local ok, details = _G.pcall(load)
  if not ok then
    return _G.ngx.exit(_G.ngx.HTTP_OK)
  end
end

local function keeps_failure(load)
  local ok, details = _G.pcall(load)
  if not ok then
    return _G.ngx.exit(_G.ngx.HTTP_SERVICE_UNAVAILABLE)
  end
end
