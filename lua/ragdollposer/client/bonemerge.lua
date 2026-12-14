---@class RagdollPoser.Bonemerge
local MGR = RagdollPoser.Bonemerge or {}

--- Store some functions here that allow us to find the bone that we want to attach to
local bonemergeClasses = {
	ent_advbonemerge = true,
	ent_bonemerged = true,
	ent_composite = true,
}

local niceBonemergeNames = {
	ent_advbonemerge = "Advanced Bonemerge",
	ent_bonemerged = "Bonemerge",
	ent_composite = "Composite Bonemerge",
}

local badEntities = {
	manipulate_bone = true,
	manipulate_flex = true,
}

---@param parentEntity Entity
---@return boolean
function MGR:VerifySpawned(parentEntity)
	local firstSpawned = parentEntity:GetNWBool("rgp_firstSpawned")
	return firstSpawned ~= nil and firstSpawned
end

---If the entity we spawned was spawned from the spawnmenu or any other nonduplicator means, selecting them will
---automatically set constraints
---I want to explore using constraints here, because one can disable constraints and have bonemerged entities move
---on their own with respect to the world; that's something that's never done at all
---@param entity Entity
function MGR:AddParentConstraints(entity)
	if self:VerifySpawned(entity) then
		entity:SetNWBool("rgp_firstSpawned", false)

		---@type ConstraintBatch[]
		local constraintBatch = {}
		for _, child in ipairs(entity:GetChildren()) do
			local class = child:GetClass()
			if badEntities[class] then
				continue
			end

			local name =
				Format("%s: %s", RagdollPoser.Helpers.GetModelNameNice(child), niceBonemergeNames[class] or class)

			if bonemergeClasses[class] then
				constraintBatch[#constraintBatch + 1] = {
					state = {
						bone = 0,
						enabled = true,
						influence = 1,
						name = name,
						target = entity,
						otherTarget = child,
						key = BUTTON_CODE_INVALID,
					},
					name = name,
					type = "bonemerge",
				}
			else
				-- TODO: For multiparent tools, find the bone that it targets
				constraintBatch[#constraintBatch + 1] = {
					state = {
						bone = 0,
						otherBone = 0,
						enabled = true,
						influence = 1,
						name = name,
						target = entity,
						otherTarget = child,
						key = BUTTON_CODE_INVALID,
					},
					name = name,
					type = "lockbone",
				}
			end
		end
		RagdollPoser.Constraints:PushBatch(entity, constraintBatch)
	end
end

local parentRigidMatrix = Matrix()
local childRigidMatrix = Matrix()
local relativeRigidMatrix = Matrix()
local advBoneBaseMatrix = Matrix()
local advBoneChildMatrix = Matrix()
local advBonePreScaleMatrix = Matrix()
local advBoneBaselinePreScaleMatrix = Matrix()
local advBoneModelScale = Vector()
local rigidForward = Vector()
local rigidRight = Vector()
local rigidUp = Vector()
local advBoneScaleVector = Vector()
local correctedBoneMatrix = Matrix()

local forward, left, up = Vector(1, 0, 0), Vector(0, 1, 0), Vector(0, 0, 1)

---Get the Advanced Bonemerge bone scale for entities with "scale with target bone" checked
---@param currentChildScale number
---@param currentBaseScale number
---@param baselineChildScale number
---@param baselineBaseScale number
---@param baselineManipulateScale number
---@return number?
local function getAdvancedBoneScale(
	currentChildScale,
	currentBaseScale,
	baselineChildScale,
	baselineBaseScale,
	baselineManipulateScale
)
	if math.abs(currentBaseScale) < 1e-8 or math.abs(baselineBaseScale) < 1e-8 then
		return nil
	end

	local currentScale = currentChildScale / currentBaseScale
	local baselineScale = baselineChildScale / baselineBaseScale
	-- Handling cases when we have intentional zero scale
	-- If baselineChildScale is zeroed out
	if math.abs(baselineScale) < 1e-8 then
		-- Check if our current scale is also zeroed out (currentChildScale is zero)
		if math.abs(currentScale) < 1e-8 then
			-- Go back to our original manipulate bone scale
			return baselineManipulateScale
		end

		return currentScale
	end

	return baselineManipulateScale * currentScale / baselineScale
