--- [SERVER]
---
---This creates history entries for the player to undo or redo their
---progress.
---@class RagdollPoser.History
local MGR = RagdollPoser.History or {}

---@class PoseEntry
---@field name string store name. in case we changed physics models or bones. only useful if we're saving undo state in dupe
---@field pos Vector
---@field ang Angle
---@field motion boolean

---@class BonePoseEntry: PoseEntry
---@field scale Vector

---@class HistoryPoseEntry
---@field bones BonePoseEntry[]
---@field phys PoseEntry[]
---@field locals PoseEntry

---@class HistorySubEntry
---@field entity Entity
---@field pose HistoryPoseEntry

---@class HistoryEntry
---@field entries HistorySubEntry[]
---@field type HistoryEntryType

local historyMax = CreateConVar("ragdollposer_history_max", 15, { FCVAR_ARCHIVE, FCVAR_NOTIFY, FCVAR_PROTECTED },
    "How many undo/redo entries to store", 1, 256)

---@type table<Player, HistoryEntry[]>
MGR._undos = MGR._undos or {}
---@type table<Player, HistoryEntry[]>
MGR._redos = MGR._redos or {}

MGR.DuplicatorKey = "RagdollPoser_Undo"

---@enum HistoryEntryType
MGR.EntryType = {
    Invalid = 0,
    InternalPose = 1,
    ExternalPose = 2,
}

---@return HistoryEntry
function MGR:Start(ply)
    local undoStore = self._undos[ply]
    if not undoStore then
        undoStore = {}
        self._undos[ply] = undoStore
    end

    local redoStore = self._redos[ply]
    if not redoStore then
        redoStore = {}
        self._redos[ply] = redoStore
    end

    return {
        type = self.EntryType.Invalid,
        entries = {},
    }
end

local function saveLocals(entity, locals)
    locals = {
        pos = entity:GetLocalPos(),
        ang = entity:GetLocalAngles(),
    }
end

local function saveBones(entity, bones)
    for i = 0, entity:GetBoneCount() - 1 do
        bones[i] = {
            name = entity:GetBoneName(i),
            pos = entity:GetManipulateBonePosition(i),
            ang = entity:GetManipulateBoneAngles(i),
            scale = entity:GetManipulateBoneScale(i),
            motion = false,
        }
    end
end

local function savePhysics(entity, physics)
    for i = 0, entity:GetPhysicsObjectCount() - 1 do
        local name = entity:GetBoneName(entity:TranslatePhysBoneToBone(i))
        local po = entity:GetPhysicsObjectNum(i)
        if IsValid(po) then
            physics[i] = {
                name = name,
                pos = po:GetPos(),
                ang = po:GetAngles(),
                motion = po:IsMotionEnabled(),
            }
        end
    end
end

---@param entity Entity
---@param locals PoseEntry
local function loadLocals(entity, locals)
    entity:SetLocalPos(locals.pos)
    entity:SetLocalAngles(locals.ang)
end

---@param entity Entity
---@param bones BonePoseEntry[]
local function loadBones(entity, bones)
    for index, entry in pairs(bones) do
        local bone = entity:LookupBone(entry.name)
        index = bone or index
        entity:ManipulateBonePosition(index, entry.pos)
        entity:ManipulateBoneAngles(index, entry.ang)
        entity:ManipulateBoneScale(index, entry.scale)
    end
end

---@param entity Entity
---@param physics PoseEntry[]
local function loadPhysics(entity, physics)
    for i = 0, entity:GetPhysicsObjectCount() - 1 do
        local entry = physics[i]
        local bone = entity:LookupBone(entry.name)
        if bone then
            local phys = RagdollPoser.Helpers.BoneToPhysBone(entity, bone)
            if phys >= 0 then
                po = entity:GetPhysicsObjectNum(phys)
            end
        else
            po = entity:GetPhysicsObjectNum(i)
        end
        if IsValid(po) then
            po:SetPos(entry.pos)
            po:SetAngles(entry.ang)
            po:Wake()
            po:EnableMotion(entry.motion)
        end
    end
end

