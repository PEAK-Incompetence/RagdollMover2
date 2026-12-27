---[CLIENT]
---
---Tracks the bone type for all entities that have been spawned
---
---@class RagdollPoser.Bones
local MGR = RagdollPoser.Bones or {}

---@alias BoneType integer
MGR.BoneType = {
	Invalid = -1,
	Physics = 0,
	Manipulate = 1,
	Procedural = 2,
	Jiggle = 3,
}

---@type {[string]: BoneType[]}
MGR.ModelBones = MGR.ModelBones or {}

---@param client ClientEntity
---@param selectedBone integer
---@param doDescendants boolean
function MGR:GetPose(client, selectedBone, doDescendants)
	local model = client:GetModel()
	local pose = { [model] = {} }
	---@param bone integer
	local function recurseDescendants(bone)
		pose[model][bone] = client:GetBoneMatrix(bone)
		local children = client:GetChildBones(bone)
		if doDescendants and children[1] then
			for _, b in ipairs(children) do
				recurseDescendants(b)
			end
		end
	end

	recurseDescendants(selectedBone)
	return pose
end

---@param selection Selection
function MGR:GetSelectedPose(selection)
	local pose = {}
	for i = 1, #selection - 1, 2 do
		local bone, client = selection[i], selection[i + 1]
		---@cast bone integer
		---@cast client ClientEntity
		local entity = RagdollPoser.Entity:GetEntityFromClient(client)
		local model = entity:GetModel()
		pose[model] = pose[model] or {}
		pose[model][bone] = client:GetBoneMatrix(bone)
	end
	return pose
end

local function addTransformedBones(client, bones, transformedBones, transformedBoneSet)
	if not bones then
		return
	end

	transformedBones[client] = transformedBones[client] or {}
	transformedBoneSet[client] = transformedBoneSet[client] or {}
	for _, bone in ipairs(bones) do
		if not transformedBoneSet[client][bone] then
			transformedBoneSet[client][bone] = true
			table.insert(transformedBones[client], bone)
		end
	end
end

-- copied over from gizmo. might need to change this
local function preEvaluateConstraints(client, evaluatedEntities, transformedBones, transformedBoneSet)
	local entity = RagdollPoser.Entity:GetEntityFromClient(client)
	if not evaluatedEntities[entity] then
		local bonesByEntity = RagdollPoser.Constraints:PreEvaluate(entity)
		evaluatedEntities[entity] = true
		for affectedEntity, bones in pairs(bonesByEntity) do
			local affectedClient = RagdollPoser.Entity:GetClientFromEntity(affectedEntity)
			if IsValid(affectedClient) then
				addTransformedBones(affectedClient, bones, transformedBones, transformedBoneSet)
			end
		end
	end
end

local IDENTITY_MATRIX = Matrix()

function MGR:PostApplyPose()
end

local function getRigidMatrix(matrix, fallbackMatrix)
	local rigid = Matrix()
	rigid:SetTranslation(matrix:GetTranslation())

	local forward = matrix:GetForward()
	local right = matrix:GetRight()
	local up = matrix:GetUp()
	if forward:LengthSqr() < 1e-12 then
		rigid:SetAngles((fallbackMatrix or matrix):GetAngles())
		return rigid
	end

	forward:Normalize()
	right = right - forward * right:Dot(forward)
	if right:LengthSqr() < 1e-12 then
		right = forward:Cross(up)
	end
	if right:LengthSqr() < 1e-12 then
		rigid:SetAngles((fallbackMatrix or matrix):GetAngles())
		return rigid
	end

	right:Normalize()
	up = right:Cross(forward)
	up:Normalize()
	rigid:SetForward(forward)
	rigid:SetRight(right)
	rigid:SetUp(up)
	return rigid
end

local function getDefaultBoneMatrix(rootMatrix, defaultBonePose)
	local defaultMatrix = getRigidMatrix(rootMatrix)
	defaultMatrix:Translate(defaultBonePose[1])
	defaultMatrix:Rotate(defaultBonePose[2])
	return defaultMatrix
end

---@param rootMatrix VMatrix
---@param mirrorAxis integer 1-based mirror axis
---@return VMatrix?
local function getReflectionMatrix(rootMatrix, mirrorAxis)
	local scale = Vector(1, 1, 1)
	if mirrorAxis == 1 then
		scale.x = -1
	elseif mirrorAxis == 2 then
		scale.y = -1
	else
		scale.z = -1
	end

	local localReflection = Matrix()
	localReflection:SetScale(scale)
	local rootTransform = getRigidMatrix(rootMatrix)
	local rootInverse = rootTransform:GetInverse()
	if not rootInverse then
		return nil
	end

	return rootTransform * localReflection * rootInverse
end

MGR.GetReflectionMatrix = getReflectionMatrix

local function mirrorPoseDelta(sourceMatrix, sourceDefaultMatrix, targetDefaultMatrix, reflectionMatrix)
	local sourceDefaultInverse = sourceDefaultMatrix:GetInverse()
	if not sourceDefaultInverse then
		return nil
	end

	local sourceDelta = getRigidMatrix(sourceMatrix, sourceDefaultMatrix) * sourceDefaultInverse
	local mirroredDelta = reflectionMatrix * sourceDelta * reflectionMatrix
	local mirroredMatrix = mirroredDelta * targetDefaultMatrix
	mirroredMatrix:SetScale(sourceMatrix:GetScale())
	return mirroredMatrix
end

