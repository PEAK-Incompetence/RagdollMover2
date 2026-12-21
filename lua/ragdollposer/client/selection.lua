---@alias SelectionEvenIndex ClientEntity
---@alias SelectionOddIndex integer

---@alias Selection (SelectionEvenIndex|SelectionOddIndex)[]
---@alias SelectedEntities table<ClientEntity, true>

---Entity bone pair. The iteration is as follows
---
---```lua
--- for i = 1, 4, 2 do
---     local bone = entityBonePairs[i]
---     local entity = entityBonePairs[i+1]
--- end
---```
---@type Selection
local entityBonePairs = {}

---@type SelectedEntities
local selectedEntities = {}

---Entity bone pair set, so that we don't transform a bone more than once
local entitySelectedBones = {}

local MAX_BONE_COLLISION = RagdollPoser.Constants.MAX_BONE_COLLISION ^ 2

---[CLIENT]
---
---System for the currently selected bones and affiliated entities
---
---@class RagdollPoser.Selection
local MGR = {
	_enabled = false,
	_wasOnBone = false,

	_dragX = -1,
	_dragY = -1,

	_busy = false,
	_refreshing = false,

	-- Set the filter to a BoneType to ignore certain bones from selection
	---@type BoneType|boolean
	_filter = false,
}

---@enum SelectType
MGR.Type = {
	Box = 0,
	Draw = 1,
}

function MGR:StartDrag(x, y)
	self._dragX = x
	self._dragY = y

	self.polygonPoints = {
		{ x = x, y = y },
	}
end

function MGR:EndDrag()
	self._dragX = -1
	self._dragY = -1
end

---@param bone integer
---@param entity ClientEntity
---@param accumulate boolean
function MGR:SelectOne(bone, entity, accumulate)
	RagdollPoser.Log("selected", bone, entity)
	-- Accumulate selections if we want to manipulate them all at once

	entitySelectedBones[entity] = entitySelectedBones[entity] or {}
	local boneType = self._filter and RagdollPoser.Bones:GetBoneType(entity, bone)
	if boneType and self._filter ~= boneType then
		return
	end

	if accumulate then
		if not entitySelectedBones[entity][bone] then
			local count = #entityBonePairs + 1
			entityBonePairs[count] = bone
			entityBonePairs[count + 1] = entity
			entitySelectedBones[entity][bone] = true
			selectedEntities[entity] = true
		end
	else
		selectedEntities = {}
		entitySelectedBones = {
			[entity] = {},
		}
		entityBonePairs = { bone, entity }
		entitySelectedBones[entity][bone] = true
		selectedEntities[entity] = true
	end

	RagdollPoser.Bonemerge:AddParentConstraints(RagdollPoser.Entity:GetEntityFromClient(entity))
	hook.Run("RagdollPoser_Selection_Selected", entityBonePairs, selectedEntities)
end

function MGR:SetSelection(selection)
	local selectedEntities = {}
	for i = 1, #selection - 1, 2 do
		local entity = selection[i + 1]
		if not selectedEntities[entity] then
			selectedEntities[entity] = true
		end
		RagdollPoser.Bonemerge:AddParentConstraints(RagdollPoser.Entity:GetEntityFromClient(entity))
	end
	entityBonePairs = selection

	hook.Run("RagdollPoser_Selection_Selected", entityBonePairs, selectedEntities)
end

---@param selection Selection
function MGR:SelectGroup(selection, accumulate)
	if not accumulate then
		entityBonePairs = {}
		entitySelectedBones = {}
		selectedEntities = {}
	end
	local count = accumulate and #entityBonePairs or 0
	local j = 0
	for i = 1, #selection - 1, 2 do
		local bone, entity = selection[i], selection[i + 1]
		---@cast bone integer
		---@cast entity ClientEntity
		local boneType = self._filter and RagdollPoser.Bones:GetBoneType(entity, bone)
		if boneType and self._filter ~= boneType then
			continue
		end

		entitySelectedBones[entity] = entitySelectedBones[entity] or {}
		selectedEntities[entity] = true
		if not entitySelectedBones[entity][bone] then
			j = j + 1
			entityBonePairs[count + j] = bone
			entityBonePairs[count + j + 1] = entity
			j = j + 1
			RagdollPoser.Bonemerge:AddParentConstraints(RagdollPoser.Entity:GetEntityFromClient(entity))
			entitySelectedBones[entity][bone] = true
		end
	end

	hook.Run("RagdollPoser_Selection_Selected", entityBonePairs, selectedEntities)
