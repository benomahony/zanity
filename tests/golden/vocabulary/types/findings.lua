local Finding = {}
local Store = { rows = 0 }

local function sort_findings(found)
  return setmetatable(found, Finding)
end

local function count_findings(found)
  return #found + Store.rows
end

local function drop_finding()
  return nil
end

return { sort_findings = sort_findings, count_findings = count_findings, drop_finding = drop_finding }
