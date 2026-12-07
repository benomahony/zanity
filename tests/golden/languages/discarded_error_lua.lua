local function explicit_discard(file)
  _G.io.close(file)
end

local function checked(file)
  if not _G.io.close(file) then
    error("close failed")
  end
end

local function propagate(file)
  return _G.io.close(file)
end