---@param entity Entity
---@param entry HistoryEntry
function MGR:AddEntry(entity, entry)
    ---@type HistorySubEntry
    local subentry = {
        entity = entity,
        pose = {
            bones = {},
            phys = {},
            locals = {
                name = "",
                pos = vector_origin,
                ang = angle_zero,
                motion = false
            }
        },
    }

    savePhysics(entity, subentry.pose.phys)
    saveBones(entity, subentry.pose.bones)
    saveLocals(entity, subentry.pose.locals)

    entry.entries[#entry.entries + 1] = subentry
end

function MGR:SeekEntry(ply, pos)
end

---@param ply Player
---@param entry HistoryEntry
---@param type HistoryEntryType
---@param clearRedos boolean? Clear only if we are making a permanent change in history
function MGR:EndUndo(ply, entry, type, clearRedos)
    local undoStore = self._undos[ply]
    if not undoStore then
        undoStore = {}
        self._undos[ply] = undoStore
    end

    local count = #undoStore + 1
    entry.type = type
    undoStore[count] = entry
    if count > historyMax:GetInt() then
        table.remove(undoStore, 1)
    end

    if clearRedos then
        self._redos[ply] = {}
    end
end

---@param ply Player
---@param entry HistoryEntry
---@param type HistoryEntryType
function MGR:EndRedo(ply, entry, type)
    local redoStore = self._redos[ply]
    if not redoStore then
        redoStore = {}
        self._redos[ply] = redoStore
    end

    local count = #redoStore + 1
    entry.type = type
    redoStore[count] = entry
    if count > historyMax:GetInt() then
        table.remove(redoStore, 1)
    end
end

local holsterStore = {}

---Prep to store an undo entry for the player.
---This is in case they decide to pose the entity with
---external tools
---@param ply Player
---@param data PlayerData
function MGR:Holster(ply, data)
    local entity = data.SelectedEntity
    if IsValid(entity) then
        local entry = self:Start(ply)
        local entities, constrainedEntities = RagdollPoser.Data.GetConstrainedEntities(entity)
        for _, e in ipairs(entities) do
            self:AddEntry(e, entry)
        end
        holsterStore[ply] = entry
    end
end

---Capture external poses from the physgun, finger poser or other
---posing tools into an undo entry.
---@param ply Player
---@param data PlayerData
function MGR:Deploy(ply, data)
    local entity = data.SelectedEntity
    if IsValid(entity) then
        local previousData = holsterStore[ply]
        if not previousData then return end

        local entities, constrainedEntities = RagdollPoser.Data.GetConstrainedEntities(entity)
        local differs = false
        -- Helps with debugging
        local differType = -1

        -- FIXME: Not a big fan of how the differ breaks are situated here
        -- If I needed to expand this at some point (e.g. another posing tool)
        for _, subentry in ipairs(previousData.entries) do
            local e = subentry.entity
            if constrainedEntities[e] then
                for index, d in pairs(subentry.pose.phys) do
                    local po = e:GetPhysicsObjectNum(index)
                    if IsValid(po) then
                        differs = po:GetPos():DistToSqr(d.pos) > 1e-6
                        if differs then
                            differType = 0
                            break
                        end
                        local angDiff = po:GetAngles() - d.ang
                        differs = angDiff.p > 1e-6
                        differs = angDiff.y > 1e-6
                        differs = angDiff.r > 1e-6
                    end
                    if differs then
                        differType = 1
                        break
                    end
                end
                if differs then
                    break
                end

                for index, d in pairs(subentry.pose.bones) do
                    differs = e:GetManipulateBonePosition(index):DistToSqr(d.pos) > 1e-6
                    if differs then
                        differType = 2
                        break
                    end
                    local angDiff = e:GetManipulateBoneAngles(index) - d.ang
                    differs = angDiff.p > 1e-6
                    differs = angDiff.y > 1e-6
                    differs = angDiff.r > 1e-6
                    if differs then
                        differType = 3
                        break
                    end
                    differs = e:GetManipulateBoneScale(index):DistToSqr(d.scale) > 1e-6
                    if differs then
                        differType = 4
                        break
                    end
                end
                if differs then
                    break
                end

                differs = IsValid(e:GetParent()) and e:GetLocalPos():DistToSqr(subentry.pose.locals.pos) > 1e-6
                if differs then
                    differType = 6
                    break
                end
                local angDiff = e:GetLocalAngles() - subentry.pose.locals.ang
                differs = angDiff.p > 1e-6
                differs = angDiff.y > 1e-6
                differs = angDiff.r > 1e-6
                if differs then
                    differType = 7
                    break
                end
            end
        end

        if differs then
            -- print("do the undo", differType)
            self:EndUndo(ply, previousData, self.EntryType.ExternalPose, true)
        end
    end
    holsterStore[ply] = nil
end

function MGR:Clear(ply)
    if self._undos[ply] then
        self._undos[ply] = nil
    end
    if self._redos[ply] then
        self._redos[ply] = nil
    end
end

---@param ply Player
---@param entity Entity
function MGR:ClearEntityFromHistory(ply, entity)
    local undoStore = self._undos[ply]
    local redoStore = self._redos[ply]
    ---@param store HistoryEntry[]
    local function removeFromHistory(store)
        for entryIndex = #store, 1 - 1 do
            entry = store[entryIndex]
            local entries = entry.entries
            for subentryIndex = #entries, 1, -1 do
                local subentry = entries[subentryIndex]
                if subentry.entity == entity then
                    table.remove(entries, subentryIndex)
                end
            end

            if #entry.entries == 0 then
                table.remove(store, entryIndex)
            end
        end
    end

    removeFromHistory(undoStore)
    removeFromHistory(redoStore)
end

RagdollPoser.History = MGR

---@param currentStore HistoryEntry[]
---@param reverseEntry HistoryEntry
---@param entities Entity[]
---@return boolean
---@return HistoryEntryType
local function doState(currentStore, reverseEntry, entities)
    local validEntities = 0
    ---@type HistoryEntry
    local entry = table.remove(currentStore)
    -- We used up all our entries. This is valid behavior.
    if not entry then return true, MGR.EntryType.Invalid end

    for j = 1, #entry.entries do
        local subentry = entry.entries[j]
        local entity = subentry.entity
        if IsValid(entity) then
            validEntities = validEntities + 1
            entities[validEntities] = entity
            MGR:AddEntry(entity, reverseEntry)

            loadPhysics(entity, subentry.pose.phys)
            loadBones(entity, subentry.pose.bones)
            loadLocals(entity, subentry.pose.locals)
        end
    end

    -- Sometimes an undo or redo might have invalid entities, so if we don't have any,
    -- then we'll just repeat this function later on
    return validEntities > 0, entry.type
end

---@param ply Player
---@param isUndo boolean If this is false, then they are redoing
local function chooseDo(ply, isUndo)
    local currentStore = isUndo and MGR._undos[ply] or MGR._redos[ply]
    if not currentStore then return end
    local validOperation, entryType, entities = true, MGR.EntryType.Invalid, {}
    local reverseEntry = MGR:Start(ply)
    local oldCount = #currentStore
    repeat
        validOperation, entryType = doState(currentStore, reverseEntry, entities)
    until validOperation
    if isUndo then
        MGR:EndRedo(ply, reverseEntry, entryType)
    else
        MGR:EndUndo(ply, reverseEntry, entryType)
    end
    if validOperation then
        if oldCount - #currentStore > 0 then
            RagdollPoser.Data:Notify(ply,
                isUndo and RagdollPoser.Notifications.ValidUndo or RagdollPoser.Notifications.ValidRedo)
        end
        if entities[1] then
            -- This has to be in a delay so that the entity updates after the character moves
            -- Also has to be more than the tick interval, as some props don't move fast enough
            -- during a move
            timer.Simple(engine.TickInterval() * 4, function()
                RagdollPoser.Data:UpdateEntity(ply, entities)
            end)
        end
    else
        RagdollPoser.Data:Notify(ply,
            isUndo and RagdollPoser.Notifications.InvalidUndo or RagdollPoser.Notifications.InvalidRedo)
    end
end

concommand.Add("ragdollposer_undo", function(ply, cmd, args, argStr)
    if not IsValid(ply) then
        return
    end
    chooseDo(ply, true)
end)

concommand.Add("ragdollposer_redo", function(ply, cmd, args, argStr)
    if not IsValid(ply) then
        return
    end
    chooseDo(ply, false)
end)

local function receiveUndo(len, ply)
    local isUndo = net.ReadBool()
    chooseDo(ply, isUndo)
end
RagdollPoser.Networking.DefineReceiver("Undo", receiveUndo)
