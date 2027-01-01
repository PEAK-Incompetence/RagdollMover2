---@class RGPEntity: Entity
---@field rgp_index integer

---@class ClientEntity: Entity
---@field rgp_isclient true

---[CLIENT]
---
---Stores and displays client representations of server entities
---
---Modify the matrices of the client representation. Then send the
---matrices of the modified result to the server
---
---FIXME: This is still not hot refresh friendly
---
---@class RagdollPoser.Entity
local MGR = RagdollPoser.Entity or {}

---@type Entity[]
MGR.Entities = MGR.Entities or {}
---@type ClientEntity[]
MGR.ClientEntities = MGR.ClientEntities or {}

---@type {[ClientEntity]: Entity}
MGR.ClientToEntity = MGR.ClientToEntity or {}
---@type {[Entity]: ClientEntity}
MGR.EntityToClient = MGR.EntityToClient or {}
---@type {[ClientEntity]: boolean}
MGR.ClientShouldUpdate = MGR.ClientShouldUpdate or {}
---@type {[ClientEntity]: integer}
MGR.ClientBoneCallbacks = MGR.ClientBoneCallbacks or {}
---@type {[Entity]: integer}
MGR.EntityPhysBoneCount = MGR.EntityPhysBoneCount or {}

local GHOST_MOVE_THRESHOLD = 15
local GHOST_STILL_THRESHOLD = 8
local ENTITY_STILL_THRESHOLD = 16
local ENTITY_MOVE_THRESHOLD = 4

MGR._themeProps = MGR._themeProps or {
	ghost = Color(217, 217, 217):ToVector(),
	previewAlphaMoving = GHOST_MOVE_THRESHOLD,
	previewAlphaStatic = GHOST_STILL_THRESHOLD,
	entityAlphaMoving = ENTITY_STILL_THRESHOLD,
	entityAlphaStatic = ENTITY_MOVE_THRESHOLD,
}

local function refreshClientData()
	MGR.ClientEntities = {}
	MGR.ClientToEntity = {}
	MGR.ClientShouldUpdate = {}
	MGR.ClientBoneCallbacks = {}
end

---@type {[Entity]: VMatrix[]}
MGR.EntityMatrices = MGR.EntityMatrices or {}
MGR.EntityRenderBounds = MGR.EntityRenderBounds or {}

local static = CreateClientConVar(
	"ragdollposer_static",
	1,
	true,
	true,
	"If set to 1, client entities will not track their entities. This is useful if you don't want the ragdoll to move around from a set pose.",
	0,
	1
)

local xray = CreateClientConVar(
	"ragdollposer_xray_selection",
	0,
	true,
	true,
	"If set to 1, selected will render in front of all models.",
	0,
	1
)

local doGhost = CreateClientConVar("ragdollposer_do_ghost", 1, true, true,
	"Enable movement preview. If set to 0, then during movement, only the ghost will render without an entity in the way",
	0, 1)

--- @param client ClientEntity
--- @param source Entity
local function copyVisualsToClient(client, source)
	client:SetSkin(source:GetSkin())
	for _, bodyGroup in ipairs(source:GetBodyGroups()) do
		client:SetBodygroup(bodyGroup.id, source:GetBodygroup(bodyGroup.id))
	end

	if source:HasFlexManipulatior() then
		client:SetFlexScale(source:GetFlexScale())
		for i = 0, source:GetFlexNum() - 1 do
			client:SetFlexWeight(i, source:GetFlexWeight(i))
		end
	end

	client:SetRenderMode(source:GetRenderMode())
	client:SetColor(source:GetColor())
end

-- 4x4 Bayer threshold matrix (values 0..15)
local bayer4x4 = {
	{ 0,  8,  2,  10 },
	{ 12, 4,  14, 6 },
	{ 3,  11, 1,  9 },
	{ 15, 7,  13, 5 },
}

