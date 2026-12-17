---[CLIENT]
---
---File related operations, input and output
---
---@class RagdollPoser.File
local MGR = {}

---@enum ConstraintLoadType
MGR.ConstraintLoadType = {
    Replace = 0,
    Append = 1,
    Prepend = 2,
}

---@enum ConstraintLoadError
MGR.ConstraintLoadError = {
    ReadError = 1,
    DeserializeError = 2,
    InvalidError = 3,
}

---@enum ConstraintSaveError
MGR.ConstraintSaveError = {
    EmptyError = 1,
    SerializeError = 2,
    SaveFailedError = 3,
}

---@enum GenericLoadError
MGR.GenericLoadError = {
    ReadError = 1,
    DeserializeError = 2,
    InvalidError = 3,
}

---@enum GenericSaveError
MGR.GenericSaveError = {
    EmptyError = 1,
    SerializeError = 2,
    SaveFailedError = 3,
}

MGR.Notifications = {
    SaveSuccess = 0,
    LoadSuccess = 1,
    ConstraintSaveSuccess = 2,
    ConstraintLoadSuccess = 3,
}

MGR.ConstraintTypeLoad = table.Flip(MGR.ConstraintLoadType)
---@param constraints NetworkedConstraint[]
local function getConstraintBatch(constraints)
    ---@type ConstraintBatch[]
    local batch = {}
    for i, constraint in ipairs(constraints) do
        batch[i] = {
            type = constraint.Type,
            state = constraint.State,
            name = constraint.Name
        }
    end
    return batch
end

---@type table<ConstraintLoadType, fun(entity: Entity, constraints: NetworkedConstraint[], targetSelected: boolean)>
MGR.ConstraintLoadTypeFunctions = {
    [MGR.ConstraintLoadType.Replace] = function(entity, constraints, targetSelected)
        return pcall(RagdollPoser.Constraints.SetEntityConstraints, RagdollPoser.Constraints, entity, constraints)
    end,
    [MGR.ConstraintLoadType.Append] = function(entity, constraints, targetSelected)
        local batch = getConstraintBatch(constraints)
        return pcall(RagdollPoser.Constraints.PushBatch, RagdollPoser.Constraints, entity, batch)
    end,
    [MGR.ConstraintLoadType.Prepend] = function(entity, constraints, targetSelected)
        local batch = getConstraintBatch(constraints)
        return pcall(RagdollPoser.Constraints.PushBatch, RagdollPoser.Constraints, entity, batch, 1)
    end,
}

---@param selected Entity Entity to load constraints
---@param path string Constraint path to open
---@param loadType ConstraintLoadType How to load constraints
---@param targetSelected boolean Whether to have selected stuff work
---@param loadCallback function Callback for deferred requests
function MGR:LoadConstraintPreset(selected, path, loadType, targetSelected, loadCallback)
    RagdollPoser.Log("Load constraint preset ", path, " with type ", self.ConstraintTypeLoad[loadType],
        ". Target selected: ",
        targetSelected)

    local constraintString = file.Read(path, "DATA")
    if not constraintString then return false, self.ConstraintLoadError.ReadError end

    local constraints = util.JSONToTable(constraintString)
    if not constraints then return false, self.ConstraintLoadError.DeserializeError end

    local loadFunc = self.ConstraintLoadTypeFunctions[loadType]

    if loadFunc then
        local function doLoad()
            local success, err = loadFunc(selected, constraints, targetSelected)
            loadCallback(success, err)
        end

        local existing = RagdollPoser.Constraints:GetConstraintStack(selected)
        if loadType == MGR.ConstraintLoadType.Replace and existing[1] then
            Derma_Query("#tool.ragdollposer.constraint.load.warning", "#tool.ragdollposer.warning",
                "#tool.ragdollposer.load", doLoad,
                "#tool.ragdollposer.cancel")
        else
            doLoad()
        end
        return true, self.Notifications.ConstraintLoadSuccess
    else
        return false, self.ConstraintLoadError.InvalidError
    end
end

---@param constraints Constraint[]
---@param path string Constraint path to save
function MGR:SaveConstraintPreset(constraints, path)
    RagdollPoser.Log("Save constraint preset ", path)

    if not constraints[1] then
        -- Don't save empty constraint presets
        return false, self.ConstraintSaveError.EmptyError
    end

    ---@type NetworkedConstraint[]
    local serialized = {}
    for i, constraint in ipairs(constraints) do
        local s = constraint:Serialize(true)
        s._id = nil
        serialized[i] = s
    end

    local json = util.TableToJSON(serialized, true)
    local code = MGR.Notifications.ConstraintSaveSuccess
    local saveOperation = false
    if json then
        saveOperation = file.Write(path, json)
        if not saveOperation then
            code = self.ConstraintSaveError.SaveFailedError
        end
    end

    return saveOperation, code
