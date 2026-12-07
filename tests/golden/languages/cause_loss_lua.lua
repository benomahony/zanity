local function loses_cause(run)
  local ok, original = _G.pcall(run)
  if not ok then
    _G.error("could not run")
  end
end

local function preserves_cause(run)
  local ok, original = _G.pcall(run)
  if not ok then
    _G.error(original)
  end
end

local function unrelated_status(run, ready)
  local ok, original = _G.pcall(run)
  if not ready then
    _G.error("not ready")
  end
end