-- Create a render target to store the above 4x4 Bayer slop
local checkerRT1 = GetRenderTargetEx(
	"_rt_rgp_ghost1",
	4, 4,
	RT_SIZE_NO_CHANGE,
	MATERIAL_RT_DEPTH_NONE,
	bit.bor(1, 256), -- TEXTUREFLAGS_POINTSAMPLE (1) + TEXTUREFLAGS_NOLOD (256)
	0,
	IMAGE_FORMAT_RGBA8888
)

-- Create a render target to store the above 4x4 Bayer slop
local checkerRT2 = GetRenderTargetEx(
	"_rt_rgp_ghost2",
	4, 4,
	RT_SIZE_NO_CHANGE,
	MATERIAL_RT_DEPTH_NONE,
	bit.bor(1, 256), -- TEXTUREFLAGS_POINTSAMPLE (1) + TEXTUREFLAGS_NOLOD (256)
	0,
	IMAGE_FORMAT_RGBA8888
)

local function initRT(checkerRT, threshold)
	render.PushRenderTarget(checkerRT)
	render.OverrideAlphaWriteEnable(true, true)
	render.Clear(0, 0, 0, 0, false, false)

	for y = 0, 3 do
		for x = 0, 3 do
			-- Opacity threshold: 8 out of 16 pixels = 50% opacity (adjust 1..15 as desired)
			if bayer4x4[y + 1][x + 1] < threshold then
				render.SetViewPort(x, y, 1, 1)
				render.Clear(255, 255, 255, 255, false, false)
			end
		end
	end

	render.SetViewPort(0, 0, ScrW(), ScrH())
	render.OverrideAlphaWriteEnable(false, false)
	render.PopRenderTarget()
end

local function initializeGhostScreens(threshold1, threshold2)
	initRT(checkerRT1, threshold1)
	initRT(checkerRT2, threshold2)
end
initializeGhostScreens(GHOST_STILL_THRESHOLD, ENTITY_STILL_THRESHOLD)


---@param theme Theme
local function updateTheme(theme)
	local gizmoTheme = MGR._themeProps
	gizmoTheme.preview = theme.entity.ghost:ToVector()
	gizmoTheme.previewAlphaMoving = theme.entity.previewAlphaMoving
	gizmoTheme.previewAlphaStatic = theme.entity.previewAlphaStatic
	gizmoTheme.entityAlphaMoving = theme.entity.entityAlphaMoving
	gizmoTheme.entityAlphaStatic = theme.entity.entityAlphaStatic
	initializeGhostScreens(gizmoTheme.previewAlphaStatic, gizmoTheme.entityAlphaStatic)
end
hook.Add("RagdollPoser_Themes_Update", "Entity", updateTheme)

local function preTransformOpacity()
	local gizmoTheme = MGR._themeProps
	initializeGhostScreens(gizmoTheme.previewAlphaMoving, gizmoTheme.entityAlphaMoving)
end
hook.Add("RagdollPoser_Gizmo_PreTransform", "Entity_PreTransformOpacity", preTransformOpacity)

local function postTransformOpacity()
	local gizmoTheme = MGR._themeProps
	initializeGhostScreens(gizmoTheme.previewAlphaStatic, gizmoTheme.entityAlphaStatic)
end
hook.Add("RagdollPoser_Gizmo_PostTransform", "Entity_PostTransformOpacity", postTransformOpacity)

local function selectModeOpacity(state)
	if state then
		preTransformOpacity()
	else
		postTransformOpacity()
	end
end
hook.Add("RagdollPoser_Gizmo_SelectMode", "Entity_SelectModeOpacity", selectModeOpacity)

local checkerMat1 = CreateMaterial("ghost_bayer4x4_mat1", "UnlitGeneric", {
	["$basetexture"] = checkerRT1:GetName(),
	["$alphatest"] = 1,
	["$alphatestreference"] = 0.5,
})

local checkerMat2 = CreateMaterial("ghost_bayer4x4_mat2", "UnlitGeneric", {
	["$basetexture"] = checkerRT2:GetName(),
	["$alphatest"] = 1,
	["$alphatestreference"] = 0.5,
})