end

---Create a matrix without scale distortions
---@param output VMatrix
---@param source VMatrix
local function setRigidMatrix(output, source)
	rigidForward:Set(source:GetForward())
	rigidRight:Set(source:GetRight())
	rigidUp:Set(source:GetUp())
	if rigidForward:LengthSqr() < 1e-12 or rigidRight:LengthSqr() < 1e-12 or rigidUp:LengthSqr() < 1e-12 then
		-- Originally returned false if our matrix had zero scale.
		-- Nonetheless we can just use zero'd out angles here
		-- TODO: How bad would this be for animation? Would there be more work involved
		-- fixing an entity if we scaled this back to normal size?
		rigidForward:Set(forward)
		rigidRight:Set(-left)
		rigidUp:Set(up)
		-- return false
	end

	rigidForward:Normalize()
	rigidRight:Normalize()
	rigidUp:Normalize()

	output:Identity()
	output:SetTranslation(source:GetTranslation())
	output:SetForward(rigidForward)
	output:SetRight(rigidRight)
	output:SetUp(rigidUp)
	return true
end

---Correct for skew when sending transform data to the server
---@param entity Entity
---@param boneCount integer
local function applyAdvancedBoneResiduals(entity, boneCount)
	local residuals = entity.rgp_advbonemerge_residuals
	if not residuals then
		return
	end

	local vanillaMatrices = entity.rgp_advbonemerge_vanilla_matrices
		or {}
	entity.rgp_advbonemerge_vanilla_matrices = vanillaMatrices
	local advBoneInfo = entity.AdvBone_BoneInfo

	for bone, state in pairs(residuals) do
		local boneInfo = advBoneInfo and advBoneInfo[bone]
		if bone >= 0 and bone < boneCount and entity:GetBoneName(bone) ~= "__INVALIDBONE__" then
			-- Don't apply residuals when scale is disabled
			if not boneInfo or not boneInfo.scale then
				residuals[bone] = nil
				vanillaMatrices[bone] = nil
				continue
			end
			local vanillaMatrix = entity:GetBoneMatrix(bone)
			if vanillaMatrix then
				local savedVanillaMatrix = vanillaMatrices[bone]
				if not savedVanillaMatrix then
					savedVanillaMatrix = Matrix()
					vanillaMatrices[bone] = savedVanillaMatrix
				end
				savedVanillaMatrix:Set(vanillaMatrix)

				correctedBoneMatrix:Set(state * vanillaMatrix)
				entity:SetBoneMatrix(bone, correctedBoneMatrix)
			end
		end
	end
	-- If we have an empty table of residuals, then remove the callback
	if not next(residuals) then
		entity:RemoveCallback("BuildBonePositions", entity.rgp_advbonemerge_callback)
		entity.rgp_advbonemerge_callback = nil
	end
end

-- Temporary debugging function
local function debugBad(bonemergeEntity, bone, parentMatrix, childMatrix, baselineChildMatrix, output)
	if bone >= 8 and bone <= 11 then
		local actual = bonemergeEntity:GetBoneMatrix(bone)
		local cachedMatrices = bonemergeEntity.rgp_advbonemerge_vanilla_matrices
		local cached = cachedMatrices and cachedMatrices[bone]
		local residuals = bonemergeEntity.rgp_advbonemerge_residuals
		local oldResidual = residuals and residuals[bone]

		print(
			"ABM_TRACE",
			"entity", bonemergeEntity:EntIndex(),
			"bone", bone,
			"name", bonemergeEntity:GetBoneName(bone),
			"callback", bonemergeEntity.rgp_advbonemerge_callback ~= nil
		)
		print("parent", parentMatrix:GetAngles(), parentMatrix:GetScale())
		print("child", childMatrix:GetAngles(), childMatrix:GetScale())
		print("baseline", baselineChildMatrix:GetAngles(), baselineChildMatrix:GetScale())
		print(
			"manip",
			bonemergeEntity:GetManipulateBoneAngles(bone),
			bonemergeEntity:GetManipulateBoneScale(bone)
		)
		print("output", output:GetAngles(), output:GetScale(), output:GetTranslation())
		print(
			"predicted",
			advBonePreScaleMatrix:GetAngles(),
			advBonePreScaleMatrix:GetScale(),
			advBonePreScaleMatrix:GetTranslation()
		)
		print(
			"newResidual",
			advBoneChildMatrix:GetAngles(),
			advBoneChildMatrix:GetScale(),
			advBoneChildMatrix:GetTranslation()
		)
		print(
			"actual", actual and actual:GetAngles(), actual and actual:GetScale(),
			"cachedVanilla", cached and cached:GetAngles(), cached and cached:GetScale(),
			"oldResidual", oldResidual and oldResidual:GetAngles(), oldResidual and oldResidual:GetScale()
		)
	end