end

function MGR:ResetFilter()
	self._filter = false
end

function MGR:GetSelection()
	return entityBonePairs
end

function MGR:Unselect()
	entityBonePairs = {}
	hook.Run("RagdollPoser_Selection_Selected", entityBonePairs, selectedEntities)
end

---Temporary list for refreshing entities when re-deploying the tool
local entityIndices = {}
hook.Add("RagdollPoser_Entity_PreRefresh", "Selection", function(clientToEntity)
	for i = 2, #entityBonePairs, 2 do
		local entity = clientToEntity[entityBonePairs[i]]
		table.insert(entityIndices, entity)
		table.insert(entityIndices, i)
	end
	MGR:SetRefreshing(true)
end)

hook.Add("RagdollPoser_Entity_PostRefresh", "Selection", function(entityToClient)
	for i = 1, #entityIndices - 1, 2 do
		local client = entityToClient[entityIndices[i]]
		-- If the entity we're selecting is about to be removed, then stop refresh
		if client and client:IsMarkedForDeletion() then
			entityBonePairs = {}
			break
		end
		entityBonePairs[entityIndices[i + 1]] = client
	end
	entityIndices = {}
	hook.Run("RagdollPoser_Selection_Selected", entityBonePairs, selectedEntities)
	MGR:SetRefreshing(false)
end)

function MGR:SetRefreshing(state)
	self._refreshing = state
end

function MGR:IsRefreshing()
	return self._refreshing
end

function MGR:GetEnabled()
	return self._enabled
end

---@param enabled boolean
function MGR:SetEnabled(enabled)
	MGR:SetWasOnBone(false)
	self._enabled = enabled
end

function MGR:IsBusy()
	return self._busy
end

function MGR:SetBusy(busy)
	self._busy = busy
end

function MGR:WasOnBone()
	return self._wasOnBone
end

---@param entity Entity
---@return boolean
function MGR:IsEntitySelected(entity)
	local client = RagdollPoser.Entity:GetClientFromEntity(entity)
	return selectedEntities[client]
end

---@param client ClientEntity
---@return boolean
function MGR:IsClientEntitySelected(client)
	return selectedEntities[client]
end

---@param state boolean
function MGR:SetWasOnBone(state)
	self._wasOnBone = state
end

---@param x integer
---@param y integer
---@param tx integer
---@param ty integer
function MGR:RaycastBone(x, y, tx, ty)
	local dist = math.abs((x - tx) ^ 2 + (y - ty) ^ 2)
	return dist < MAX_BONE_COLLISION
end

local min, max = math.min, math.max
---Find the distance from a point to a line **segment**
---@param x0 integer mouse x
---@param y0 integer mouse y
---@param x1 integer bone1 x
---@param y1 integer bone1 y
---@param x2 integer bone2 x
---@param y2 integer bone2 y
function MGR:RaycastBoneLine(x0, y0, x1, y1, x2, y2)
	local dx = x2 - x1
	local dy = y2 - y1
	local Lsq = dx ^ 2 + dy ^ 2
	if Lsq == 0 then
		-- Rather than choosing between two points, don't choose at all
		return false
	end
	local t = ((x0 - x1) * dx + (y0 - y1) * dy) / Lsq
	-- TODO: Test other selection radii at different resolutions and find line of best fit
	-- x = 24 => y = 0.25 at 1080p
	-- Prevents double selecting the bone itself and the line segment that the bone encompasses
	local offset = 0.3
	local tClamped = max(offset, min(1 - offset, t))
	local xc = x1 + tClamped * dx
	local yc = y1 + tClamped * dy
	local distSq = (x0 - xc) ^ 2 + (y0 - yc) ^ 2

	return distSq < MAX_BONE_COLLISION
end

function MGR:GetSelectedEntities()
	return selectedEntities
end