local texMatrix = Matrix()

---Check if we're being highlighted in SMH. If we don't check, then
---the whole screen will fill with green.
---
---SMH must exist, otherwise this will just short circuit to false
---@param entity Entity
local function filterSMHHalo(entity)
	return
		SMH
		-- Below checks if we're using the beta or not. Beta replaces SMH.State.Entity with a table instead of the entity itself
		and
		((istable(SMH.State.Entity) and SMH.State.Entity[entity]) or (isentity(SMH.State.Entity) and SMH.State.Entity == entity))
		and SMH.Controller.ShouldHighlight
		and SMH.Controller.ShouldHighlight()
end

local screenVector = Vector(ScrW() * 0.25, ScrH() * 0.25, 1)
---Likely not compatible with other addons that enforce render override
---@param self RGPEntity
local function entityRenderOverride(self, flags)
	if not RagdollPoser.Helpers.EquippedGameUI() or not IsValid(MGR.EntityToClient[self]) then
		self.RenderOverride = nil
		return
	end

	local isMoving = RagdollPoser.Gizmo:IsMoving() or RagdollPoser.Gizmo:IsOperating()
	if not doGhost:GetBool() and isMoving then return end
	if halo.RenderedEntity() == self then return end
	if filterSMHHalo(self) then
		return self:DrawModel(flags)
	end

	-- 1. Map the 4x4 Bayer pattern 1:1 to screen pixels (w / 4, h / 4)
	local w, h = ScrW(), ScrH()
	screenVector[1] = w * 0.25
	screenVector[2] = h * 0.25
	texMatrix:Identity()
	texMatrix:SetScale(screenVector)
	checkerMat2:SetMatrix("$basetexturetransform", texMatrix)

	render.SetStencilEnable(true)
	render.ClearStencil()

	-- Isolate on stencil bit 8 (0x08) so hover halos on bit 1 don't collide
	render.SetStencilWriteMask(0x08)
	render.SetStencilTestMask(0x08)
	render.SetStencilReferenceValue(8)
	render.SetStencilCompareFunction(STENCIL_ALWAYS)
	render.SetStencilPassOperation(STENCIL_REPLACE)
	render.SetStencilFailOperation(STENCIL_KEEP)
	render.SetStencilZFailOperation(STENCIL_KEEP)

	render.OverrideColorWriteEnable(true, false)
	render.OverrideDepthEnable(true, false)

	render.SetMaterial(checkerMat2)
	render.DrawScreenQuadEx(0, 0, w, h)

	render.OverrideDepthEnable(false, false)
	render.OverrideColorWriteEnable(false, false)

	-- 2. Draw ghost with softened contrast modulation to prevent strobing
	render.SetStencilWriteMask(0x00)
	render.SetStencilCompareFunction(STENCIL_EQUAL)
	render.SetStencilPassOperation(STENCIL_KEEP)

	-- Attempt to use any existing render overrides and make them transparent here
	if self.rgp_oldRenderOverride and self.rgp_oldRenderOverride ~= entityRenderOverride then
		self:rgp_oldRenderOverride(flags)
	else
		self:DrawModel(flags)
	end

	render.SetStencilEnable(false)
end

