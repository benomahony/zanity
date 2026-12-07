local function empty()
    local ok, result = _G.pcall(load)
    if not ok then
        return {} -- expect empty
    end
    return result
end
local function fabricated()
    local ok, result = _G.pcall(load)
    if not ok then
        return { 2 } -- expect fabricated
    end
    return result
end
local function mixed(cached)
    local ok, result = _G.pcall(load)
    if not ok then
        return { cached, 2 }
    end
    return result
end