local matrix = Matrix()
---@type Selection
local selectionBuffer = {}
---@param x integer
---@param y integer
local function getBones(x, y)
	selectionBuffer = {}
	local clients = RagdollPoser.Entity:GetClientEntities()
	local bones = RagdollPoser.Bones
	local boneTypes = bones.BoneType
	for _, client in ipairs(clients) do
		if RagdollPoser.Gizmo:GetDrawSelected() and not selectedEntities[client] then
			continue
		end

		local visibleBoneSet = RagdollPoser.Renderer:GetVisibleBones(client)
		RagdollPoser.Entity:ExposeBones(client)
		for b = 0, client:GetBoneCount() - 1 do
			if client:GetBoneName(b) == "__INVALIDBONE__" then
				continue
			end
			local boneType = bones:GetBoneType(client, b)
			if boneType == boneTypes.Procedural then
				continue
			end
			if MGR._filter and MGR._filter ~= boneType then
				continue
			end

			client:CopyBoneMatrix(b, matrix)
			local screenData = visibleBoneSet[b]
			if not screenData then
				continue
			end
			local tx, ty = screenData[1], screenData[2]
			local onBone = MGR:RaycastBone(x, y, tx, ty)

			local childSelected = false
			for _, childBone in ipairs(client:GetChildBones(b)) do
				local childScreenData = visibleBoneSet[childBone]
				if
					not onBone
					and not childSelected
					and childScreenData
					and MGR:RaycastBoneLine(x, y, tx, ty, childScreenData[1], childScreenData[2])
				then
					MGR:SetWasOnBone(true)
					table.insert(selectionBuffer, b)
					table.insert(selectionBuffer, client)
					childSelected = true
				end
			end
			if screenData and onBone then
				MGR:SetWasOnBone(true)
				table.insert(selectionBuffer, b)
				table.insert(selectionBuffer, client)
			end
		end
	end
end

---@param selection Selection
---@param callback fun(bone: integer, entity: Entity, multiselect: boolean)
local function handleMultipleBones(selection, callback)
	gui.EnableScreenClicker(true)
	local entities = {}
	for i = 1, #selection - 1, 2 do
		local bone, entity = selection[i], selection[i + 1]
		---@cast bone integer
		---@cast entity Entity
		if not entities[entity] then
			entities[entity] = {}
		end
		table.insert(entities[entity], bone)
	end
	local menu = DermaMenu()
	for entity, bones in pairs(entities) do
		local submenu = menu:AddSubMenu(entity:GetModel())
		for _, bone in ipairs(bones) do
			local option = submenu:AddOption(entity:GetBoneName(bone), function()
				callback(bone, entity, input.IsShiftDown())
			end)

			function option:TestHover()
				hook.Run("RagdollPoser_Selection_Hover", bone, entity)
			end
		end
	end

	function menu:OnRemove()
		MGR:SetBusy(false)
		gui.EnableScreenClicker(false)
	end

	menu:Open()
	RagdollPoser.UI:OffsetMenu(menu)
end

local function onLeftClickDown(x, y, tr)
	if not MGR:GetEnabled() then
		return
	end
	if MGR:IsBusy() then
		return
	end
	if not RagdollPoser.UI:IsHoveringWorld() then
		return
	end

	-- If we were on a bone, then set wasOnBone = true
	getBones(x, y)
	if #selectionBuffer == 0 then
		-- Start selecting bones in a box
		MGR:StartDrag(x, y)
	end
end

