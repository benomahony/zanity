local function custom_protocol(_G, run)
  local ok, original = _G.pcall(run)
  if not ok then
    _G.error("custom protocol")
  end
end