end

---Store matrix skew. Then when we send data over, we correct for skew
---to extract the ManipulateBoneScale and ManipulateBoneAngle data
---@param entity Entity
---@param bone integer
---@param residual VMatrix
local function setAdvancedBoneResidual(entity, bone, residual)
	local residuals = entity.rgp_advbonemerge_residuals or {}
	local storedResidual = residuals[bone]
	if not storedResidual then
		storedResidual = Matrix()
		residuals[bone] = storedResidual
	end
	storedResidual:Set(residual)
	entity.rgp_advbonemerge_residuals = residuals

	if not entity.rgp_advbonemerge_callback then
		entity.rgp_advbonemerge_callback = entity:AddCallback("BuildBonePositions", applyAdvancedBoneResiduals)
		if not entity.rgp_advbonemerge_callback then
			RagdollPoser.Log("Cannot apply Advanced Bonemerge residual for ", entity)
			residuals[bone] = nil
			return false
		end
	end

	entity:InvalidateBoneCache()
	return true
end

---@param entity Entity
---@param bone integer
local function getAdvancedBoneBaselineMatrix(entity, bone)
	local vanillaMatrices = entity.rgp_advbonemerge_vanilla_matrices
	return vanillaMatrices and vanillaMatrices[bone] or entity:GetBoneMatrix(bone)
end

---@type table<string, fun(b: Entity, p: Entity, bone: integer): integer?>
local parentBoneMap = {
	ent_advbonemerge = function(bonemergeEntity, parentEntity, bone)
		if bonemergeEntity.AdvBone_BoneInfo then
			local info = bonemergeEntity.AdvBone_BoneInfo[bone]
			return info and info.parent and parentEntity:LookupBone(info.parent)
		end
	end,
	ent_composite = function(bonemergeEntity, parentEntity, bone)
		local parentBone = bonemergeEntity:GetParentAttachment()
		if parentBone ~= 0 then
			return parentBone
		end
		return parentEntity:LookupBone(bonemergeEntity:GetBoneName(bone))
	end,
}