local minLassoPointDistanceSq = 10 * 10
local function appendLassoPoint(points, x, y)
	local lastPoint = points[#points]
	local dx = x - lastPoint.x
	local dy = y - lastPoint.y
	if dx * dx + dy * dy > 0 then
		points[#points + 1] = { x = x, y = y }
	end
end

local function drawLasso(points, cursorX, cursorY)
	local lastPoint = points[#points]
	local dx = cursorX - lastPoint.x
	local dy = cursorY - lastPoint.y
	if dx * dx + dy * dy > minLassoPointDistanceSq then
		appendLassoPoint(points, cursorX, cursorY)
		lastPoint = points[#points]
		dx = cursorX - lastPoint.x
		dy = cursorY - lastPoint.y
	end

	local hasCursorPoint = dx * dx + dy * dy > 0
	local pointCount = #points + (hasCursorPoint and 1 or 0)
	if pointCount < 2 then
		return
	end

	local function getPoint(index)
		if hasCursorPoint and index == pointCount then
			return cursorX, cursorY
		end
		local point = points[index]
		return point.x, point.y
	end

	if pointCount >= 3 then
		local minY, maxY
		for i = 1, pointCount do
			local _, y = getPoint(i)
			minY = minY and min(minY, y) or y
			maxY = maxY and max(maxY, y) or y
		end

		local intersections = {}
		surface.SetDrawColor(255, 255, 0, 64)
		for scanY = math.floor(minY), math.ceil(maxY) - 1 do
			local sampleY = scanY + 0.5
			for i = #intersections, 1, -1 do
				intersections[i] = nil
			end
			for i = 1, pointCount do
				local nextIndex = i % pointCount + 1
				local x1, y1 = getPoint(i)
				local x2, y2 = getPoint(nextIndex)
				if (y1 <= sampleY and y2 > sampleY) or (y2 <= sampleY and y1 > sampleY) then
					intersections[#intersections + 1] = x1 + (sampleY - y1) * (x2 - x1) / (y2 - y1)
				end
			end

			table.sort(intersections)
			for i = 1, #intersections - 1, 2 do
				local left = math.floor(intersections[i])
				local right = math.ceil(intersections[i + 1])
				if right > left then
					surface.DrawRect(left, scanY, right - left, 1)
				end
			end
		end
	end

	surface.SetDrawColor(255, 255, 0, 200)
	for i = 1, pointCount - 1 do
		local x1, y1 = getPoint(i)
		local x2, y2 = getPoint(i + 1)
		surface.DrawLine(x1, y1, x2, y2)
	end
	if pointCount >= 3 then
		local x1, y1 = getPoint(pointCount)
		local x2, y2 = getPoint(1)
		surface.DrawLine(x1, y1, x2, y2)
	end
end

local function pointInLasso(x, y, points)
	local pointCount = #points
	if pointCount < 3 then
		return false
	end

	local inside = false
	local previous = points[pointCount]
	for i = 1, pointCount do
		local current = points[i]
		local dx = current.x - previous.x
		local dy = current.y - previous.y
		local lengthSq = dx * dx + dy * dy
		if lengthSq > 0 then
			local t = ((x - previous.x) * dx + (y - previous.y) * dy) / lengthSq
			t = max(0, min(1, t))
			local nearestX = previous.x + t * dx
			local nearestY = previous.y + t * dy
			if (x - nearestX) ^ 2 + (y - nearestY) ^ 2 <= 0.25 then
				return true
			end
		end

		if (current.y > y) ~= (previous.y > y) then
			local intersectionX = current.x + (y - current.y) * (previous.x - current.x)
				/ (previous.y - current.y)
			if x < intersectionX then
				inside = not inside
			end
		end
		previous = current
	end

	return inside
end

---@type fun(xi: integer, yi: integer, xf: integer, yf: integer)
local selectionDrawFuncs = {
	[MGR.Type.Box] = function(xi, yi, xf, yf, points)
		local x, y = xi, yi
		local width = xf - xi
		if xi > xf then
			x = xf
			width = xi - xf
		end
		local height = yf - yi
		if yi > yf then
			y = yf
			height = yi - yf
		end

		surface.DrawRect(x, y, width, height)
	end,
	[MGR.Type.Draw] = function(xi, yi, xf, yf, points)
		drawLasso(points, xf, yf)
	end,
}

function MGR:DrawSelect()
	if self._dragX > -1 then
		local selectType = GetConVar("ragdollposer_selection_type")
		local selectionDrawer = selectionDrawFuncs[selectType:GetInt()]
		local x, y = input.GetCursorPos()
		if selectionDrawer then
			surface.SetDrawColor(255, 255, 0, 64)
			draw.NoTexture()
			selectionDrawer(self._dragX, self._dragY, x, y, self.polygonPoints)
		end
	end
end

---When a point on the screen is encompassed by the area selection functions below, then
---add it to the selection buffer
---@type fun(x: integer, y: integer, xi: integer, yi: integer, xf: integer, yf: integer): boolean
local selectionFuncs = {
	[MGR.Type.Box] = function(x, y, xi, yi, xf, yf)
		local xCheck, yCheck
		if xi < xf then
			xCheck = xi <= x and x <= xf
		else
			xCheck = xi >= x and x >= xf
		end
		if yi < yf then
			yCheck = yi <= y and y <= yf
		else
			yCheck = yi >= y and y >= yf
		end

		return xCheck and yCheck
	end,
	[MGR.Type.Draw] = function(x, y, xi, yi, xf, yf, points)
		---Lasso methods were slopped up by GPT Luna 6, using the following Blender source code
		---https://github.com/blender/blender/blob/86caa76531cdae15431053aedb65e065c30f7df1/source/blender/blenlib/intern/lasso_2d.cc
		return points and pointInLasso(x, y, points) or false
	end,
}

function MGR:SelectArea(selectType, xi, yi, xf, yf, points)
	local selectionFunc = selectionFuncs[selectType]

	for client, boneSet in pairs(RagdollPoser.Renderer:GetAllVisibleBones()) do
		for bone, screenInfo in pairs(boneSet) do
			if selectionFunc and selectionFunc(screenInfo[1], screenInfo[2], xi, yi, xf, yf, points) then
				local count = #selectionBuffer + 1
				selectionBuffer[count] = bone
				selectionBuffer[count + 1] = client
			end
		end
	end
end

local function onLeftClickUp(x, y, tr)
	if not MGR:GetEnabled() then
		return
	end

	-- If we were on the gizmo on leftclickdown and we're now on it, then accept input
	-- If our mouse was on a bone, and we're still on the same bone, select it
	-- Otherwise, finish selection
	if MGR:WasOnBone() and not MGR:IsBusy() then
		getBones(x, y)
		if #selectionBuffer > 2 then
			if not input.IsShiftDown() then
				MGR:SetBusy(true)
				handleMultipleBones(selectionBuffer, function(bone, entity, multiselect)
					MGR:SelectOne(bone, entity, multiselect)
				end)
			else
				MGR:SelectGroup(selectionBuffer, input.IsShiftDown())
			end
		else
			local bone = selectionBuffer[1]
			local entity = selectionBuffer[2]
			---@cast bone SelectionOddIndex
			---@cast entity SelectionEvenIndex
			if bone and entity then
				MGR:SelectOne(bone, entity, input.IsShiftDown())
			end
		end
		MGR:SetWasOnBone(false)
	elseif MGR._dragX > -1 then
		selectionBuffer = {}
		local selectType = GetConVar("ragdollposer_selection_type")
		-- do drag select
		local x, y = input.GetCursorPos()
		if selectType:GetInt() == MGR.Type.Draw then
			appendLassoPoint(MGR.polygonPoints, x, y)
		end
		MGR:SelectArea(selectType:GetInt(), MGR._dragX, MGR._dragY, x, y, MGR.polygonPoints)
		if #selectionBuffer >= 2 then
			MGR:SelectGroup(selectionBuffer, input.IsShiftDown())
		end
		MGR:EndDrag()
	end
end

hook.Add("RagdollPoser_Input_LeftClickDown", "Select", onLeftClickDown)
hook.Add("RagdollPoser_Input_LeftClickUp", "Select", onLeftClickUp)

local function onRightClickDown(x, y, tr)
	if not MGR:GetEnabled() then
		return
	end
	if MGR:IsBusy() then
		return
	end

	getBones(x, y)
end

local function onRightClickUp(x, y, tr)
	if not MGR:GetEnabled() then
		return
	end
	-- If we were on the gizmo on leftclickdown and we're now on it, then accept input
	-- If our mouse was on a bone, and we're still on the same bone, select it
	-- Otherwise, finish selection
	if MGR:WasOnBone() and not MGR:IsBusy() then
		getBones(x, y)
		if #selectionBuffer > 2 then
			MGR:SetBusy(true)
			handleMultipleBones(selectionBuffer, function(bone, entity, multiselect)
				timer.Simple(0, function()
					RagdollPoser.UI:ContextMenu(entity, bone, true)
				end)
			end)
		else
			local bone = selectionBuffer[1]
			local entity = selectionBuffer[2]
			---@cast bone SelectionOddIndex
			---@cast entity SelectionEvenIndex
			timer.Simple(0, function()
				RagdollPoser.UI:ContextMenu(entity, bone, true)
			end)
		end
		MGR:SetWasOnBone(false)
	end
end

hook.Add("RagdollPoser_Input_RightClickDown", "Selection_Menu", onRightClickDown)
hook.Add("RagdollPoser_Input_RightClickUp", "Selection_Menu", onRightClickUp)

RagdollPoser.Networking.UpdateSelectedBone = RagdollPoser.Networking.DefineSender("UpdateSelectedBone")
hook.Add("RagdollPoser_Selection_Selected", "UpdateSelectedBone", function(selection, selectedEntities)
	local count = #selection
	if count > 0 then
		RagdollPoser.Networking.UpdateSelectedBone()
		local selectedBone, selectedEntity = selection[count - 1], selection[count]
		net.WriteUInt(selectedBone, RagdollPoser.Constants.MAX_BONE_BITS)
		net.WriteEntity(selectedEntity)
		net.SendToServer()
	end
end)

hook.Add("RagdollPoser_UI_Bone_Show", "Selection", function(boneCategory)
	MGR._filter = RagdollPoser.UI:CategoryToType(boneCategory)
end)

hook.Add("RagdollPoser_Gizmo_SelectMode", "DisableDrag", function(boneCategory)
	MGR:EndDrag()
end)

RagdollPoser.Selection = MGR
