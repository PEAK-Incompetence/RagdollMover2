local MGR = {}

---Source: https://github.com/NO-LOAFING/AnimpropOverhaul/blob/a3a6268a5d57655611a8b8ed43dcf43051ecd93a/lua/entities/prop_animated.lua#L3550
---@param ent Entity|CSEnt Entity in reference pose
---@param clientRagdoll? Entity|CSEnt Ragdoll in reference pose. Used for ragdolls with slight offsets in their bones
---@return BonePoseInfo[] defaultPose Array consisting of a bones offsets from the entity, and offsets from its parent bones
local function getDefaultPoseTree(ent, clientRagdoll)
	local defaultPose = {}
	local entPos = ent:GetPos()
	local entAngles = ent:GetAngles()
	local rootMatrix = ent:GetBoneMatrix(0)
	local rootPos = rootMatrix and rootMatrix:GetTranslation() or entPos
	local rootAngles = rootMatrix and rootMatrix:GetAngles() or entAngles

	for b = 0, ent:GetBoneCount() - 1 do
		local parent = ent:GetBoneParent(b)
		local isPhysBone = RagdollPoser.Helpers.BoneToPhysBone(ent, b) >= 0
		local bMatrix = clientRagdoll and clientRagdoll:GetBoneMatrix(b) or ent:GetBoneMatrix(b)
		if bMatrix then
			local pos1, ang1 = WorldToLocal(bMatrix:GetTranslation(), bMatrix:GetAngles(), rootPos, rootAngles)
			local pos2, ang2 = pos1 * 1, ang1 * 1
			if parent > -1 then
				local pMatrix = clientRagdoll and clientRagdoll:GetBoneMatrix(parent) or ent:GetBoneMatrix(parent)
				pos2, ang2 = WorldToLocal(
					bMatrix:GetTranslation(),
					bMatrix:GetAngles(),
					pMatrix:GetTranslation(),
					pMatrix:GetAngles()
				)
			end

			defaultPose[b + 1] = { pos1, ang1, pos2, ang2, parent, isPhysBone }
		else
			defaultPose[b + 1] = { vector_origin, angle_zero, vector_origin, angle_zero, -1, false }
		end
	end

	return defaultPose
end

---@alias BonePoseInfo {[1]: Vector, [2]: Angle, [3]: Vector, [4]: Angle, [5]: integer, [6]: integer}
---@type {[string]: BonePoseInfo[]}
local PoseTrees = {}

---Get the default pose of an entity
---
---```lua
---	local poseTree = GetDefaultPoseTreeFor(entity)
---	PrintTable(poseTree[b + 1])
---```
---
---@param entity Entity
---@return BonePoseInfo[] defaultPose Array consisting of a bones offsets from the entity, and offsets from its parent bones
function MGR.GetDefaultPoseTreeFor(entity)
	local model = entity:GetModel()
	local tree = PoseTrees[model]
	if tree then
		return tree
	end

	---@diagnostic disable
	local csModel = ClientsideModel(model)
	csModel:DrawModel()
	csModel:SetupBones()
	csModel:InvalidateBoneCache()
	local csRagdoll
	if util.IsValidRagdoll(model) then
		csRagdoll = ClientsideRagdoll(model)
		csRagdoll:SetNoDraw(false)
		csRagdoll:DrawShadow(true)
		csRagdoll:SetupBones()
		csRagdoll:InvalidateBoneCache()
	end
	tree = getDefaultPoseTree(csModel, csRagdoll)
	if IsValid(csRagdoll) then
		csRagdoll:Remove()
	end
	csModel:Remove()

	PoseTrees[model] = tree
	---@diagnostic enable

	return tree
end

---Calculate the bone offsets with respect to the parent
---@source https://github.com/NO-LOAFING/AnimpropOverhaul/blob/a3a6268a5d57655611a8b8ed43dcf43051ecd93a/lua/entities/prop_animated.lua#L1889
---@param entity Entity Entity to obtain bone information
---@param child integer Child bone index
---@param defaultBonePose BonePoseInfo[]
---@return Vector positionOffset Position of child bone with respect to parent bone
---@return Angle angleOffset Angle of child bone with respect to parent bone
local function getBoneOffsetsOf(entity, child, defaultBonePose)
	local parent = entity:GetBoneParent(child)
	---@type VMatrix
	local cMatrix = entity:GetBoneMatrix(child)
	---@type VMatrix
	local pMatrix = entity:GetBoneMatrix(parent)

	if not cMatrix or not pMatrix or not defaultBonePose or #defaultBonePose == 0 then
		return vector_origin, angle_zero
	end

	local cAngles = cMatrix:GetAngles()

	local fPos, fAng = WorldToLocal(cMatrix:GetTranslation(), cAngles, pMatrix:GetTranslation(), pMatrix:GetAngles())
	local dPos = fPos - defaultBonePose[child + 1][3]

	local m = Matrix()
	m:Translate(defaultBonePose[parent + 1][1])
	m:Rotate(defaultBonePose[parent + 1][2])
	m:Rotate(fAng)

	local defaultAngle = defaultBonePose[child + 1][2]
	local _, dAng = WorldToLocal(m:GetTranslation(), m:GetAngles(), defaultBonePose[child + 1][1], defaultAngle)

	return dPos, dAng