---@param selection Selection
---@param pose table<string, VMatrix[]>
---@param doMirrored boolean
function MGR:ApplyPose(selection, pose, doMirrored)
	local mirrorAxis = RagdollPoser.Gizmo._mirrorAxis and RagdollPoser.Gizmo._mirrorAxis + 1 or 1

	IDENTITY_MATRIX:Identity()
	RagdollPoser.Gizmo:SetMoving(true)

	for i = 2, #selection, 2 do
		local client = selection[i]
		---@cast client ClientEntity
		local entity = RagdollPoser.Entity:GetEntityFromClient(client)

		---@type table<ClientEntity, integer[]>
		local transformedBones = {}
		---@type table<ClientEntity, integer[]>
		local transformedBoneSet = {}
		local evaluated = {}
		local matrices = { [client] = {} }
		local transformedByClient = {}
		local rootMatrix = client:GetBoneMatrix(0)
		local reflectionMatrix = doMirrored
			and getReflectionMatrix(rootMatrix, mirrorAxis)
			or nil
		if doMirrored and not reflectionMatrix then
			RagdollPoser.Log("Cannot apply mirrored pose to ", entity, ": root transform is singular")
			continue
		end
		RagdollPoser.Entity:ExposeBones(entity)
		RagdollPoser.Entity:ExposeBones(client)
		for model, newMatrices in pairs(pose) do
			if client:GetModel() ~= model then
				continue
			end

			local appliedMatrices = {}
			transformedByClient[client] = appliedMatrices
			transformedBones[client] = transformedBones[client] or {}
			transformedBoneSet[client] = transformedBoneSet[client] or {}
			local currentMatrices = RagdollPoser.Entity:GetMatricesFromClient(client)
			-- TODO: Disable IKs when pasting pose?
			preEvaluateConstraints(client, evaluated, transformedBones, transformedBoneSet)

			local defaultPose = RagdollPoser.Helpers.GetDefaultPoseTreeFor(entity)

			for sourceBone, sourceMatrix in pairs(newMatrices) do
				local targetBone = sourceBone
				local newMatrix = sourceMatrix
				if doMirrored then
					-- Mirror the source bone's deviation from its default pose.
					-- Might need to do mirror deltas
					targetBone = RagdollPoser.Mirror:GetMirroredBone(entity, entity:GetBoneName(sourceBone))
					if not targetBone then
						continue
					end

					local sourceDefaultPose = defaultPose[sourceBone + 1]
					local targetDefaultPose = defaultPose[targetBone + 1]
					if not sourceDefaultPose or not targetDefaultPose then
						continue
					end

					local sourceDefaultMatrix = getDefaultBoneMatrix(rootMatrix, sourceDefaultPose)
					local targetDefaultMatrix = getDefaultBoneMatrix(rootMatrix, targetDefaultPose)
					newMatrix = mirrorPoseDelta(
						sourceMatrix,
						sourceDefaultMatrix,
						targetDefaultMatrix,
						reflectionMatrix
					)
					if not newMatrix then
						continue
					end
				end
				local targetMatrix = currentMatrices[targetBone + 1]
				if targetMatrix then
					matrices[client][targetBone] = targetMatrix * IDENTITY_MATRIX
					targetMatrix:Set(newMatrix)
					appliedMatrices[targetBone] = targetMatrix
					if not transformedBoneSet[client][targetBone] then
						transformedBoneSet[client][targetBone] = true
						table.insert(transformedBones[client], targetBone)
					end
				end
			end
		end

		for model, newMatrices in pairs(pose) do
			if client:GetModel() ~= model then continue end

			local currentMatrices = RagdollPoser.Entity:GetMatricesFromClient(client)
			if currentMatrices then
				local clientTransformedBones = transformedBones[client]
				---@type PoseEvaluationContext
				local poseContext = {
					transformedBones = clientTransformedBones,
					transforms = currentMatrices,
					transformedByClient = transformedByClient,
					selectedBoneMatrices = matrices[client],
					forceCurrentGoal = false,
				}
				RagdollPoser.Constraints:EvaluatePose(entity, poseContext)
			end
		end
	end
	RagdollPoser.Gizmo:PostTransform()
	RagdollPoser.Gizmo:SetMoving(false)
end

---@param entity Entity
---@param bone integer
---@return BoneType
function MGR:GetBoneType(entity, bone)
	local model = entity:GetModel()
	return self.ModelBones[model] and self.ModelBones[model][bone] or MGR.BoneType.Invalid
end

---@param ent Entity
---@param bone integer
---@return boolean
local function isPhysBone(ent, bone)
	return RagdollPoser.Helpers.BoneToPhysBone(ent, bone) ~= -1
end

---@param entity Entity
---@param model string?
function MGR:ReportModel(entity, model)
	model = model or entity:GetModel()
	if model and not self.ModelBones[model] then
		---@type BoneType[]
		local boneTypes = {}
		RagdollPoser.Entity:ExposeBones(entity)

		for b = 0, entity:GetBoneCount() - 1 do
			local isPhys = isPhysBone(entity, b)
			if isPhys then
				boneTypes[b] = MGR.BoneType.Physics
			elseif entity:BoneHasFlag(b, BONE_ALWAYS_PROCEDURAL) then
				boneTypes[b] = MGR.BoneType.Procedural
			else
				boneTypes[b] = MGR.BoneType.Manipulate
			end
		end
		self.ModelBones[model] = boneTypes
	end
end

RagdollPoser.Bones = MGR
