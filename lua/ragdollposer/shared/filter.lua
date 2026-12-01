--- [SERVER AND CLIENT]
---
---Disallow some entities from being selected
---@class RagdollPoser.Filter
local MGR = {}

function MGR:Check(entity)
    -- TODO: Maybe other addons should choose to filter themselves
    -- Only available in SMH Beta
    local isSMHGhost = entity:GetNW2Bool("SMHGhost", false)
    local isFiltered = entity:GetNW2Bool("RagdollPoserFiltered", false)
    return not isSMHGhost and not isFiltered
end

RagdollPoser.Filter = MGR