end

---@type {[string]: {[integer]: integer}}
local boneToPhysMap = {}

---Try to manipulate the bone angles of the entity
---@source https://github.com/vlazed/animated-ragdoll-tool/blob/d64a89e56aafc4409f12b0c7340cd4dee52fdc52/lua/ragdollpuppeteer/lib/pose.lua#L273
---@param entity Entity The puppeteer to obtain nonphysical bone pose information
---@param bone integer Bone
---@param outputMatrix VMatrix Matrix to write values to
function MGR.GetNonPhysicalBonePose(entity, bone, outputMatrix)
	-- Prevent drift
	outputMatrix:Identity()
	local defaultBonePose = MGR.GetDefaultPoseTreeFor(entity)

	if entity:GetBoneParent(bone) > -1 then
		local dPos, dAng = getBoneOffsetsOf(entity, bone, defaultBonePose)
		outputMatrix:SetTranslation(dPos)
		outputMatrix:SetAngles(dAng)
	else
		local bMatrix = entity:GetBoneMatrix(bone)
		local dPos, dAng = vector_origin, angle_zero
		if bMatrix then
			-- Get the position and angles of the bone with respect to the puppeteer systems
			local lPos, lAng =
				WorldToLocal(bMatrix:GetTranslation(), bMatrix:GetAngles(), entity:GetPos(), entity:GetAngles())

			-- ManipulateBonePosition delta
			dPos = lPos - defaultBonePose[bone + 1][1]
			-- ManipulateBoneAngles delta
			_, dAng = WorldToLocal(lPos, lAng, defaultBonePose[bone + 1][1], defaultBonePose[bone + 1][2])

			outputMatrix:SetTranslation(dPos)
			outputMatrix:SetAngles(dAng)
		end
	end
end

--- @type {[string]: {[integer]: integer}}
local bonePhysBoneParents = {}

--- @param entity Entity Entity to translate bone
--- @param bone integer Bone id
--- @return integer physBone Physics object id
function MGR.GetPhysBoneParentFromBone(entity, bone)
	local model = entity:GetModel()
	if bonePhysBoneParents[model] and bonePhysBoneParents[model][bone] then
		return bonePhysBoneParents[model][bone]
	end
	bonePhysBoneParents[model] = bonePhysBoneParents[model] or {}
	local b = bone
	local i = 1
	local bones = {}
	while true do
		b = entity:GetBoneParent(b)
		local parent = MGR.BoneToPhysBone(entity, b)
		if parent >= 0 and parent ~= bone then
			bonePhysBoneParents[model][bone] = parent
			for c = 1, #bones do
				bonePhysBoneParents[model][c] = parent
			end
			return parent
		end
		table.insert(bones, b)
		i = i + 1
		if i > 255 then --We've gone through all possible bones, so we get out.
			break
		end
	end
	bonePhysBoneParents[model][bone] = -1
	return -1
end

---@param ent Entity Entity to translate bone
---@param bone integer Bone id
---@return integer physBone Physics object id
function MGR.BoneToPhysBone(ent, bone)
	local model = ent:GetModel()
	if boneToPhysMap[model] and boneToPhysMap[model][bone] then
		return boneToPhysMap[model][bone]
	else
		boneToPhysMap[model] = boneToPhysMap[model] or {}
		local count = SERVER and ent:GetPhysicsObjectCount() or RagdollPoser.Entity:GetPhysBoneCount(ent)
		if CLIENT then
			-- On the frame that this is called, force the entity to
			-- show all hidden bones, like `weapon_bone`
			ent:SetupBones()
			ent:InvalidateBoneCache()
		end
		for i = 0, count - 1 do
			local b = count == 1 and ent:TranslatePhysBoneToBone(1) or ent:TranslatePhysBoneToBone(i)
			if bone == b then
				boneToPhysMap[model][b] = i
				return i
			end
		end
		boneToPhysMap[model][bone] = -1
		return -1
	end
end