---Display the ghost entity
---@param self ClientEntity
local function clientRenderOverride(self, flags)
	if RagdollPoser.Helpers.EquippedGameUI() then
		-- Draw the entity underneath the ghost
		local entity = MGR.ClientToEntity[self]
		local root = RagdollPoser.Helpers.GetAncestor(entity)

		local constrainedEntities = RagdollPoser.Constraints:GetGraphForEntity(entity)
		local shouldDraw = RagdollPoser.Selection:IsEntitySelected(root)
			or RagdollPoser.Selection:IsEntitySelected(entity)
		if constrainedEntities then
			for _, constrained in ipairs(constrainedEntities.array) do
				if RagdollPoser.Selection:IsEntitySelected(constrained) then
					shouldDraw = true
					break
				end
			end
		end

		-- Only draw if the selected entity is the `root` or has the `root` as its parent.
		if not shouldDraw then
			return
		end

		if IsValid(entity) then
			local transparentFlags = bit.bor(flags, STUDIO_NOSHADOWS, STUDIO_STATIC_LIGHTING, STUDIO_SKIP_DECALS,
				STUDIO_DRAWTRANSLUCENTSUBMODELS)

			copyVisualsToClient(self, entity)
			local isMoving = RagdollPoser.Gizmo:IsMoving() or RagdollPoser.Gizmo:IsOperating()
			if not doGhost:GetBool() and isMoving then return self:DrawModel(flags) end

			-- 1. Map the 4x4 Bayer pattern 1:1 to screen pixels (w / 4, h / 4)
			local w, h = ScrW(), ScrH()
			screenVector[1] = w * 0.25
			screenVector[2] = h * 0.25
			texMatrix:Identity()
			texMatrix:SetScale(screenVector)
			checkerMat1:SetMatrix("$basetexturetransform", texMatrix)

			render.SetStencilEnable(true)
			render.ClearStencil()

			-- Isolate on stencil bit 8 (0x08) so hover halos on bit 1 don't collide
			render.SetStencilWriteMask(0x08)
			render.SetStencilTestMask(0x08)
			render.SetStencilReferenceValue(8)
			render.SetStencilCompareFunction(STENCIL_ALWAYS)
			render.SetStencilPassOperation(STENCIL_REPLACE)
			render.SetStencilFailOperation(STENCIL_KEEP)
			render.SetStencilZFailOperation(STENCIL_KEEP)

			render.OverrideColorWriteEnable(true, false)
			render.OverrideDepthEnable(true, false)

			render.SetMaterial(checkerMat1)
			render.DrawScreenQuadEx(0, 0, w, h)

			render.OverrideDepthEnable(false, false)
			render.OverrideColorWriteEnable(false, false)

			-- 2. Draw ghost with softened contrast modulation to prevent strobing
			render.SetStencilWriteMask(0x00)
			render.SetStencilCompareFunction(STENCIL_EQUAL)
			render.SetStencilPassOperation(STENCIL_KEEP)

			local r, g, b = MGR._themeProps.preview:Unpack()
			local er, eg, eb = entity:GetColor():ToVector():Unpack()
			render.SetColorModulation(r * er, g * eg, b * eb)
			cam.IgnoreZ(xray:GetBool())
			self:DrawModel(transparentFlags)
			cam.IgnoreZ(false)
			render.SetColorModulation(1, 1, 1)

			render.SetStencilEnable(false)
		end
	end
end

-- We want these entities to move
local noShadowList = {
	ent_peplus = true,
	prop_effect = true,
}

-- Don't do the shadow check with these
-- guys
local shadowFilter = {
	prop_ragdoll = true,
	prop_physics = true,
	prop_dynamic = true
}

local function checkShadowDisabled(entity)
	-- Entities without a shadow don't update immediately (prop_effect), so detect that and set our placement
	return entity:IsEffectActive(EF_NOSHADOW) and not shadowFilter[entity:GetClass()] and
		(not IsValid(entity:GetParent()) or noShadowList[entity:GetClass()])
end

local staticMatrix = Matrix()
local modelScaleVector = Vector()