---@type table<string, fun(bonemergeEntity: Entity, parentEntity: Entity, bone: integer, parentBone: integer, output: VMatrix): integer>
local sendTransformMap = {
	ent_advbonemerge = function(bonemergeEntity, parentEntity, bone, parentBone, output)
		local childMatrices = RagdollPoser.Entity:GetMatrices(bonemergeEntity)
		local parentMatrices = RagdollPoser.Entity:GetMatrices(parentEntity)

		local parentMatrix = parentMatrices and parentMatrices[parentBone + 1]
		local childMatrix = childMatrices and childMatrices[bone + 1]
		if not parentMatrix or not childMatrix then
			output:Identity()
			return
		end

		local parentInverse = parentMatrix:GetInverse()
		if not parentInverse then
			RagdollPoser.Log("Cannot build bonemerge pose for ", bonemergeEntity, ": parent bone matrix is singular")
			output:Identity()
			return
		end

		if not setRigidMatrix(parentRigidMatrix, parentMatrix) or not setRigidMatrix(childRigidMatrix, childMatrix) then
			RagdollPoser.Log("Cannot build bonemerge pose for ", bonemergeEntity, ": bone rotation basis is degenerate")
			output:Identity()
			return
		end

		local relativeMatrix = parentInverse * childMatrix
		relativeRigidMatrix:Set(parentRigidMatrix:GetInverseTR() * childRigidMatrix)
		local relativeAngles = relativeRigidMatrix:GetAngles()

		-- Advanced Bonemerge naturally applies skew when "Scale with target bone" is checked
		-- so we have to work around this in order to send the correct data
		local boneInfo = bonemergeEntity.AdvBone_BoneInfo and bonemergeEntity.AdvBone_BoneInfo[bone]
		if boneInfo and not boneInfo.scale then
			-- Recreate the angle Advanced Bonemerge uses before applying this bone's manipulation.
			advBoneBaseMatrix:Set(parentMatrix)
			local modelScale = math.Round(bonemergeEntity:GetModelScale(), 4)
			advBoneModelScale:SetUnpacked(modelScale, modelScale, modelScale)
			advBoneBaseMatrix:SetScale(advBoneModelScale)

			local targetScale = parentMatrix:GetScale()
			local targetScaleDiffersFromModel = math.Round(targetScale.x, 4) ~= modelScale
				or math.Round(targetScale.y, 4) ~= modelScale
				or math.Round(targetScale.z, 4) ~= modelScale
			local parentAngles = parentEntity.AdvBone_Angs and parentEntity.AdvBone_Angs[parentBone]
			if parentAngles and (not boneInfo.scale or targetScaleDiffersFromModel) then
				advBoneBaseMatrix:SetAngles(parentAngles)
			end

			local advBoneBaseInverse = advBoneBaseMatrix:GetInverse()
			if not advBoneBaseInverse then
				RagdollPoser.Log(
					"Cannot build bonemerge pose for ",
					bonemergeEntity,
					": Advanced Bonemerge base matrix is singular"
				)
				output:Identity()
				return
			end
			relativeMatrix:Set(advBoneBaseInverse * childMatrix)

			relativeRigidMatrix:Set(advBoneBaseMatrix:GetInverseTR() * childRigidMatrix)
			relativeAngles = relativeRigidMatrix:GetAngles()
		end

		-- Scale-enabled bones keep the current parent-relative rotation computed above.
		output:Identity()
		output:SetTranslation(relativeMatrix:GetTranslation())
		output:SetAngles(relativeAngles)
		if boneInfo and boneInfo.scale then
			advBonePreScaleMatrix:Set(parentMatrix)
			advBonePreScaleMatrix:Translate(relativeMatrix:GetTranslation())
			advBonePreScaleMatrix:Rotate(relativeAngles)

			local baselineParentMatrix = parentEntity:GetBoneMatrix(parentBone)
			local baselineChildMatrix = getAdvancedBoneBaselineMatrix(bonemergeEntity, bone)
			if parentEntity.AdvBone_StaticPropMatrix and boneInfo.parent == "static_prop" then
				baselineParentMatrix = parentEntity.AdvBone_StaticPropMatrix
			end
			if not baselineParentMatrix or not baselineChildMatrix then
				RagdollPoser.Log(
					"Cannot build bonemerge pose for ",
					bonemergeEntity,
					": baseline Advanced Bonemerge matrices are unavailable"
				)
				output:Identity()
				return
			end

			advBoneBaselinePreScaleMatrix:Set(baselineParentMatrix)
			advBoneBaselinePreScaleMatrix:Translate(bonemergeEntity:GetManipulateBonePosition(bone))
			advBoneBaselinePreScaleMatrix:Rotate(bonemergeEntity:GetManipulateBoneAngles(bone))

			local currentChildScale = childMatrix:GetScale()
			local currentPreScale = advBonePreScaleMatrix:GetScale()
			local baselineChildScale = baselineChildMatrix:GetScale()
			local baselinePreScale = advBoneBaselinePreScaleMatrix:GetScale()
			local baselineManipulateScale = bonemergeEntity:GetManipulateBoneScale(bone)
			local scaleX = getAdvancedBoneScale(
				currentChildScale.x,
				currentPreScale.x,
				baselineChildScale.x,
				baselinePreScale.x,
				baselineManipulateScale.x
			)
			local scaleY = getAdvancedBoneScale(
				currentChildScale.y,
				currentPreScale.y,
				baselineChildScale.y,
				baselinePreScale.y,
				baselineManipulateScale.y
			)
			local scaleZ = getAdvancedBoneScale(
				currentChildScale.z,
				currentPreScale.z,
				baselineChildScale.z,
				baselinePreScale.z,
				baselineManipulateScale.z
			)
			if not scaleX or not scaleY or not scaleZ then
				RagdollPoser.Log(
					"Cannot build bonemerge pose for ",
					bonemergeEntity,
					": cannot calculate bone scale from baseline matrices"
				)
				output:Identity()
				return
			end
			advBoneScaleVector:SetUnpacked(scaleX, scaleY, scaleZ)
			output:SetScale(advBoneScaleVector)

			advBonePreScaleMatrix:Set(parentMatrix)
			advBonePreScaleMatrix:Translate(output:GetTranslation())
			advBonePreScaleMatrix:Rotate(output:GetAngles())
			advBonePreScaleMatrix:Scale(output:GetScale())
			local outputScale = output:GetScale()
			if
				math.abs(outputScale.x) < 1e-8
				or math.abs(outputScale.y) < 1e-8
				or math.abs(outputScale.z) < 1e-8
			then
				-- Zero scale is valid, but the predicted matrix cannot be inverted for residual correction.
				return
			end

			local predictedInverse = advBonePreScaleMatrix:GetInverse()
			if not predictedInverse then
				RagdollPoser.Log(
					"Cannot build bonemerge pose for ",
					bonemergeEntity,
					": predicted Advanced Bonemerge matrix is singular"
				)
				return
			end

			advBoneChildMatrix:Set(childMatrix * predictedInverse)
			-- debugBad(bonemergeEntity, bone, parentMatrix, childMatrix, baselineChildMatrix, output)
			setAdvancedBoneResidual(bonemergeEntity, bone, advBoneChildMatrix)
		else
			output:SetScale(childMatrix:GetScale())
		end
	end,
	ent_composite = function(bonemergeEntity, parentEntity, bone, parentBone, output)
		local bmMatrices = RagdollPoser.Entity:GetMatrices(bonemergeEntity)
		local pMatrices = RagdollPoser.Entity:GetMatrices(parentEntity)

		if bonemergeEntity:GetBoneParent(bone) == -1 then
			local currentMatrix = Matrix()
			currentMatrix:Set(bmMatrices[bone + 1])
			currentMatrix:SetScale(RagdollPoser.Constants.VECTOR_ONE)

			local currentParentTransform = Matrix()
			currentParentTransform:Set(pMatrices[parentBone + 1])
			currentParentTransform:SetScale(RagdollPoser.Constants.VECTOR_ONE)

			local currentLocal = currentParentTransform:GetInverse() * currentMatrix

			local pastMatrix = bonemergeEntity:GetBoneMatrix(bone)
			pastMatrix:SetScale(RagdollPoser.Constants.VECTOR_ONE)

			local pastParentTransform = parentEntity:GetBoneMatrix(parentBone)
			pastParentTransform:SetScale(RagdollPoser.Constants.VECTOR_ONE)

			local pastLocal = pastParentTransform:GetInverse() * pastMatrix

			-- Get the difference between the new offset and current offset
			local delta = currentLocal * pastLocal:GetInverse()
			local existingLocal = Matrix()
			existingLocal:Translate(bonemergeEntity:GetLocalPos())
			existingLocal:Rotate(bonemergeEntity:GetLocalAngles())

			local finalLocal = delta * existingLocal

			output:Identity()
			output:Set(finalLocal)
			output:SetScale(bmMatrices[bone + 1]:GetScale())
		else
			local currentMatrix = bmMatrices[bone + 1]
			output:Identity()
			local client = RagdollPoser.Entity:GetClientFromEntity(bonemergeEntity)
			RagdollPoser.Helpers.GetNonPhysicalBonePose(client, bone, output)
			output:SetScale(currentMatrix:GetScale())
		end
	end,
	ent_bonemerged = function(bonemergeEntity, parentEntity, bone, parentBone, output)
		local bmMatrices = RagdollPoser.Entity:GetMatrices(bonemergeEntity)
		local pmMatrices = RagdollPoser.Entity:GetMatrices(parentEntity)
		local currentMatrix = bmMatrices and bmMatrices[bone + 1]
		local parentMatrix = pmMatrices and pmMatrices[parentBone + 1]

		if not currentMatrix or not parentMatrix then
			output:Identity()
			return
		end

		local localMatrix = parentMatrix:GetInverse() * currentMatrix


		output:Identity()
		output:SetScale(localMatrix:GetScale())
	end
}