end

---@param path string Subtitle path to open
function MGR:LoadCustomSubtitles(path)
    MsgN("Load subtitles ", path)
end

function MGR:LoadTheme(themeName)
    local themeFile = file.Read("ragdollposer/themes/" .. themeName .. ".txt", "DATA")
    if not themeFile then
        return false, MGR.GenericLoadError.ReadError
    end
    ---@type Theme
    local themeData = util.JSONToTable(themeFile)
    if not themeData then
        return false, MGR.GenericLoadError.DeserializeError
    end
    if not themeData.gizmo or not themeData.constraints or not themeData.entity then
        return false, MGR.GenericLoadError.InvalidError
    end
    return themeData, MGR.Notifications.LoadSuccess
end

---@param themeName string
---@param themeData Theme
function MGR:SaveTheme(themeName, themeData)
    if not themeData.constraints or not themeData.entity or not themeData.gizmo then
        return false, self.GenericSaveError.EmptyError
    end
    local themeStr = util.TableToJSON(themeData, true)
    if not themeStr then return false, self.GenericSaveError.SerializeError end
    local result = file.Write("ragdollposer/themes/" .. themeName .. ".txt", themeStr)
    if not result then
        return false, self.GenericSaveError.SaveFailedError
    end
    return true, MGR.Notifications.SaveSuccess
end

function MGR:GetThemes()
    local files = file.Find("ragdollposer/themes/*.txt", "DATA")
    for i, f in ipairs(files) do
        files[i] = string.Replace(f, ".txt", "")
    end
    return files
end

function MGR:LoadSubtitles(subtitleName)
    local subtitleFile = file.Read("ragdollposer/subtitles/" .. subtitleName .. ".txt", "DATA")
    if not subtitleFile then
        return false, MGR.GenericLoadError.ReadError
    end
    local subtitles = util.JSONToTable(subtitleFile)
    if not subtitles then
        return false, MGR.GenericLoadError.DeserializeError
    end
    if not subtitles[1] then
        return false, MGR.GenericLoadError.InvalidError
    end
    return subtitles, self.Notifications.LoadSuccess
end

---@param subtitleName string
---@param subtitleData string[]
function MGR:SaveSubtitles(subtitleName, subtitleData)
    if not subtitleData[1] then
        return false, self.GenericSaveError.EmptyError
    end
    local subtitleStr = util.TableToJSON(subtitleData, true)
    if not subtitleStr then return false, self.GenericSaveError.SerializeError end
    local result = file.Write("ragdollposer/subtitles/" .. subtitleName .. ".txt", subtitleStr)
    if not result then
        return false, self.GenericSaveError.SaveFailedError
    end
    return true, self.Notifications.SaveSuccess
end

function MGR:GetSubtitles()
    local files = file.Find("ragdollposer/subtitles/*.txt", "DATA")
    for i, f in ipairs(files) do
        files[i] = string.Replace(f, ".txt", "")
    end
    return files
end

local function initializeDirectories()
    if not file.IsDir("ragdollposer", "DATA") then
        file.CreateDir("ragdollposer")
    end

    if not file.IsDir("ragdollposer/constraints", "DATA") then
        file.CreateDir("ragdollposer/constraints")
    end

    if not file.IsDir("ragdollposer/subtitles", "DATA") then
        file.CreateDir("ragdollposer/subtitles")
    end

    if not file.IsDir("ragdollposer/themes", "DATA") then
        file.CreateDir("ragdollposer/themes")
    end
end

---@param override boolean?
local function storeConstraintDefaults(override)
    local dataStatic = "data_static/ragdollposer/constraints/"
    local data = "ragdollposer/constraints/"
    local files = {
        "default_ik_hl2.txt",
        "default_ik_tf2.txt"
    }

    for _, f in ipairs(files) do
        local path = dataStatic .. f
        local newPath = data .. f
        if not file.Exists(newPath, "DATA") or override then
            file.Write(newPath, file.Read(path, "GAME"))
        end
    end
end

function MGR:Initialize()
    initializeDirectories()
    storeConstraintDefaults()
end

concommand.Add("ragdollposer_refresh_constraint_defaults", function()
    storeConstraintDefaults(true)
end, nil, "Restore constraints shipped with Ragdoll Poser (prefixed with default_ik)")

RagdollPoser.File = MGR

MGR:Initialize()