---@param self ClientEntity
---@param numbones integer
---@param staticProp boolean? Only called from explicitly
local function clientBoneManipulator(self, numbones, staticProp)
	local shouldUpdate = MGR.ClientShouldUpdate[self]
	local entity = MGR.ClientToEntity[self]
	local matrixSet = MGR.EntityMatrices[entity]
	local renderBounds = MGR.EntityRenderBounds[entity]
	local static = static:GetBool()
	local isMoving = RagdollPoser.Gizmo:IsMoving() or RagdollPoser.Gizmo:IsOperating()
	local mdlScale = entity:GetModelScale() or 1
	modelScaleVector:SetUnpacked(mdlScale, mdlScale, mdlScale)

	if not matrixSet then
		return
	end
	for b = 0, numbones - 1 do
		local m = matrixSet[b + 1]
		if not ismatrix(m) then
			m = Matrix()
			matrixSet[b + 1] = m
		end
		if shouldUpdate or (not static and not isMoving) then
			entity:CopyBoneMatrix(b, m)
			renderBounds[1], renderBounds[2] = entity:GetRenderBounds()
			if checkShadowDisabled(entity) or RagdollPoser.Helpers.CheckBrush(entity) then
				m:SetTranslation(entity:GetPos())
				m:SetAngles(entity:GetAngles())
			end
		end

		local name = self:GetBoneName(b)
		if m then
			if staticProp then
				self:SetPos(m:GetTranslation())
				self:SetAngles(m:GetAngles())
				staticMatrix:Set(m)
				staticMatrix:SetTranslation(vector_origin)
				staticMatrix:SetAngles(angle_zero)
				-- TODO: Model scale support for gizmo transformations
				staticMatrix:Scale(modelScaleVector)
				self:EnableMatrix("RenderMultiply", staticMatrix)
				self:DestroyShadow()
			elseif name ~= "__INVALIDBONE__" then
				self:SetBoneMatrix(b, m)
			end
		end
	end
	if not static and not isMoving then
		RagdollPoser.Gizmo:SetTransformFromSelection(RagdollPoser.Selection:GetSelection())
	end
	MGR.ClientShouldUpdate[self] = false

	local m = matrixSet[1]
	if m then
		-- If we don't set this, then the render bounds won't update to our current position
		self:SetPos(m:GetTranslation())
	end
	self:SetRenderBounds(renderBounds[1], renderBounds[2])
end

---@type ClientEntity[]
MGR.StaticProps = MGR.StaticProps or {}
local function updateStaticProps()
	local staticProps = MGR.StaticProps
	for i = 1, #staticProps do
		local clientProp = staticProps[i] --[[@as ClientEntity]]
		MGR:ExposeBones(clientProp)
		clientBoneManipulator(clientProp, 1, true)
	end
end
hook.Remove("PreDrawOpaqueRenderables", "RagdollPoser_Entity_StaticProps")
hook.Remove("Think", "RagdollPoser_Entity_StaticProps")
hook.Remove("Tick", "RagdollPoser_Entity_StaticProps")
hook.Add("PreDrawOpaqueRenderables", "RagdollPoser_Entity_StaticProps", updateStaticProps)

function MGR:CreateEntities()
	for _, client in ipairs(self.ClientEntities) do
		if IsValid(client) then
			client.RenderOverride = nil
			client:RemoveCallback("BuildBonePositions", self.ClientBoneCallbacks[client])
			client:Remove()
			self.ClientToEntity[client] = nil
			self.ClientShouldUpdate[client] = nil
		end
	end
	refreshClientData()
	self.StaticProps = {}

	local dirties = {}
	for i, entity in ipairs(self.Entities) do
		---@cast entity RGPEntity
		if not IsValid(entity) or entity:IsMarkedForDeletion() then
			dirties[i] = entity
			continue
		end
		self.EntityMatrices[entity] = {}
		local min, max = entity:GetRenderBounds()
		self.EntityRenderBounds[entity] = { min, max }

		local client = ents.CreateClientProp()
		---@cast client ClientEntity
		client:SetModel(entity:GetModel()) ---@diagnostic disable-line: param-type-mismatch
		client:SetupBones()
		client:InvalidateBoneCache()
		client:Spawn()

		entity.rgp_oldRenderOverride = entity.RenderOverride
		entity.RenderOverride = entityRenderOverride
		client.RenderOverride = clientRenderOverride
		client:SetPos(entity:GetPos())

		self.ClientToEntity[client] = entity
		self.ClientShouldUpdate[client] = true
		self.EntityToClient[entity] = client
		entity:SetupBones()
		self.ClientBoneCallbacks[client] = client:AddCallback("BuildBonePositions", clientBoneManipulator)
		local modelInfo = util.GetModelInfo(entity:GetModel())
		-- 11/30/2026: ModelInfo goes nil for a certain model class of bonemerged items.
		-- Which one?
		local isStaticProp = modelInfo and modelInfo.StaticProp
		-- Force brushes like func_door with a bone count of 1 (when they have none)
		-- so that the rest of the system can move the gizmo around
		local doStatic = isStaticProp or RagdollPoser.Helpers.CheckBrush(entity)
		if doStatic then
			-- Static props bone manipulators build bone positions, so we get hook to do that for us.
			table.insert(self.StaticProps, client)
		end
		local boneCount = doStatic and 1 or entity:GetBoneCount()
		clientBoneManipulator(client, boneCount, true)

		entity.rgp_index = i

		client.rgp_isclient = true

		table.insert(self.ClientEntities, client)
	end

	if dirties[1] then
		for dirty, _ in SortedPairs(dirties, true) do
			table.remove(self.Entities, dirty)
		end
	end