---@type table<string, fun(bonemergeEntity: Entity, parentEntity: Entity, bone: integer, output: VMatrix)>
local transformOriginMap = {
	ent_advbonemerge = function(bonemergeEntity, parentEntity, bone, output)
		output:Identity()
		local parentBone = bonemergeEntity:GetBoneParent(bone)
		local bmMatrices = RagdollPoser.Entity:GetMatrices(bonemergeEntity)
		if parentBone >= 0 then
			-- 1. Get transforms
			local currentTransform = Matrix()
			currentTransform:Set(bmMatrices[bone + 1])
			currentTransform:SetScale(RagdollPoser.Constants.VECTOR_ONE)

			local currentParentTransform = Matrix()
			currentParentTransform:Set(bmMatrices[parentBone + 1])
			currentParentTransform:SetScale(RagdollPoser.Constants.VECTOR_ONE)

			local currentLocal = currentParentTransform:GetInverse() * currentTransform

			local pastTransform = bonemergeEntity:GetBoneMatrix(bone)
			pastTransform:SetScale(RagdollPoser.Constants.VECTOR_ONE)

			local pastParentTransform = bonemergeEntity:GetBoneMatrix(parentBone)
			pastParentTransform:SetScale(RagdollPoser.Constants.VECTOR_ONE)

			local pastLocal = pastParentTransform:GetInverse() * pastTransform

			-- Get existing manipulation
			local existingPos = bonemergeEntity:GetManipulateBonePosition(bone)
			local existingAng = bonemergeEntity:GetManipulateBoneAngles(bone)

			-- ManipulateBonePosition is purely in parentBone's space
			-- Since localPos = bindPos + ManipulateBonePosition, and bindPos never changes:
			-- currentLocalPos - pastLocalPos == newManipPos - existingPos
			local posDelta = currentLocal:GetTranslation() - pastLocal:GetTranslation()
			local newManipPos = existingPos + posDelta

			-- ManipulateBoneAngles is in the bone's bind space (localAng = bindAng * ManipulateBoneAngles)
			-- First find bindAng from pastLocal and existingAng:
			local existingRot = Matrix()
			existingRot:SetAngles(existingAng)

			local pastRot = Matrix()
			pastRot:SetAngles(pastLocal:GetAngles())

			local bindRot = pastRot * existingRot:GetInverse()

			-- Now solve bindRot * newManipRot = currentRot:
			local currentRot = Matrix()
			currentRot:SetAngles(currentLocal:GetAngles())

			local newManipRot = bindRot:GetInverse() * currentRot

			output:Identity()
			output:SetTranslation(newManipPos)
			output:SetAngles(newManipRot:GetAngles())
			-- TODO: add scaling checks
		else
			-- Use existing Advanced Bonemerge implementation for transforming from origin to manip space

			local originInfo = bonemergeEntity.AdvBone_BoneInfo and bonemergeEntity.AdvBone_BoneInfo[-1]
			local hasParentBone = originInfo and originInfo.parent and originInfo.parent ~= ""
			local originBone = hasParentBone and parentEntity:LookupBone(originInfo.parent) or nil

			local parentClient = RagdollPoser.Entity:GetClientFromEntity(parentEntity)

			local childMatrix = bmMatrices and bmMatrices[bone + 1]
			local pastChildMat = bonemergeEntity and bonemergeEntity:GetBoneMatrix(bone)

			local curParentMat = originBone and (parentClient and parentClient:GetBoneMatrix(originBone)) or
				(parentClient and parentClient:GetWorldTransformMatrix())
			local pastParentMat = originBone and (parentEntity and parentEntity:GetBoneMatrix(originBone)) or
				(parentEntity and parentEntity:GetWorldTransformMatrix())

			if not curParentMat or not childMatrix or not pastParentMat or not pastChildMat then
				output:Identity()
				return
			end

			-- Build AdvBone's origin manipulation matrix
			local originManip = Matrix()
			originManip:Translate(bonemergeEntity:GetManipulateBonePosition(-1))
			originManip:Rotate(bonemergeEntity:GetManipulateBoneAngles(-1))

			local currentTransform = Matrix()
			currentTransform:Set(childMatrix)
			currentTransform:SetScale(RagdollPoser.Constants.VECTOR_ONE)

			local currentParentTransform = Matrix()
			currentParentTransform:Set(curParentMat)
			currentParentTransform:SetScale(RagdollPoser.Constants.VECTOR_ONE)
			currentParentTransform:Mul(originManip) -- these move the parent transform to our modified origin

			local currentLocal = currentParentTransform:GetInverse() * currentTransform

			local pastTransform = Matrix()
			pastTransform:Set(pastChildMat)
			pastTransform:SetScale(RagdollPoser.Constants.VECTOR_ONE)

			local pastParentTransform = Matrix()
			pastParentTransform:Set(pastParentMat)
			pastParentTransform:SetScale(RagdollPoser.Constants.VECTOR_ONE)
			pastParentTransform:Mul(originManip)

			local pastLocal = pastParentTransform:GetInverse() * pastTransform

			-- Do position deltas
			local existingPos = bonemergeEntity:GetManipulateBonePosition(bone)
			local posDelta = currentLocal:GetTranslation() - pastLocal:GetTranslation()
			local newManipPos = existingPos + posDelta

			local existingAng = bonemergeEntity:GetManipulateBoneAngles(bone)
			local existingRot = Matrix()
			existingRot:SetAngles(existingAng)

			local pastRot = Matrix()
			pastRot:SetAngles(pastLocal:GetAngles())

			-- Get bone manip rotation
			local bindRot = pastRot * existingRot:GetInverse()

			local currentRot = Matrix()
			currentRot:SetAngles(currentLocal:GetAngles())

			-- Bone delta (expands to existingRot * pastRot:GetInverse() * currentRot),
			-- last two means what is the angle offset from the past rot to the current one
			-- and apply that to the bone manip. makes sense
			local newManipRot = bindRot:GetInverse() * currentRot

			output:Identity()
			output:SetTranslation(newManipPos)
			output:SetAngles(newManipRot:GetAngles())
			-- why is this scaling itself again and again?
			output:SetScale(childMatrix:GetScale() / curParentMat:GetScale())
		end
	end,
	ent_composite = function(bonemergeEntity, parentEntity, bone, output)
		output:Identity()
	end,
}


