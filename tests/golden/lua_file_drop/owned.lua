local function loses(path)
    io.open(path, "r")
end

local function managed(path)
    local input <close> = assert(io.open(path, "r"))
    return input:read("*l")
end

local function closes(path)
    local input = assert(io.open(path, "r"))
    input:close()
end

local function transfer(path)
    return io.open(path, "r")
end

return {loses, managed, closes, transfer}