end

---Helper function which calls SetupBones and InvalidateBoneCache to show invisible bones
---@param entity Entity
function MGR:ExposeBones(entity)
	if IsValid(entity) then
		entity:SetupBones()
		entity:InvalidateBoneCache()
	end
end

hook.Remove("EntityRemoved", "RagdollPoser_Entity_EntityRemoved")
hook.Add("EntityRemoved", "RagdollPoser_Entity_EntityRemoved", function(ent, fullUpdate)
	if fullUpdate then
		return
	end

	---@cast ent RGPEntity
	if IsValid(MGR.EntityToClient[ent]) then
		table.remove(MGR.Entities, ent.rgp_index)
		MGR.EntityToClient[ent]:Remove()
		MGR.EntityRenderBounds[ent] = nil
		MGR:RefreshEntities(MGR.Entities)
		hook.Run("RagdollPoser_Entity_PostRefresh", MGR.EntityToClient)
	end
end)

---Bone indices for the matrices are offset by 1, i.e.
---
---```lua
---	local matrices = RagdollPoser.Entity:GetMatrices(entity)
---	local matrix = matrices[b + 1]
---```
---@param entity Entity
---@return VMatrix[] entityMatrices
function MGR:GetMatrices(entity)
	return self.EntityMatrices[entity]
end

---
---
---@param entity Entity
function MGR:UpdateRenderBounds(entity)
	local renderBounds = self.EntityRenderBounds[entity]
	if renderBounds then
		renderBounds[1], renderBounds[2] = entity:GetRenderBounds()
	end
end


---Bone indices for the matrices are offset by 1, i.e.
---
---```lua
---	local matrices = RagdollPoser.Entity:GetMatrices(client)
---	local matrix = matrices[b + 1]
---```
---@param client ClientEntity
---@return VMatrix[] clientMatrices
function MGR:GetMatricesFromClient(client)
	return self.EntityMatrices[self.ClientToEntity[client]]
end

---Get all entities of the selected assembly
---@param entities Entity[]
function MGR:RefreshEntities(entities)
	hook.Run("RagdollPoser_Entity_PreRefresh", self.ClientToEntity)

	self.Entities = entities
	self:CreateEntities()

	for entity, client in pairs(self.EntityToClient) do
		if not IsValid(client) then
			self.EntityToClient[entity] = nil
		end
	end
end

---@param client ClientEntity
---@return Entity entity
function MGR:GetEntityFromClient(client)
	return self.ClientToEntity[client]
end

---@param entity Entity
---@return ClientEntity client
function MGR:GetClientFromEntity(entity)
	return self.EntityToClient[entity]
end

---@return Entity[] entities
function MGR:GetEntities()
	return self.Entities
end

---@return Entity[] clients
function MGR:GetClientEntities()
	return self.ClientEntities
end