local staticProps = {}
function MGR.IsStaticProp(entity)
	local model = entity:GetModel()
	local result = staticProps[model]
	if result ~= nil then
		return result
	end
	result = util.GetModelInfo(model).StaticProp
	staticProps[model] = result

	return result
end

---@param ply Player
---@param state boolean
function MGR.CanXRaySelect(ply, state)
	if not state then
		return false
	end
	local hasAccess = true

	if not game.SinglePlayer() then
		hasAccess = RagdollPoser.Privileges:Check(ply, "ragdollposer_xray")
	end

	return hasAccess
end

---@param entity Entity
---@return Entity
function MGR.GetAncestor(entity)
	if not IsValid(entity) then
		return entity
	end

	while entity:GetParent() ~= NULL do
		entity = entity:GetParent()
	end
	return entity
end

---Gamemode friendly GetTool
---@param pl Player
---@param mode string?
local function getTool(pl, mode)
	local wep = pl:GetWeapon("gmod_tool")
	if not IsValid(wep) or not wep.GetToolObject then
		return nil
	end

	local tool = wep:GetToolObject(mode)
	if not tool then
		return nil
	end

	return tool
end


---[SERVER]
---
---Check if the player has the RagdollPoser tool equipped
---
---@return boolean toolEquipped
function MGR.ServerEquipped(pl)
	local weap = pl:GetActiveWeapon()
	local tool = getTool(pl)
	---@cast tool TOOL
	return
		IsValid(weap)
		and weap:GetClass() == "gmod_tool"
		and tool
		and tool:GetMode() == RagdollPoser.Mode
end

local funcClasses = {
	["func_door"] = true
}

function MGR.CheckBrush(ent)
	if not IsValid(ent) then return false end
	return ent:GetBrushPlaneCount() > 0 or funcClasses[ent:GetClass()]
end

if CLIENT then
	---[CLIENT]
	---
	---Check if the player has the RagdollPoser tool equipped
	---
	---@return boolean toolEquipped
	function MGR.Equipped()
		local pl = LocalPlayer()
		local weap = pl:GetActiveWeapon()
		local tool = getTool(pl)
		---@cast tool TOOL
		return not gui.IsGameUIVisible()
			and IsValid(weap)
			and weap:GetClass() == "gmod_tool"
			and tool
			and tool:GetMode() == RagdollPoser.Mode
	end

	---[CLIENT]
	---
	---Check if the player has the RagdollPoser tool equipped
	---
	---@return boolean toolEquipped
	function MGR.EquippedGameUI()
		local pl = LocalPlayer()
		local weap = pl:GetActiveWeapon()
		local tool = getTool(pl)
		---@cast tool TOOL
		return
			IsValid(weap)
			and weap:GetClass() == "gmod_tool"
			and tool
			and tool:GetMode() == RagdollPoser.Mode
	end

	---Get a nicely formatted model name
	---@param entity Entity
	---@return string
	function MGR.GetModelNameNice(entity)
		local mdl = string.Split(entity:GetModel() or "", "/")
		mdl = mdl[#mdl]
		return string.NiceName(string.sub(mdl, 1, #mdl - 4))
	end

	---Get the model name without the path
	---@param entity Entity
	---@return string
	function MGR.GetModelName(entity)
		local mdl = string.Split(entity:GetModel(), "/")
		mdl = mdl[#mdl]
		return mdl
	end

	local modelSkins = {}

	---Grab the entity's model icon
	---@source https://github.com/NO-LOAFING/AdvBonemerge/blob/371b790d00d9bcbb62845ce8785fc6b98fbe8ef4/lua/weapons/gmod_tool/stools/advbonemerge.lua#L1079
	---@param ent Entity
	---@param model string?
	---@param skin number?
	---@return string iconPath
	function MGR.GetModelNodeIconPath(ent, model, skin)
		skin = skin or ent:GetSkin() or 0
		model = model or ent:GetModel()

		if modelSkins[model .. skin] then
			return modelSkins[model .. skin]
		end

		local modelicon = "spawnicons/" .. string.StripExtension(model) .. ".png"
		local fallback = file.Exists("materials/" .. modelicon, "GAME") and modelicon or "icon16/bricks.png"
		if skin > 0 then
			modelicon = "spawnicons/" .. string.StripExtension(model) .. "_skin" .. skin .. ".png"
		end

		if not file.Exists("materials/" .. modelicon, "GAME") then
			modelicon = fallback
		else
			modelSkins[model .. skin] = modelicon
		end

		return modelicon
	end

	local fzy = include("ragdollposer/shared/fzy.lua")
	function MGR.Filter(needle, haystacks, caseSensitive)
		return fzy.filter(needle, haystacks, caseSensitive)
	end
end

RagdollPoser.Helpers = MGR
