local seen = {}
local snapshot = {1}
local shadowed = {}
local immutable = 42

local function remember(key, value) seen[key] = value end
local function queue(value) table.insert(seen, value) end
local function unwanted(shadowed) shadowed[1] = 2 end
local function alsoLocal() local shadowed = {}; table.insert(shadowed, 1) end
local function read() return snapshot[1] + immutable end