---@param bonemergeEntity Entity
---@param parentEntity Entity
---@param bone integer
function MGR:GetParentBone(bonemergeEntity, parentEntity, bone)
	local class = bonemergeEntity:GetClass()
	local func = parentBoneMap[class]
	local parentBone = parentEntity:LookupBone(bonemergeEntity:GetBoneName(bone))
	if func then
		parentBone = func(bonemergeEntity, parentEntity, bone) or parentBone
	end
	return parentBone
end

---@param bonemergeEntity Entity
---@param bone integer
---@param output VMatrix
function MGR:GetBonemergePose(bonemergeEntity, bone, output)
	-- client entity bone matrices are represented in world space, but we're interested in their offset from the parent entity that they are representing
	-- so let's just get current offsets from the bonemergeEntity and parentEntity

	local parentEntity = bonemergeEntity:GetParent()
	if not IsValid(parentEntity) then
		output:Identity()
		return
	end

	local class = bonemergeEntity:GetClass()
	local boneName = bonemergeEntity:GetBoneName(bone)

	local parentBoneGetter = parentBoneMap[class]
	local parentBone = parentEntity:LookupBone(boneName)
	if parentBoneGetter then
		parentBone = parentBoneGetter(bonemergeEntity, parentEntity, bone)
	end
	local transformer = sendTransformMap[class]
	if parentBone and transformer then
		transformer(bonemergeEntity, parentEntity, bone, parentBone, output)
	else
		-- Reset bone matrix back to identity.
		output:Identity()
		local originFunc = transformOriginMap[class]
		if originFunc then
			originFunc(bonemergeEntity, parentEntity, bone, output)
		end
	end
end

function MGR:IsBonemergeEntity(entity)
	return bonemergeClasses[entity:GetClass()]
end

RagdollPoser.Bonemerge = MGR