---@param entity Entity
function MGR:UpdateEntity(entity)
	local client = self.EntityToClient[entity]
	if client and IsValid(client) then
		self.ClientShouldUpdate[client] = true
		clientBoneManipulator(client, client:GetBoneCount())
	end
end

--- Assume we are in the receiving process
---@return NetworkedConstraint[]
local function readConstraints()
	---@type NetworkedConstraint[]
	local networkedConstraints = {}
	local count = net.ReadUInt(RagdollPoser.ConstraintBits)
	for i = 1, count do
		local type = net.ReadUInt(RagdollPoser.ConstraintTypeBits) -- Type
		local name = net.ReadString()                        -- Name
		local state = net.ReadTable()                        -- State
		networkedConstraints[i] = {
			Type = type,
			Name = name,
			State = state, ---@diagnostic disable-line
		}
	end
	return networkedConstraints
end

-- After receiving entity info, create `prop_dynamic` clones of the given entities,
-- move it and copy the pose of the ragdoll, and either
-- a) stay put, or
-- b) track the ragdoll pose

local function sendAssemblyInfo()
	local ent = net.ReadEntity()
	local bone = net.ReadUInt(RagdollPoser.Constants.MAX_BONE_BITS)
	local count = net.ReadUInt(RagdollPoser.Constants.MAX_ENTITY_LIST_BITS)
	---@type Entity[]
	local entities = {}
	local constraintCount = 0
	---@type table<Entity, NetworkedConstraint[]>
	local entityConstraints = {}
	for i = 1, count do
		local e = net.ReadEntity()
		entities[i] = e
		local hasConstraint = net.ReadBool()
		if hasConstraint then
			constraintCount = constraintCount + 1
			entityConstraints[e] = readConstraints()
		end
	end

	if constraintCount > 0 then
		RagdollPoser.Constraints:SetConstraints(entityConstraints)
	end

	if IsValid(ent) and bone then
		MGR:RefreshEntities(entities)
		hook.Run("RagdollPoser_Entity_PostRefresh", MGR.EntityToClient)
		local selection = RagdollPoser.Selection:GetSelection()
		if selection[#selection] ~= ent then
			RagdollPoser.Selection:ResetFilter()
			RagdollPoser.Selection:SelectOne(bone, MGR.EntityToClient[ent], false)
		end
	else
		MGR:RefreshEntities(entities)
		hook.Run("RagdollPoser_Entity_PostRefresh", MGR.EntityToClient)
		RagdollPoser.Selection:Unselect()
	end
end
RagdollPoser.Networking.DefineReceiver("SendAssemblyInfo", sendAssemblyInfo)

---@param entity Entity
---@return integer physBoneCount
function MGR:GetPhysBoneCount(entity)
	local model = entity:GetModel()
	return self.EntityPhysBoneCount[model]
end

local function getPhysBoneCount(len, ply)
	local entity = net.ReadEntity()
	local count = net.ReadUInt(RagdollPoser.Constants.MAX_PHYSBONE_BITS)
	if IsValid(entity) then
		local model = entity:GetModel()

		if model and not MGR.EntityPhysBoneCount[model] then
			MGR.EntityPhysBoneCount[model] = count
			RagdollPoser.Bones:ReportModel(entity, model)
		end
	end
end
RagdollPoser.Networking.DefineReceiver("EntityPhysBoneCount", getPhysBoneCount)

for _, ent in ipairs(ents.GetAll()) do
	---@cast ent Entity|ClientEntity
	if ent.rgp_isclient then
		ent:Remove()
	end
end

function MGR:Reset()
	for _, client in ipairs(self.ClientEntities) do
		if IsValid(client) then
			client.RenderOverride = nil
			client:RemoveCallback("BuildBonePositions", self.ClientBoneCallbacks[client])
			client:Remove()
			self.ClientToEntity[client] = nil
			self.ClientShouldUpdate[client] = nil
		end
	end
	refreshClientData()
end

MGR:Reset()

RagdollPoser.Entity = MGR
