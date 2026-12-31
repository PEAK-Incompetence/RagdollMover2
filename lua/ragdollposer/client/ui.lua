if RagdollPoser.UI and IsValid(RagdollPoser.UI.ConstraintFrame) then
	RagdollPoser.UI.ConstraintFrame:Remove()
	RagdollPoser.UI.ConstraintFrame = nil
end

---[CLIENT]
---
---Tool panel UI and HUD
---
---@class RagdollPoser.UI
local MGR = {}

---@enum BoneCategory
MGR.BoneCategory = {
	All = 0,
	Phys = 1,
	NonPhys = 2,
}

MGR.DnDTag = "rgp_constraint_dnd"

local categoryToType = {
	[MGR.BoneCategory.Phys] = RagdollPoser.Bones.BoneType.Physics,
	[MGR.BoneCategory.NonPhys] = RagdollPoser.Bones.BoneType.Manipulate,
}

local subtitleConVar = CreateClientConVar("ragdollposer_funsubtitles_custom", "", true, false,
	"The name of the subtitle text file to use for custom tool subtitles, located in garrysmod/data/ragdollposer/subtitles")

local function updateSubtitles(cvar, old, new)
	MGR:InitializeDraw(new)
end
cvars.AddChangeCallback("ragdollposer_funsubtitles_custom", updateSubtitles, "ragdollposer_funsubtitles_custom_callback")


---@param category BoneCategory
---@return boolean|BoneType
function MGR:CategoryToType(category)
	return category ~= self.BoneCategory.All and categoryToType[category]
end

local getModelIcon, getNiceModelName = RagdollPoser.Helpers.GetModelNodeIconPath, RagdollPoser.Helpers.GetModelNameNice

---@class KeyBinderProps
---@field label string
---@field cvar string
---@field action InputAction
---@field keyChangedCallback fun(newKey: BUTTON_CODE)?

---@class ConstraintListLayout: DListLayout
---@field DropAction_Normal fun(self: ConstraintListLayout, Drops: table<ConstraintEntry>, bDoDrop: boolean, Command: string, x: integer, y: integer)
---@field DropAction_Simple fun(self: ConstraintListLayout, Drops: table<ConstraintEntry>, bDoDrop: boolean, Command: string, x: integer, y: integer)

---@param listLayout ConstraintListLayout
local function constraintListHook(listLayout)
	function listLayout:DropAction_Simple(Drops, bDoDrop, Command, x, y)
		self:SetDropTarget(0, 0, self:GetWide(), 2)

		if bDoDrop then
			for k, v in pairs(Drops) do
				v = v:OnDrop(self)
				v:SetParent(self)
			end

			--self:OnModified()
		end
	end

	function listLayout:DropAction_Normal(Drops, bDoDrop, Command, x, y)
		local closest = self:GetClosestChild(x, y)
		if not IsValid(closest) then
			return self:DropAction_Simple(Drops, bDoDrop, Command, x, y)
		end

		-- This panel is only meant to be copied from, not edited!
		if self:GetReadOnly() then
			return
		end

		local h = closest:GetTall()
		local w = closest:GetWide()

		local disty = y - (closest.y + h * 0.5)
		local distx = x - (closest.x + w * 0.5)

		local drop = 0
		if self.bDropCenter then
			drop = 5
		end

		if disty < 0 and self.bDropTop and (drop == 0 or math.abs(disty) > h * 0.1) then
			drop = 8
		end
		if disty >= 0 and self.bDropBottom and (drop == 0 or math.abs(disty) > h * 0.1) then
			drop = 2
		end
		if distx < 0 and self.bDropLeft and (drop == 0 or math.abs(distx) > w * 0.1) then
			drop = 4
		end
		if distx >= 0 and self.bDropRight and (drop == 0 or math.abs(distx) > w * 0.1) then
			drop = 6
		end

		self:UpdateDropTarget(drop, closest)

		if table.HasValue(Drops, closest) then
			return
		end

		if not bDoDrop and not self:GetUseLiveDrag() then
			return
		end

		-- This keeps the drop order the same,
		-- whether we add it before an object or after
		if drop == 6 or drop == 2 then
			Drops = table.Reverse(Drops)
		end

		for k, v in pairs(Drops) do
			-- Don't drop one of our parents onto us
			-- because we'll be sucked into a vortex
			if v:IsOurChild(self) then
				continue
			end
			if not v.Header then
				v = v:GetParent()
			end

			-- Copy the panel if we are told to from the DermaMenu(), or if we are moving from a read only panel to a not read only one.
			if
				(
					Command and Command == "copy"
					or (
						IsValid(v:GetParent())
						and v:GetParent().GetReadOnly
						and v:GetParent():GetReadOnly()
						and v:GetParent():GetReadOnly() ~= self:GetReadOnly()
					)
				) and v.Copy
			then
				v = v:Copy()
			end

			v = v:OnDrop(self, closest, drop == 2)

			if drop == 5 then
				closest:DroppedOn(v)
			end

			if drop == 8 or drop == 4 then
				v:SetParent(self)
				v:MoveToBefore(closest)
			end

			if drop == 2 or drop == 6 then
				v:SetParent(self)
				v:MoveToAfter(closest)
			end
		end

		-- self:OnModified()
	end

	listLayout:MakeDroppable(MGR.DnDTag, false)

	---@param child DForm
	function listLayout:OnChildAdded(child)
		child:Dock(TOP)

		local dn = self:GetDnD()
		if dn then
			child:Droppable(self:GetDnD())
			if child.Header then
				child.Header:Droppable(self:GetDnD())
			end
		end

		if self:IsSelectionCanvas() then
			child:SetSelectable(true)
		end
	end
end

---@param numpad RGPNumPad
---@param action InputAction
local function numpadHooks(numpad, action, keyChangedCallback)
	---@class RGPNumPad: DBinder

	local oldClick = numpad.DoClick
	function numpad:DoClick()
		local oldKey = self:GetValue()
		RagdollPoser.Input:UnregisterKey(action, oldKey)
		oldClick(self)
	end

	-- --- FIXME: Really buggy key bind handling
	-- function numpad:DoMiddleClick()
	-- 	local oldKey = self:GetValue()
	-- 	local default = self:GetDefaultNumber()
	-- 	RagdollPoser.Input:UnregisterKey(action, oldKey)
	-- 	---@diagnostic disable-next-line
	-- 	self:ResetToDefaultValue()
	-- 	RagdollPoser.Input:RegisterKey(action, default)
	-- end

	-- --- TODO: Implement key clearing in case one wants to clear their key binds
	-- function numpad:DoRightClick() end

	function numpad:OnChange(newKey)
		RagdollPoser.Input:RegisterKey(action, newKey)
		if keyChangedCallback then
			keyChangedCallback(newKey)
		end
	end
end

---@param cpanel ControlPanel
---@param leftProps KeyBinderProps
---@param rightProps KeyBinderProps?
---@return CtrlNumPad
local function keyBinder(cpanel, leftProps, rightProps)
	local binder
	if rightProps then
		binder = cpanel:KeyBinder(leftProps.label, leftProps.cvar, rightProps.label, rightProps.cvar)
	else
		binder = cpanel:KeyBinder(leftProps.label, leftProps.cvar)
	end

	numpadHooks(binder.NumPad1, leftProps.action, leftProps.keyChangedCallback)
	if rightProps then
		numpadHooks(binder.NumPad2, rightProps.action, rightProps.keyChangedCallback)
	end
	return binder
end

---Helper for DForm
---@param cPanel ControlPanel|DForm|DCategoryList
---@param name string
---@param type "ControlPanel"|"DForm"
---@return ControlPanel|DForm
local function makeCategory(cPanel, name, type)
	---@type DForm|ControlPanel
	local category = vgui.Create(type, cPanel)

	category:SetLabel(name)
	cPanel:AddItem(category)
	return category
end

---@param parent ConstraintForm
---@param entity Entity
---@param constraint Constraint
---@return ConstraintEntry
local function makeConstraintEntry(parent, entity, constraint)
	local props = constraint.Properties
	local state = constraint.State

	local index = RagdollPoser.Constraints:GetConstraintIndex(entity, constraint._id)

	---@class ConstraintEntry: ControlPanel
	---@field Header DCategoryHeader
	local entry = makeCategory(parent, "", "ControlPanel")
	entry:SetList(parent.List)
	parent.List:Add(entry)
	parent.Items[index] = entry
	entry.constraint = constraint
	function entry.Header:DoRightClick()
		local menu = DermaMenu()

		local sort = menu:AddSubMenu("#tool.ragdollposer.constraint.sort")
		sort:AddOption("#tool.ragdollposer.constraint.sort.totop", function()
			local stack = RagdollPoser.Constraints:GetConstraintStack(entity)
			local otherConstraint = stack[1]
			if otherConstraint == constraint then return end
			RagdollPoser.Constraints:MoveTo(entity, constraint, otherConstraint, false)
			MGR.UpdateConstraintUI(RagdollPoser.Entity:GetClientFromEntity(entity))
		end)
		sort:AddOption("#tool.ragdollposer.constraint.sort.tobottom", function()
			local stack = RagdollPoser.Constraints:GetConstraintStack(entity)
			local otherConstraint = stack[#stack]
			if otherConstraint == constraint then return end
			RagdollPoser.Constraints:MoveTo(entity, constraint, otherConstraint, true)
			MGR.UpdateConstraintUI(RagdollPoser.Entity:GetClientFromEntity(entity))
		end)
		sort:AddSpacer()
		sort:AddOption("#tool.ragdollposer.constraint.sort.ikstop", function()
			local stack = RagdollPoser.Constraints:GetConstraintStack(entity)
			for _, c in ipairs(stack) do
				local firstConstraint = stack[1]
				if c.Properties.type == "ik" then
					RagdollPoser.Constraints:MoveTo(entity, c, firstConstraint, false)
				end
			end
			MGR.UpdateConstraintUI(RagdollPoser.Entity:GetClientFromEntity(entity))
		end)
		menu:AddSpacer()
		menu:AddOption("#tool.ragdollposer.constraint.remove", function()
			RagdollPoser.Constraints:Remove(entity, constraint._id)
			entry:Remove()
		end)

		menu:Open()
	end

	-- Each constraint carries an id, so anytime we make updates to the ui, we use the id to make
	-- changes to the actual constraint object

	-- Header UI
	entry.icon = vgui.Create("DImage", entry)
	entry.name = vgui.Create("DTextEntry", entry)
	entry.enabled = vgui.Create("DCheckBox", entry)

	entry.Header.UpdateColours = function(self, skin)
		if self:GetParent() and not self:GetParent():GetExpanded() then
			self:SetExpensiveShadow(0, Color(0, 0, 0, 200))
			return self:SetTextStyleColor(skin.Colours.Category.Header_Closed)
		end

		self:SetExpensiveShadow(1, Color(0, 0, 0, 100))
		return self:SetTextStyleColor(skin.Colours.Category.Header)
	end

	function entry.name:OnValueChange(newText)
		constraint.Properties.name = newText
		RagdollPoser.Constraints:UpdateConstraint(entity, constraint)
	end

	entry.enabled:SetChecked(constraint.State.enabled)
	function entry.enabled:OnChange(enabled)
		constraint.State.enabled = enabled
		RagdollPoser.Constraints:UpdateConstraint(entity, constraint)
	end

	local oldThink = entry.enabled.Think
	function entry.enabled.Think(pnl)
		oldThink(pnl)
		entry.enabled:SetChecked(constraint.State.enabled)
	end

	-- Move constraint up and down for ordering
	-- Moving this up and down triggers reconstruction, although if I could just manually swap the order here, that would be more performant
	entry.up = vgui.Create("DImageButton", entry)
	entry.down = vgui.Create("DImageButton", entry)

	entry.icon:SetKeepAspect(true)
	entry.up:SetKeepAspect(true)
	entry.down:SetKeepAspect(true)

	entry.icon:SetImage(props.icon ~= "" and props.icon or "icon16/link.png")
	entry.up:SetImage("icon16/bullet_arrow_up.png")
	entry.down:SetImage("icon16/bullet_arrow_down.png")
	entry.up:SetTooltip("#tool.ragdollposer.constraint.move.up")
	entry.down:SetTooltip("#tool.ragdollposer.constraint.move.down")

	function entry:ValidateArrows(index, count)
		self.up:SetEnabled(index > 1)
		self.down:SetEnabled(index < count)
	end

	function entry.up.DoClick()
		local stack = RagdollPoser.Constraints:GetConstraintStack(entity)
		local index = RagdollPoser.Constraints:GetConstraintIndex(entity, constraint._id)
		if index and index > 1 then
			local newIndex = index - 1
			local previousEntry = parent.Items[newIndex]
			entry:MoveToBefore(previousEntry)
			parent.Items[newIndex] = entry
			parent.Items[index] = previousEntry

			RagdollPoser.Constraints:Swap(entity, constraint, stack[newIndex])

			previousEntry:ValidateArrows(index, #stack)
			entry:ValidateArrows(newIndex, #stack)
		end
	end

	function entry.down.DoClick()
		local stack = RagdollPoser.Constraints:GetConstraintStack(entity)
		local index = RagdollPoser.Constraints:GetConstraintIndex(entity, constraint._id)
		if index and index < #stack then
			local newIndex = index + 1
			local nextEntry = parent.Items[newIndex]
			entry:MoveToAfter(nextEntry)
			parent.Items[newIndex] = entry
			parent.Items[index] = nextEntry

			RagdollPoser.Constraints:Swap(entity, constraint, stack[newIndex])

			nextEntry:ValidateArrows(index, #stack)
			entry:ValidateArrows(newIndex, #stack)
		end
	end

	---@param pnl DListLayout
	---@param closest ConstraintEntry
	---@param isBelow boolean
	function entry:OnDrop(pnl, closest, isBelow)
		if closest then
			local myIndex = RagdollPoser.Constraints:GetConstraintIndex(entity, constraint._id)
			local stack = RagdollPoser.Constraints:GetConstraintStack(entity)

			table.remove(parent.Items, myIndex)
			RagdollPoser.Constraints:MoveTo(entity, constraint, closest.constraint, isBelow)
			local myNewIndex = RagdollPoser.Constraints:GetConstraintIndex(entity, constraint._id)
			table.insert(parent.Items, myNewIndex, self)

			for i, item in ipairs(parent.Items) do
				if item.ValidateArrows then
					item:ValidateArrows(i, #stack)
				end
			end
		end

		return self
	end

	local stack = RagdollPoser.Constraints:GetConstraintStack(entity)
	entry.up:SetEnabled(index > 1)
	entry.down:SetEnabled(index < #stack)

	local height = entry.Header:GetTall()
	entry.up:SetSize(height, height)
	entry.down:SetSize(height, height)
	entry.icon:SetSize(height, height)

	entry.name:SetText(language.GetPhrase(props.name) or "Constraint")
	entry.icon:SetMouseInputEnabled(false)
	-- Right click entry to access settings like renaming, copying, or duplicating

	entry.name:SetTooltip(language.GetPhrase(props.help))

	local oldLayout = entry.PerformLayout
	function entry:PerformLayout(w, h)
		oldLayout(self, w, h)
		entry.icon:SetPos(5, 0)

		entry.name:SetSize(w * 0.6, height * 0.8)
		entry.name:SetPos(entry.icon:GetWide() + 10, (height - entry.name:GetTall()) * 0.5)

		entry.enabled:SetPos(w * 0.9, 0)
		entry.up:SetPos(entry.enabled:GetX() - height, 0)
		entry.down:SetPos(entry.up:GetX() - height, 0)
	end

	-- Inside the entry, construct the ui based on the instructions from the constraint file
	entry.ui = constraint:ConstructUI(entry, props, state)

	entry.keybinder = keyBinder(entry, {
		label = "#tool.ragdollposer.constraint.bind",
		cvar = "",
		action = RagdollPoser.Actions.ToggleConstraint,
		keyChangedCallback = function(newKey)
			constraint.State.key = newKey
			-- print("run this!", constraint.State.key)
			RagdollPoser.Constraints:UpdateConstraint(entity, constraint)
		end,
	})

	if constraint.State.key > -1 then
		entry.keybinder.NumPad1:SetValue(constraint.State.key)
	end

	entry:SetExpanded(false)

	return entry
end

local mirrorMapping = {
	[0] = "x",
	[1] = "y",
	[2] = "z",
}
local mirrorMappingInverse = table.Flip(mirrorMapping)

--- Preserve the old position of the scroll when clearing up things, for consistency
---@param tree rgp_tree
local function preserveScroll(tree)
	local oldVScroll, oldHScroll = tree.VBar:GetScroll(), tree.HBar:GetScroll()
	return function()
		tree.VBar:SetScroll(oldVScroll)
		tree.HBar:SetScroll(oldHScroll)
	end
end

---@param entityTree EntityTree
---@param clients ClientEntity[]
---@param selectedEntities SelectedEntities
local function populateEntities(entityTree, clients, selectedEntities)
	local preserve = preserveScroll(entityTree)
	entityTree:Clear()

	for _, entity in ipairs(clients) do
		local model = entity:GetModel()

		local node = entityTree:AddNode(getNiceModelName(entity), getModelIcon(entity)) --[[@as DTree_Node]]
		node:SetSelected(selectedEntities[entity])

		function node:DoClick()
			RagdollPoser.Selection:SelectOne(0, entity, input.IsControlDown())
			entityTree.selected = entity
			entityTree:EntitySelected(entity)
		end

		entityTree[entity] = node
	end

	-- Do check for parent entities
	for _, client in ipairs(clients) do
		local entity = RagdollPoser.Entity:GetEntityFromClient(client)
		local childNode = entityTree[client]
		local parentClient = RagdollPoser.Entity:GetClientFromEntity(entity:GetParent())
		local parentNode = IsValid(parentClient) and entityTree[parentClient]
		if parentNode then
			parentNode:CreateChildNodes()
			childNode:SetParentNode(parentNode)
			---@diagnostic disable-next-line: unchecked-nil-access, undefined-field
			parentNode.ChildNodes:Add(childNode)
			parentNode:InvalidateLayout()
			parentNode:SetExpanded(true, true)
		end
	end
	preserve()
end

local boneTypes = {
	[RagdollPoser.Bones.BoneType.Physics] = "icon16/brick.png",
	[RagdollPoser.Bones.BoneType.Manipulate] = "icon16/connect.png",
	[RagdollPoser.Bones.BoneType.Procedural] = "icon16/error.png",
	[RagdollPoser.Bones.BoneType.Jiggle] = "icon16/error.png",
	-- [RagdollPoser.Bones.BoneType.Locked] = "icon16/lock.png",
}

---From Ragdoll Puppeteer
---@class BoneTreeNode: DTree_Node
---@field bone integer
---@field boneType BoneType

---@class BoneTreeRoot: DTree
---@field nodes table<integer, BoneTreeNode>

---@param node DTree_Node
---@return DTree_Node root
local function getRootNode(node)
	local walk = node
	while walk:GetParentNode() ~= node:GetRoot() do
		walk = walk:GetParentNode()
	end
	return walk
end

---@param parentNode DTree|BoneTreeNode
---@param entity ClientEntity
---@param bone integer
---@param boneName string
---@param boneType BoneType
---@return BoneTreeNode
local function addBoneNode(parentNode, entity, bone, boneName, boneType)
	local child = parentNode:AddNode(boneName) --[[@as DTree_Node]]
	---@cast child BoneTreeNode
	child.boneIcon = boneTypes[boneType]
	child.bone = bone
	child:SetIcon(child.boneIcon)
	child:SetExpanded(true, false)

	-- DTree_Node label's original perform layout would size the nodes to cover the right hand side of
	-- its parent. Let's try resizing it back to its own contents. That way, the user can still use
	-- control-click to pan around, and if they want to control-select a node, they need the mouse
	-- over it explicitly. 11/29/2026
	local oldLayout = child.PerformLayout
	function child:PerformLayout()
		if oldLayout then
			oldLayout(self)
		end
		self.Label:SizeToContentsX()
	end

	function child:TestHover()
		hook.Run("RagdollPoser_Selection_Hover", bone, entity)
	end

	function child:DoClick()
		local root = getRootNode(self)
		if not input.IsShiftDown() then
			root.SelectedNode = self
		end
		if input.IsShiftDown() and IsValid(root.SelectedNode) then
			local selection = {}
			local nodes = {}

			---@param node DTree_Node
			---@param nodes DTree_Node[]
			local function collectVisibleNodes(node, nodes)
				if not IsValid(node) then
					return
				end

				if not node:IsRootNode() then
					nodes[#nodes + 1] = node
				end

				if not node:GetExpanded() then
					return
				end

				for _, child in ipairs(node:GetChildNodes()) do
					if child:IsVisible() then
						collectVisibleNodes(child, nodes)
					end
				end
			end

			local anchorIndex
			collectVisibleNodes(root, nodes)
			for index, node in ipairs(nodes) do
				if node == root.SelectedNode then
					anchorIndex = index
					break
				end
			end

			for i = anchorIndex, #nodes do
				local node = nodes[i]
				local bone = node.bone
				table.insert(selection, bone)
				table.insert(selection, entity)

				if node == child then
					break
				end
			end

			RagdollPoser.Selection:SelectGroup(selection, input.IsControlDown())
		else
			RagdollPoser.Selection:SelectOne(bone, entity, input.IsControlDown())
		end
	end

	function child:DoRightClick()
		MGR:ContextMenu(entity, bone)
	end

	return child
end

---@param entity ClientEntity
---@param boneIndex integer
---@return integer
local function getBoneType(entity, boneIndex)
	return RagdollPoser.Bones:GetBoneType(entity, boneIndex)
end

---Add the bone nodes for the boneTree from the puppet
---@param entity ClientEntity
---@param boneTree BoneTreeRoot
---@param boneTypeRestriction BoneType|boolean
local function setupBoneNodesOf(entity, boneTree, boneTypeRestriction)
	---@type table<integer, BoneTreeNode>
	boneTree.nodes = {}
	local parentSet = {}
	for b = 0, entity:GetBoneCount() - 1 do
		if entity:GetBoneName(b) == "__INVALIDBONE__" then
			continue
		end

		RagdollPoser.Entity:ExposeBones(entity)

		local boneType = getBoneType(entity, b)
		if boneTypeRestriction and boneType ~= boneTypeRestriction then
			continue
		end

		local parent = entity:GetBoneParent(b)
		if parent > -1 and parentSet[parent] then
			local node = addBoneNode(parentSet[parent], entity, b, entity:GetBoneName(b), boneType)
			parentSet[b] = node
			parentSet[b].boneId = b
			parentSet[b].boneType = boneType
		else
			local node = addBoneNode(boneTree, entity, b, entity:GetBoneName(b), boneType)
			parentSet[b] = node
			parentSet[b].boneId = b
			parentSet[b].boneType = boneType
		end
	end
	boneTree.nodes = parentSet
end

---@param boneTree BoneTree
---@param selection Selection
---@param boneTypeRestriction BoneType|boolean
local function populateBoneTree(boneTree, selection, boneTypeRestriction)
	local preserve = preserveScroll(boneTree)
	boneTree:Clear()
	---@type table<ClientEntity, BoneTreeRoot>
	boneTree.Entities = {}

	for i = 1, #selection - 1, 2 do
		local bone = selection[i] --[[@as integer]]
		local entity = selection[i + 1] --[[@as ClientEntity]]

		local boneRoot = boneTree.Entities[entity]
		if not boneTree.Entities[entity] then
			---@class BoneTreeRoot
			boneRoot = boneTree:AddNode(getNiceModelName(entity), getModelIcon(entity)) --[[@as DTree]]
			boneRoot:SetExpanded(true)
			setupBoneNodesOf(entity, boneRoot, boneTypeRestriction)
			boneTree.Entities[entity] = boneRoot
		end

		local selectedNode = boneRoot.nodes[bone]
		if selectedNode then
			selectedNode:SetSelected(true)
		end
	end
	preserve()
end

local function updateBoneTree(boneTree, selection, boneTypeRestriction)
	for _, rootNode in pairs(boneTree.Entities) do
		for _, node in pairs(rootNode.nodes) do
			node:SetSelected(false)
		end
	end

	local selected = {}
	for i = 1, #selection - 1, 2 do
		local bone = selection[i] --[[@as integer]]
		local entity = selection[i + 1] --[[@as ClientEntity]]

		local boneRoot = boneTree.Entities[entity]
		if not boneTree.Entities[entity] then
			boneRoot = boneTree:AddNode(getNiceModelName(entity), getModelIcon(entity)) --[[@as DTree]]
			boneRoot:SetExpanded(true)
			boneRoot:SetSelectable(false)
			setupBoneNodesOf(entity, boneRoot, boneTypeRestriction)
			boneTree.Entities[entity] = boneRoot
		end

		selected[entity] = true
		local selectedNode = boneRoot.nodes[bone]
		if selectedNode then
			selectedNode:SetSelected(true)
		end
	end

	for entity, node in pairs(boneTree.Entities) do
		if not selected[entity] then
			node:Remove()
			boneTree.Entities[entity] = nil
		end
	end
end

---@param menu DMenu
function MGR:OffsetMenu(menu, yOffset)
	local x, y = input.GetCursorPos()
	menu:Open(x, y)
	-- Open it twice. Why? So that we can offset it when the internals performs all the positioning
	local w, h = menu:GetSize()
	x = math.min(x, ScrW()) - w * 0.99
	if yOffset then
		y = math.min(y, ScrH()) - yOffset * 1.05
	end
	menu:Open(x, y)
end

--- @param client ClientEntity
--- @param bone integer?
--- @param keepOpen boolean?
--- @param parentMenu DMenu?
function MGR:GizmoMenu(client, bone, keepOpen, parentMenu)
	local menu
	if parentMenu then
		menu = parentMenu:AddSubMenu("#tool.ragdollposer.gizmo", function() end)
	else
		menu = DermaMenu(keepOpen)
	end

	menu:AddOption("#tool.ragdollposer.gizmo.offset.set", function()
		local pos = RagdollPoser.Gizmo:GetPosition()
		local ang = RagdollPoser.Gizmo:GetAngles()
		local m = client:GetBoneMatrix(bone)
		if m then
			local offset = WorldToLocal(m:GetTranslation(), angle_zero, pos, ang)
			RagdollPoser.Gizmo:SetOffset(offset[1], offset[2], offset[3])
		end
	end)
	menu:AddOption("#tool.ragdollposer.gizmo.offset.reset", function()
		RagdollPoser.Gizmo:SetOffset(0, 0, 0)
	end)
end

--- Show options for resetting transforms
--- @param client ClientEntity
--- @param bone integer?
--- @param keepOpen boolean?
--- @param parentMenu DMenu?
function MGR:ResetMenu(client, bone, keepOpen, parentMenu)
	local menu
	if parentMenu then
		menu = parentMenu:AddSubMenu("#tool.ragdollposer.reset", function() end)
	else
		menu = DermaMenu(keepOpen)
	end

	---@param gizmoMode GizmoMode
	---@param children boolean
	local function resetBone(gizmoMode, children)
		RagdollPoser.Gizmo:ResetSelected(gizmoMode, bone, client, children)
	end
	local sub
	sub = menu:AddSubMenu("#tool.ragdollposer.all", function()
		resetBone(4, false)
	end)
	sub:AddOption("#tool.ragdollposer.bone.children", function()
		resetBone(4, true)
	end)
	sub = menu:AddSubMenu("#tool.ragdollposer.pos", function()
		resetBone(RagdollPoser.Gizmo.Mode.Translation, false)
	end)
	sub:AddOption("#tool.ragdollposer.bone.children", function()
		resetBone(RagdollPoser.Gizmo.Mode.Translation, true)
	end)
	sub = menu:AddSubMenu("#tool.ragdollposer.ang", function()
		resetBone(RagdollPoser.Gizmo.Mode.Rotation, false)
	end)
	sub:AddOption("#tool.ragdollposer.bone.children", function()
		resetBone(RagdollPoser.Gizmo.Mode.Rotation, true)
	end)
	sub = menu:AddSubMenu("#tool.ragdollposer.scale", function()
		resetBone(RagdollPoser.Gizmo.Mode.Scale, false)
	end)
	sub:AddOption("#tool.ragdollposer.bone.children", function()
		resetBone(RagdollPoser.Gizmo.Mode.Scale, true)
	end)

	if not parentMenu then
		menu:Open()
	end
end

RagdollPoser.Networking.BoneFreeze = RagdollPoser.Networking.DefineSender("BoneFreeze")

---@type table<string, VMatrix[]>
local poseBuffer = {}

--- Show options for manipulating bones
--- @param client ClientEntity
--- @param bone integer?
--- @param keepOpen boolean?
--- @param parentMenu DMenu?
function MGR:BoneMenu(client, bone, keepOpen, parentMenu)
	local menu
	if parentMenu then
		menu = parentMenu:AddSubMenu("#tool.ragdollposer.bone", function() end)
	else
		menu = DermaMenu(keepOpen)
	end

	local sub = menu:AddSubMenu("#tool.ragdollposer.bone.scale.zero", function()
		RagdollPoser.Gizmo:ScaleZero(bone, client, false)
	end)
	sub:AddOption("#tool.ragdollposer.bone.children", function()
		RagdollPoser.Gizmo:ScaleZero(bone, client, true)
	end)
	local entity = RagdollPoser.Entity:GetEntityFromClient(client)
	local physBone = bone and RagdollPoser.Helpers.BoneToPhysBone(client, bone) or -1
	if physBone >= 0 and bone and RagdollPoser.Bones:GetBoneType(client, bone) == RagdollPoser.Bones.BoneType.Physics then
		local function freezeBone(shouldFreeze, doDescendants)
			RagdollPoser.Networking.BoneFreeze()
			net.WriteEntity(entity)
			net.WriteUInt(physBone, RagdollPoser.Constants.MAX_PHYSBONE_BITS)
			net.WriteBool(shouldFreeze)
			net.WriteBool(doDescendants)
			net.SendToServer()
		end

		menu:AddSpacer()
		local sub = menu:AddSubMenu("#tool.ragdollposer.bone.freeze", function()
			freezeBone(true, false)
		end)
		sub:AddOption("#tool.ragdollposer.bone.children", function()
			freezeBone(true, true)
		end)
		local sub = menu:AddSubMenu("#tool.ragdollposer.bone.unfreeze", function()
			freezeBone(false, false)
		end)
		sub:AddOption("#tool.ragdollposer.bone.children", function()
			freezeBone(false, true)
		end)
	end
	menu:AddSpacer()
	-- Copy selected bone's pose
	local copyPose = menu:AddSubMenu("#tool.ragdollposer.bone.copy.pose", function()
		poseBuffer = RagdollPoser.Bones:GetPose(client, bone, false)
	end)
	-- Copy selected bone and descendant's pose
	menu:AddOption("#tool.ragdollposer.bone.copy.pose.selected", function()
		poseBuffer = RagdollPoser.Bones:GetSelectedPose(RagdollPoser.Selection:GetSelection())
	end)
	-- Copy pose starting from the selected bone down the chain
	copyPose:AddOption("#tool.ragdollposer.bone.children", function()
		poseBuffer = RagdollPoser.Bones:GetPose(client, bone, true)
	end)

	-- Paste whatever is in the pose buffer
	local pastePose = menu:AddOption("#tool.ragdollposer.bone.paste.pose", function()
		RagdollPoser.Bones:ApplyPose(RagdollPoser.Selection:GetSelection(), poseBuffer, false)
	end)
	local pastePoseMirrored = menu:AddOption("#tool.ragdollposer.bone.paste.pose.mirror", function()
		RagdollPoser.Bones:ApplyPose(RagdollPoser.Selection:GetSelection(), poseBuffer, true)
	end)
	pastePose:SetEnabled(next(poseBuffer) ~= nil)
	pastePoseMirrored:SetEnabled(next(poseBuffer) ~= nil)


	menu:AddSpacer()
	menu:AddOption("#tool.ragdollposer.bone.copy.name", function()
		RagdollPoser.Entity:ExposeBones(client)
		SetClipboardText(client:GetBoneName(bone))
	end)

	if not parentMenu then
		menu:Open()
	end
end

--- @param client ClientEntity
--- @param bone integer?
--- @param keepOpen boolean?
--- @param parentMenu DMenu?
function MGR:ConstraintMenu(client, bone, keepOpen, parentMenu)
	local entity = RagdollPoser.Entity:GetEntityFromClient(client)

	-- get list of constraints categories, then insert each constraint in a category
	-- click on a constraint name. we add the constraint to the entity. also send it to the server
	-- so that when we reselect entities, we also get constraint info
	-- get the constraint info, and make constraint entry based off actual constraints that exist there
	local menu
	if parentMenu then
		menu = parentMenu:AddSubMenu("#tool.ragdollposer.constraint")
	else
		menu = DermaMenu(keepOpen)
	end

	local constraints = RagdollPoser.Constraints:GetConstraints()
	local categories = {}
	for _, constraint in ipairs(constraints) do
		local cat = language.GetPhrase(constraint.Properties.category)
		if cat and cat ~= "" and not categories[cat] then
			categories[cat] = {}
		end

		if categories[cat] then
			table.insert(categories[cat], constraint)
		end
	end

	for category, constraints in SortedPairs(categories) do
		local submenu = menu:AddSubMenu(category)
		table.sort(constraints, function(a, b)
			---@cast a Constraint
			---@cast b Constraint
			local nameA = language.GetPhrase(a.Properties.name)
			local nameB = language.GetPhrase(b.Properties.name)
			return nameA < nameB
		end)
		for _, constraint in ipairs(constraints) do
			local name = language.GetPhrase(constraint.Properties.name)
			local option = submenu:AddOption(language.GetPhrase(name), function()
				---@type ConstraintState
				local state
				if bone then
					state = {
						target = entity,
						bone = bone or -1,
						key = BUTTON_CODE_INVALID,
						enabled = true,
						influence = 1,
					}
					name = Format("%s: %s", language.GetPhrase(constraint.Properties.short), entity:GetBoneName(bone))
				end
				---@diagnostic disable-next-line: param-type-mismatch
				RagdollPoser.Constraints:Push(entity, constraint.Properties.type, state, name)
			end)
			option:SetTooltip(language.GetPhrase(constraint.Properties.desc))
		end
	end

	if not parentMenu then
		menu:Open()
	end
end

function MGR:ContextMenu(entity, bone, keepOpen)
	-- TODO: Why does this become invalid all of a sudden?
	if not IsValid(entity) then
		return
	end

	gui.EnableScreenClicker(true)
	local menu = DermaMenu(keepOpen)
	---@diagnostic disable-next-line: redundant-parameter
	local option = menu:AddOption(language.FormatPhrase("#tool.ragdollposer.context.title", entity:GetBoneName(bone)))
	option:SetEnabled(false)
	menu:AddSpacer()
	RagdollPoser.UI:GizmoMenu(entity, bone, keepOpen, menu)
	RagdollPoser.UI:ConstraintMenu(entity, bone, keepOpen, menu)
	RagdollPoser.UI:BoneMenu(entity, bone, keepOpen, menu)
	RagdollPoser.UI:ResetMenu(entity, bone, keepOpen, menu)
	menu:Open()
	self:OffsetMenu(menu, option:GetTall())

	function menu:OnRemove()
		RagdollPoser.Gizmo:SetEnabled(true)
		RagdollPoser.Selection:SetEnabled(false)
		gui.EnableScreenClicker(false)
	end
end

local filteredPanels = {
	GModBasePanel = true,
	[""] = true, -- This is just a representation of "I'm not hovering over anything"
	ContextMenu = true,
	DNotify = true,
}

function MGR:IsHoveringWorld()
	local hoveredPanel = vgui.GetHoveredPanel()
	local parentPanel = hoveredPanel and hoveredPanel:GetParent()
	local hoveredClass = hoveredPanel and hoveredPanel:GetName() or ""
	local parentClass = parentPanel and parentPanel:GetName() or ""
	-- Only allow input when we're hovering over nothing or on the panels shown above
	return filteredPanels[hoveredClass] or filteredPanels[parentClass]
end

---These delta setter/getters are used by the precise bone manip
---sliders to communicate slider deltas to the gizmos
---@param delta number
function MGR:SetDelta(delta)
	self.delta = delta
end

---@return number
function MGR:GetDelta()
	return self.delta
end

local batch = false
local function onGizmoChange(sliders)
	if batch then
		return
	end
	RagdollPoser.Gizmo:SetOffset(sliders[1]:GetValue(), sliders[2]:GetValue(), sliders[3]:GetValue())
end

local function gizmoOffsetHooks(slider, key, sliders)
	local offset = RagdollPoser.Gizmo:GetOffset()
	slider:SetDefaultValue(0)

	slider:SetValue(offset[key])

	slider.OnValueChanged = function()
		onGizmoChange(sliders)
	end
end

---@param entity ClientEntity
---@param bone integer
---@param sliderType GizmoMode
local function convertTransformToStr(entity, bone, sliderType)
	-- FIXME: Client entity sometimes doesn't return a bone matrix. Why?
	local matrix = entity:GetBoneMatrix(bone) or Matrix()
	local transform
	if sliderType == RagdollPoser.Gizmo.Mode.Translation then
		transform = matrix:GetTranslation()
	elseif sliderType == RagdollPoser.Gizmo.Mode.Rotation then
		transform = matrix:GetAngles()
	elseif sliderType == RagdollPoser.Gizmo.Mode.Scale then
		transform = matrix:GetScale()
	end
	return Format("%.3f %.3f %.3f", transform[1], transform[2], transform[3])
end

local directions = { "X", "Y", "Z" }
---@alias DeltaCallback fun(x: number, y: number, z: number)

---@param cPanel ControlPanel
---@param sliderType GizmoMode
---@param valueChanged DeltaCallback?
local function transformSliders(cPanel, sliderType, valueChanged)
	local sliders = {}
	for i = 1, 3 do
		local slider = cPanel:NumSlider(directions[i], "", -100, 100, 3)
		slider:SetDefaultValue(0)
		slider:SetValue(0)

		function slider:OnValueChanged()
			if self.resetDelta then
				return
			end

			if valueChanged then
				valueChanged(sliders[1]:GetValue(), sliders[2]:GetValue(), sliders[3]:GetValue())
			end
		end

		local lastEdit
		local lastMode
		local lastOrientation
		local oldValue = slider:GetValue()
		function slider:Think()
			local currentValue = slider:GetValue()
			local editing = self:IsEditing()
			if editing and not lastEdit then
				oldValue = slider:GetValue()

				lastMode = RagdollPoser.Gizmo:GetMode()
				lastOrientation = RagdollPoser.Gizmo:GetOrientation()
				RagdollPoser.Gizmo:SetOrientation(RagdollPoser.Gizmo.Orientation.Local)
				RagdollPoser.Gizmo:OnModeChanged(sliderType)
				RagdollPoser.Gizmo._gizmoIndex = i

				-- Let's move shit
				RagdollPoser.Gizmo:SetMovingUI(true)
				RagdollPoser.Gizmo:SetMoving(true)
				RagdollPoser.Gizmo:PreTransform()
				hook.Run("RagdollPoser_Gizmo_PreTransform")
			elseif not editing and lastEdit then
				-- We're done!
				RagdollPoser.Gizmo:SetMoving(false)
				RagdollPoser.Gizmo:SetMovingUI(false)
				RagdollPoser.Gizmo:PostTransform()
				self.resetDelta = true
				self:SetValue(0)
				self.resetDelta = false

				RagdollPoser.Gizmo:SetOrientation(lastOrientation)
				RagdollPoser.Gizmo:OnModeChanged(lastMode)
				hook.Run("RagdollPoser_Gizmo_PostTransform")
			end
			if editing then
				MGR:SetDelta(currentValue - oldValue)
			end
			lastEdit = editing
			oldValue = currentValue
		end

		sliders[i] = slider
	end
	return sliders
end

local function clampScale(x)
	local sign = x >= 0 and 1 or -1
	return sign * math.max(math.abs(x), 0.001)
end

---@param cPanel ControlPanel
---@param sliderType GizmoMode
---@param valueChanged DeltaCallback?
local function transformEntry(cPanel, sliderType, valueChanged)
	local entry = vgui.Create("DTextEntry", cPanel)
	entry:SetEditable(true)
	entry:SetText("0 0 0")
	entry:SetUpdateOnType(true)

	local lastMode
	local lastOrientation
	local oldState = string.Split(entry:GetText(), " ")
	local currentState
	function entry:OnGetFocus()
		self.sent = false
		hook.Run("OnTextEntryGetFocus", self)
		oldState = string.Split(entry:GetText(), " ")
		currentState = table.Copy(oldState)
		lastMode = RagdollPoser.Gizmo:GetMode()
		lastOrientation = RagdollPoser.Gizmo:GetOrientation()
		RagdollPoser.Gizmo:SetOrientation(RagdollPoser.Gizmo.Orientation.Local)
		RagdollPoser.Gizmo:OnModeChanged(sliderType)
		RagdollPoser.Gizmo._gizmoIndex = 1
		RagdollPoser.Gizmo:SetOperating(true)
		-- Let's move shit
		RagdollPoser.Gizmo:PreTransform()
		hook.Run("RagdollPoser_Gizmo_PreTransform")
	end

	-- FIXME: Sometimes the transform doesn't get set back to the exact value
	-- Why is that?
	function entry:OnLoseFocus()
		hook.Call("OnTextEntryLoseFocus", nil, self)
		if self.sent then return end

		local x = currentState[1] == "*" and "%s" or "%.3f"
		local y = currentState[2] == "*" and "%s" or "%.3f"
		local z = currentState[3] == "*" and "%s" or "%.3f"
		local new = Format(Format("%s %s %s", x, y, z), currentState[1], currentState[2], currentState[3])
		entry:SetText(new)

		RagdollPoser.Gizmo:PostTransform()
		RagdollPoser.Gizmo:SetOperating(false)

		RagdollPoser.Gizmo:SetOrientation(lastOrientation)
		RagdollPoser.Gizmo:OnModeChanged(lastMode)
		hook.Run("RagdollPoser_Gizmo_PostTransform")
		self.sent = true
	end

	function entry:OnValueChange()
		if self.updating then
			return
		end

		local state = string.Split(entry:GetText(), " ")
		local change
		local oldX, oldY, oldZ = oldState[1] == "*" and 0 / 0 or oldState[1], oldState[2] == "*" and 0 / 0 or oldState
			[1],
			oldState[3] == "*" and 0 / 0 or oldState[1]
		-- We'll use nans to indicate that we're not changing a certain part of a matrix
		-- `tonumber`ing them also results in a nan.
		local x, y, z = tonumber(state[1]) or tonumber(oldX), tonumber(state[2]) or tonumber(oldY),
			tonumber(state[3]) or tonumber(oldZ)
		if sliderType == RagdollPoser.Gizmo.Mode.Rotation then
			change = Angle(x, y, z)
		else
			if sliderType == RagdollPoser.Gizmo.Mode.Scale then
				x = x == x and clampScale(x) or x
				y = y == y and clampScale(y) or y
				z = z == z and clampScale(z) or z
			end
			change = Vector(x, y, z)
		end
		RagdollPoser.Gizmo:TransformUI(sliderType, change)
		currentState = change:ToTable()

		-- validate the state, and then set oldState to state.
		-- when we lose focus, then it will use the old state value
		if valueChanged then
			valueChanged(tonumber(state[1]), tonumber(state[2]), tonumber(state[3]))
		end
	end

	function entry:SetTransform(text)
		text = text or "* * *"
		self.updating = true
		self:SetValue(text)
		self.updating = false
	end

	return entry
end

---@param MGR RagdollPoser.UI
local function openConstraintBrowser(MGR)
	if not MGR.ConstraintFrame then
		local w, h = ScrW() * 0.25, ScrH() * 0.25

		local dFrame = vgui.Create("DFrame")
		local fileBrowser = dFrame:Add("DFileBrowser")
		fileBrowser:Dock(FILL)
		fileBrowser:SetPath("DATA")
		fileBrowser:SetFileTypes("*.txt")
		fileBrowser:SetBaseFolder("ragdollposer/constraints")
		fileBrowser:SetCurrentFolder("ragdollposer/constraints")
		dFrame.FileBrowser = fileBrowser

		dFrame.ButtonLayout = dFrame:Add("DPanel")
		dFrame.ButtonLayout:Dock(BOTTOM)

		dFrame:SetSizable(true)

		local load, save = dFrame.ButtonLayout:Add("DButton"), dFrame.ButtonLayout:Add("DButton")
		save:SetText("#tool.ragdollposer.save")
		load:SetText("#tool.ragdollposer.load")

		local settingsContainer = dFrame:Add("DPanel")
		settingsContainer:Dock(RIGHT)
		settingsContainer:SetWide(w * 0.375)
		local settings = settingsContainer:Add("ControlPanel")
		settings:SetLabel("#tool.ragdollposer.settings")
		settings:Dock(FILL)
		local check = settings:CheckBox("#tool.ragdollposer.constraint.browser.target", "")
		-- By default, always target the selected entity
		check:SetChecked(true)
		dFrame.Settings = settings
		dFrame.Settings.Target = check

		local label = dFrame.ButtonLayout:Add("DTextEntry")
		label:Dock(RIGHT)
		label:DockMargin(0, 0, 2, 0)
		label:SetSize(w * 0.5, save:GetTall())
		dFrame.ButtonLayout.FileName = label

		local selectedPath = ""
		function fileBrowser:OnSelect(filePath, panel)
			selectedPath = filePath
			local tab = string.Split(selectedPath, "/")
			label:SetText(tab[#tab])
		end

		function fileBrowser:OnRightClick(filePath, selectedPanel)
			local menu = DermaMenu()
			menu:AddOption("#tool.ragdollposer.constraint.browser.delete", function()
				local tab = string.Split(filePath, "/")
				local name = tab[#tab]
				Derma_Query(language.FormatPhrase("#tool.ragdollposer.constraint.delete.warning", name),
					"#tool.ragdollposer.warning",
					"#tool.ragdollposer.delete", function()
						local success = file.Delete(filePath, "DATA")
						if success then
							fileBrowser:SetCurrentFolder(fileBrowser:GetCurrentFolder())
						else
							RagdollPoser.Log("Failed to delete constraint preset at ", filePath)
						end
					end, "#tool.ragdollposer.cancel")
			end)
			menu:Open()
		end

		function label:OnChange()
			local currentPath = fileBrowser:GetCurrentFolder()
			selectedPath = currentPath .. "/" .. label:GetValue()
		end

		local function loadCallback(success, errMsg)
			if not success then
				ErrorNoHalt("[Ragdoll Poser] Failed to load constraint preset: \n", errMsg)
			end
		end

		function load:DoClick()
			local selected = MGR.EntitySelector.selected
			if IsValid(selected) then
				local entity = RagdollPoser.Entity:GetEntityFromClient(selected)
				local result, msg = RagdollPoser.File:LoadConstraintPreset(entity, selectedPath,
					RagdollPoser.File.ConstraintLoadType.Replace,
					check:GetChecked(), loadCallback)
				if result then
					RagdollPoser.Notifier:Notify(msg, RagdollPoser.Notifier.Contexts.File)
				else
					RagdollPoser.Notifier:Notify(msg, RagdollPoser.Notifier.Contexts.ConstraintLoadError)
				end
			end
		end

		function load:DoRightClick()
			local selected = MGR.EntitySelector.selected
			if IsValid(selected) then
				local entity = RagdollPoser.Entity:GetEntityFromClient(selected)
				local menu = DermaMenu()
				menu:AddOption("#tool.ragdollposer.constraint.browser.replace", function()
					RagdollPoser.File:LoadConstraintPreset(entity, selectedPath,
						RagdollPoser.File.ConstraintLoadType.Replace,
						check:GetChecked(), loadCallback)
				end)
				menu:AddOption("#tool.ragdollposer.constraint.browser.prepend", function()
					RagdollPoser.File:LoadConstraintPreset(entity, selectedPath,
						RagdollPoser.File.ConstraintLoadType.Prepend,
						check:GetChecked(), loadCallback)
				end)
				menu:AddOption("#tool.ragdollposer.constraint.browser.append", function()
					RagdollPoser.File:LoadConstraintPreset(entity, selectedPath,
						RagdollPoser.File.ConstraintLoadType.Append,
						check:GetChecked(), loadCallback)
				end)
				menu:Open()
			end
		end

		function save:DoClick()
			local currentPath = fileBrowser:GetCurrentFolder()
			local files = file.Find(string.Trim(currentPath .. "/" .. (fileBrowser:GetFileTypes()), "/"), "DATA")
			local currentFile = label:GetValue()
			local displayWarning = false
			for _, file in ipairs(files) do
				if file == currentFile then
					displayWarning = true
					break
				end
			end

			local function doSave()
				local selected = MGR.EntitySelector.selected
				if IsValid(selected) then
					local targetPath = selectedPath
					-- Make sure we have our extension
					if not string.EndsWith(targetPath, ".txt") then
						targetPath = targetPath .. ".txt"
					end
					local entity = RagdollPoser.Entity:GetEntityFromClient(selected)
					local constraints = RagdollPoser.Constraints:GetConstraintStack(entity)
					local result, msg = RagdollPoser.File:SaveConstraintPreset(constraints, targetPath)
					if result then
						fileBrowser:SetCurrentFolder(fileBrowser:GetCurrentFolder())
						RagdollPoser.Notifier:Notify(msg, RagdollPoser.Notifier.Contexts.File)
					else
						RagdollPoser.Notifier:Notify(msg, RagdollPoser.Notifier.Contexts.ConstraintSaveError)
					end
				end
			end

			if displayWarning then
				Derma_Query(
					language.FormatPhrase("#tool.ragdollposer.constraint.save.warning", currentFile),
					"#tool.ragdollposer.warning",
					"#tool.ragdollposer.save", doSave,
					"#tool.ragdollposer.cancel")
			else
				doSave()
			end
		end

		function fileBrowser:OnDoubleClick(filePath)
			-- QOL that just runs the save:DoClick function
			load:DoClick()
		end

		load:Dock(RIGHT)
		load:DockMargin(0, 0, 2, 0)
		save:Dock(RIGHT)
		save:DockMargin(0, 0, 2, 0)

		dFrame.ButtonLayout.Load = load
		dFrame.ButtonLayout.Save = save

		dFrame.ButtonLayout:SetTall(save:GetTall())

		dFrame:SetSize(w, h)
		dFrame:SetPos(w * 1.5, h * 1.5)

		-- For debugging purpose, set this to true
		dFrame:SetDeleteOnClose(false)

		local oldLayout = dFrame.PerformLayout
		function dFrame:PerformLayout(width, height)
			oldLayout(self)
			self.ButtonLayout.FileName:SetWide(width * 0.5)
		end

		MGR.ConstraintFrame = dFrame
	end

	if IsValid(MGR.ConstraintFrame.FileBrowser) then
		MGR.ConstraintFrame.FileBrowser:SetCurrentFolder(MGR.ConstraintFrame.FileBrowser:GetCurrentFolder())
	end
	MGR.ConstraintFrame:SetVisible(true)
	MGR.ConstraintFrame:MakePopup()
end

local tipCount = 0
local tipBase = "#tool.ragdollposer.tip"

---@param cpanel ControlPanel
function MGR:BuildCPanel(cpanel)
	local propertySheet = vgui.Create("DPropertySheet", cpanel)
	cpanel:AddItem(propertySheet)
	cpanel:DockPadding(0, 0, 0, 0)
	propertySheet:SizeTo(-1, 800, 0)
	propertySheet:DockMargin(0, 0, 0, 0)
	function propertySheet:Paint()
	end

	-- local oldLayout = propertySheet.PerformLayout
	-- function propertySheet:PerformLayout(w, h)
	-- 	oldLayout(self, w, h)
	-- end

	local gizmoCategory = makeCategory(cpanel, language.GetPhrase("#tool.ragdollposer.gizmo"), "ControlPanel")
	local orientationCombo = gizmoCategory:ComboBox("#tool.ragdollposer.orientation", "ragdollposer_local")
	orientationCombo:AddChoice("#tool.ragdollposer.orientation.world", RagdollPoser.Gizmo.Orientation.World, nil,
		"icon16/world.png")
	orientationCombo:AddChoice("#tool.ragdollposer.orientation.local", RagdollPoser.Gizmo.Orientation.Local, nil,
		"icon16/brick.png")
	orientationCombo:AddChoice("#tool.ragdollposer.orientation.view", RagdollPoser.Gizmo.Orientation.View, nil,
		"icon16/eye.png")

	gizmoCategory
		:CheckBox("#tool.ragdollposer.partial", "ragdollposer_partial")
		:SetTooltip("#tool.ragdollposer.partial.tooltip")
	local drawSphere = gizmoCategory:CheckBox("#tool.ragdollposer.gizmo.drawsphere", "ragdollposer_drawsphere")
	local scaleSlider = gizmoCategory:NumSlider("#tool.ragdollposer.scale", "ragdollposer_scale", 0.1, 50, 2)
	local widthSlider = gizmoCategory:NumSlider("#tool.ragdollposer.width", "ragdollposer_width", 0.1, 1, 2)

	local cycle = keyBinder(gizmoCategory, {
		label = "#tool.ragdollposer.cycle",
		cvar = "ragdollposer_cycle_key",
		action = RagdollPoser.Actions.CycleGizmo,
	}, {
		label = "#tool.ragdollposer.cycle.scale",
		cvar = "ragdollposer_cycle_scale_key",
		action = RagdollPoser.Actions.CycleGizmoScale,
	})

	local preciseAndSurface = keyBinder(gizmoCategory, {
		label = "#tool.ragdollposer.precise",
		cvar = "ragdollposer_precision_key",
		action = RagdollPoser.Actions.DoPrecision,
	}, {
		label = "#tool.ragdollposer.surface",
		cvar = "ragdollposer_surface_key",
		action = RagdollPoser.Actions.AttachSurface,
	})

	local gizmoCombo = gizmoCategory:ComboBox("#tool.ragdollposer.scale.preset", "ragdollposer_scale_preset")
	gizmoCombo:AddChoice("#tool.ragdollposer.scale.preset.tiny", RagdollPoser.Gizmo.ScaleType.Tiny)
	gizmoCombo:AddChoice("#tool.ragdollposer.scale.preset.small", RagdollPoser.Gizmo.ScaleType.Small)
	gizmoCombo:AddChoice("#tool.ragdollposer.scale.preset.medium", RagdollPoser.Gizmo.ScaleType.Medium)
	gizmoCombo:AddChoice("#tool.ragdollposer.scale.preset.big", RagdollPoser.Gizmo.ScaleType.Big)
	gizmoCombo:AddChoice("#tool.ragdollposer.scale.preset.huge", RagdollPoser.Gizmo.ScaleType.Huge)
	local gizmoScaleSwitch = keyBinder(gizmoCategory, {
		label = "#tool.ragdollposer.scale.preset.key",
		cvar = "ragdollposer_scale_key",
		action = RagdollPoser.Actions.SwitchScale,
	})

	local gizmoOffsets =
		makeCategory(gizmoCategory, language.GetPhrase("#tool.ragdollposer.gizmo.offset"), "ControlPanel")

	gizmoOffsets:CheckBox("#tool.ragdollposer.gizmo.localoffset", "ragdollposer_localoffset")
	gizmoOffsets:CheckBox("#tool.ragdollposer.gizmo.relativerotate", "ragdollposer_relativerotate")

	-- this gizmo offset construction is uuuuuuuuuuuuuuuuuuuuuugly!
	local x = gizmoOffsets:NumSlider("#tool.ragdollposer.gizmo.offset.x", "", -100, 100, 3)
	local y = gizmoOffsets:NumSlider("#tool.ragdollposer.gizmo.offset.y", "", -100, 100, 3)
	local z = gizmoOffsets:NumSlider("#tool.ragdollposer.gizmo.offset.z", "", -100, 100, 3)
	local sliders = { x, y, z }
	gizmoOffsetHooks(x, "x", sliders)
	gizmoOffsetHooks(y, "y", sliders)
	gizmoOffsetHooks(z, "z", sliders)

	local resetOffsets = gizmoOffsets:Button("#tool.ragdollposer.gizmo.offset.reset", "")
	function resetOffsets:DoClick()
		batch = true
		x:SetValue(0)
		y:SetValue(0)
		z:SetValue(0)
		batch = false
		onGizmoChange(sliders)
	end

	-- gizmoOffsets:SetExpanded(false)

	local function offsetChanged(offset)
		batch = true
		x:SetValue(offset.x)
		y:SetValue(offset.y)
		z:SetValue(offset.z)
		batch = false
	end
	hook.Add("RagdollPoser_Gizmo_OffsetChanged", "UI", offsetChanged)

	local misc = makeCategory(cpanel, language.GetPhrase("tool.ragdollposer.misc"), "ControlPanel")

	-- misc:SetExpanded(false)
	local selection = misc:CheckBox("#tool.ragdollposer.selection", "ragdollposer_selection")
	selection:SetTooltip("#tool.ragdollposer.selection.tooltip")
	local selectionStretch = misc:CheckBox("#tool.ragdollposer.stretch", "ragdollposer_stretch")
	selectionStretch:SetTooltip("#tool.ragdollposer.stretch.tooltip")
	local allowBrushSelection = misc:CheckBox("#tool.ragdollposer.brush", "ragdollposer_brush")
	allowBrushSelection:SetTooltip("#tool.ragdollposer.brush.tooltip")

	local skeleton = misc:CheckBox("#tool.ragdollposer.skeleton", "ragdollposer_skeleton")
	skeleton:SetTooltip("#tool.ragdollposer.skeleton.tooltip")
	local drawSelected = misc:CheckBox("#tool.ragdollposer.drawselected", "ragdollposer_drawselected")
	drawSelected:SetTooltip("#tool.ragdollposer.drawselected.tooltip")
	local static = misc:CheckBox("#tool.ragdollposer.static", "ragdollposer_static")
	static:SetTooltip("#tool.ragdollposer.static.tooltip")
	local doGhost = misc:CheckBox("#tool.ragdollposer.doghost", "ragdollposer_do_ghost")
	doGhost:SetTooltip("#tool.ragdollposer.doghost.tooltip")
	local xray = misc:CheckBox("#tool.ragdollposer.xray", "ragdollposer_xray")
	xray:SetTooltip("#tool.ragdollposer.xray.tooltip")
	local xraySelection = misc:CheckBox("#tool.ragdollposer.xray.selection", "ragdollposer_xray_selection")
	xraySelection:SetTooltip("#tool.ragdollposer.xray.selection.tooltip")

	local subtitle = misc:CheckBox("#tool.ragdollposer.misc.funsubtitles", "ragdollposer_funsubtitles")
	subtitle:SetTooltip("#tool.ragdollposer.misc.funsubtitles.tooltip")
	local subtitleCustom, subtitleLabel = misc:TextEntry("#tool.ragdollposer.misc.funsubtitles.custom",
		"ragdollposer_funsubtitles_custom")
	subtitleCustom:SetTooltip("#tool.ragdollposer.misc.funsubtitles.custom.tooltip")
	subtitleCustom:SetEnabled(subtitle:GetChecked())
	function subtitle:OnChange(newVal)
		subtitleCustom:SetEnabled(newVal)
	end

	local defaultTabEntry = misc:TextEntry("#tool.ragdollposer.tab.default",
		"ragdollposer_tab_default")
	defaultTabEntry:SetTooltip("#tool.ragdollposer.tab.default.tooltip")

	local undoRedo = keyBinder(misc, {
		label = "#tool.ragdollposer.undo",
		cvar = "ragdollposer_undo_key",
		action = RagdollPoser.Actions.Undo,
	}, {
		label = "#tool.ragdollposer.redo",
		cvar = "ragdollposer_redo_key",
		action = RagdollPoser.Actions.Redo,
	})

	local tabCyclers = keyBinder(misc, {
		label = "#tool.ragdollposer.tab.left",
		cvar = "ragdollposer_tab_left_key",
		action = RagdollPoser.Actions.CycleTabLeft,
	}, {
		label = "#tool.ragdollposer.tab.right",
		cvar = "ragdollposer_tab_right_key",
		action = RagdollPoser.Actions.CycleTabRight,
	})

	local boneManip = makeCategory(cpanel, language.GetPhrase("tool.ragdollposer.bone.manip"), "ControlPanel")

	-- TODO: Compress this cheeseburger of a UI (maybe put related transforms in a function, keyed by Gizmo mode?)
	local entryDock = 10
	local preciseBoneManip =
		makeCategory(boneManip, language.GetPhrase("tool.ragdollposer.bone.precise"), "ControlPanel")
	-- These are displacements, not world position sliders. If exacts are needed, then the entry can be used
	local positionReset = preciseBoneManip:Button("#tool.ragdollposer.bone.precise.pos.reset")
	local positionEntry = transformEntry(preciseBoneManip, RagdollPoser.Gizmo.Mode.Translation)
	preciseBoneManip:AddItem(positionEntry, positionReset)
	positionEntry:Dock(FILL)
	positionReset:Dock(RIGHT)
	positionReset:DockMargin(entryDock, 0, 0, 0)
	local positionSliders = transformSliders(preciseBoneManip, RagdollPoser.Gizmo.Mode.Translation)
	function positionReset:DoClick()
		RagdollPoser.Gizmo:ResetSelected(RagdollPoser.Gizmo.Mode.Translation)
	end

	local rotationReset = preciseBoneManip:Button("#tool.ragdollposer.bone.precise.ang.reset")
	local rotationEntry = transformEntry(preciseBoneManip, RagdollPoser.Gizmo.Mode.Rotation)
	preciseBoneManip:AddItem(rotationEntry, rotationReset)
	rotationEntry:Dock(FILL)
	rotationReset:Dock(RIGHT)
	rotationReset:DockMargin(entryDock, 0, 0, 0)
	local rotationSliders = transformSliders(preciseBoneManip, RagdollPoser.Gizmo.Mode.Rotation)
	function rotationReset:DoClick()
		RagdollPoser.Gizmo:ResetSelected(RagdollPoser.Gizmo.Mode.Rotation)
	end

	local scaleReset = preciseBoneManip:Button("#tool.ragdollposer.bone.precise.scale.reset")
	local scaleEntry = transformEntry(preciseBoneManip, RagdollPoser.Gizmo.Mode.Scale)
	preciseBoneManip:AddItem(scaleEntry, scaleReset)
	scaleEntry:Dock(FILL)
	scaleReset:Dock(RIGHT)
	scaleReset:DockMargin(entryDock, 0, 0, 0)
	function scaleReset:DoClick()
		RagdollPoser.Gizmo:ResetSelected(RagdollPoser.Gizmo.Mode.Scale)
	end

	local scaleSliders = transformSliders(preciseBoneManip, RagdollPoser.Gizmo.Mode.Scale)

	preciseBoneManip:SetExpanded(false)

	local selectionCombo = boneManip:ComboBox("#tool.ragdollposer.selection.type", "ragdollposer_selection_type")
	selectionCombo:AddChoice("#tool.ragdollposer.selection.type.box", RagdollPoser.Selection.Type.Box, nil,
		"icon16/shape_handles.png")
	selectionCombo:AddChoice("#tool.ragdollposer.selection.type.draw", RagdollPoser.Selection.Type.Draw, nil,
		"icon16/pencil.png")

	boneManip:CheckBox("#tool.ragdollposer.mirror", "ragdollposer_mirror")
	local mirrorCombo = boneManip:ComboBox("#tool.ragdollposer.mirror.axis", "ragdollposer_mirror_axis")
	mirrorCombo:AddChoice("x", 0)
	mirrorCombo:AddChoice("y", 1)
	mirrorCombo:AddChoice("z", 2)
	local id = GetConVar("ragdollposer_mirror_axis"):GetInt() + 1
	mirrorCombo:ChooseOption(mirrorMapping[id - 1], id)

	local children = boneManip:CheckBox("#tool.ragdollposer.children", "")
	local moveChildren = boneManip:CheckBox("#tool.ragdollposer.children.move", "ragdollposer_children_move")
	local rotateChildren = boneManip:CheckBox("#tool.ragdollposer.children.rotate", "ragdollposer_children_rotate")
	local scaleChildren = boneManip:CheckBox("#tool.ragdollposer.children.scale", "ragdollposer_children_scale")
	children:SetTooltip("#tool.ragdollposer.children.tooltip")
	moveChildren:SetTooltip("#tool.ragdollposer.children.move.tooltip")
	rotateChildren:SetTooltip("#tool.ragdollposer.children.rotate.tooltip")
	scaleChildren:SetTooltip("#tool.ragdollposer.children.scale.tooltip")

	local block = false
	function children:OnChange(newCheck)
		if block then return end
		block = true
		moveChildren:SetValue(newCheck)
		rotateChildren:SetValue(newCheck)
		scaleChildren:SetValue(newCheck)
		block = false
	end

	function moveChildren:OnChange(newCheck)
		if block then return end
		block = true
		children:SetValue(newCheck or rotateChildren:GetChecked() or scaleChildren:GetChecked())
		block = false
	end

	function rotateChildren:OnChange(newCheck)
		if block then return end
		block = true
		children:SetValue(newCheck or moveChildren:GetChecked() or scaleChildren:GetChecked())
		block = false
	end

	function scaleChildren:OnChange(newCheck)
		if block then return end
		block = true
		children:SetValue(newCheck or rotateChildren:GetChecked() or moveChildren:GetChecked())
		block = false
	end

	local snapEnable = boneManip:CheckBox("#tool.ragdollposer.snap", "ragdollposer_snap")
	snapEnable:SetTooltip("#tool.ragdollposer.snap")
	local snapValue = boneManip:NumSlider("#tool.ragdollposer.snap.value", "ragdollposer_snap_value", 0, 180, 3)
	local snapWide, snapTall = snapValue:GetSize()
	snapValue:SizeTo(-1, snapEnable:GetChecked() and snapTall or 0, 0.1)
	function snapEnable:OnChange(newValue)
		snapValue:SizeTo(-1, newValue and snapTall or 0, 0.1)
	end

	self.snapValue = snapValue

	local selectBoneAndRoot = keyBinder(boneManip, {
		label = "#tool.ragdollposer.select.toggle",
		cvar = "ragdollposer_select_key",
		action = RagdollPoser.Actions.SelectBone,
	}, {
		label = "#tool.ragdollposer.select.root",
		cvar = "ragdollposer_select_root_key",
		action = RagdollPoser.Actions.SelectRoot,
	})

	local boneTreeCategory = makeCategory(boneManip, language.GetPhrase("tool.ragdollposer.bone.tree"), "ControlPanel")

	local buttonContainer = boneTreeCategory:Add("DSizeToContents")
	local phys, all, nonPhys =
		buttonContainer:Add("DButton"), buttonContainer:Add("DButton"), buttonContainer:Add("DButton")
	phys:Dock(LEFT)
	all:Dock(FILL)
	nonPhys:Dock(RIGHT)
	phys:SetText("#tool.ragdollposer.bone.phys")
	all:SetText("#tool.ragdollposer.bone.all")
	nonPhys:SetText("#tool.ragdollposer.bone.nonphys")
	buttonContainer:SetTall(25)

	-- Notify other systems to show or hide certain bones
	function phys.DoClick()
		hook.Run("RagdollPoser_UI_Bone_Show", self.BoneCategory.Phys)
	end

	function all.DoClick()
		hook.Run("RagdollPoser_UI_Bone_Show", self.BoneCategory.All)
	end

	function nonPhys.DoClick()
		hook.Run("RagdollPoser_UI_Bone_Show", self.BoneCategory.NonPhys)
	end

	local panelContainer = vgui.Create("DPanel", boneTreeCategory)
	panelContainer:SizeTo(-1, 600, 0)
	boneTreeCategory:AddItem(panelContainer)
	local boneTreeContainer = vgui.Create("DPanel", panelContainer)
	local drawer = vgui.Create("rgp_dhdrawer", panelContainer)
	drawer.ToggleButton:SetTooltip("#tool.ragdollposer.entity.selector.tooltip")
	local entitySelectorContainer = vgui.Create("DPanel", drawer)
	entitySelectorContainer:Dock(FILL)
	boneTreeContainer:Dock(FILL)
	drawer:Open()
	drawer:Close()

	---@class EntityTree: rgp_tree
	---@field [ClientEntity] DTree_Node
	---@field selected ClientEntity
	local entitySelector = entitySelectorContainer:Add("rgp_tree")
	self.EntitySelector = entitySelector

	---@class BoneTree: rgp_tree
	---@field [ClientEntity] DTree_Node
	local boneTree = boneTreeContainer:Add("rgp_tree")

	entitySelector:Dock(FILL)
	boneTree:Dock(FILL)

	populateEntities(
		entitySelector,
		RagdollPoser.Entity:GetClientEntities(),
		RagdollPoser.Selection:GetSelectedEntities()
	)
	populateBoneTree(boneTree, RagdollPoser.Selection:GetSelection(), false)

	local constraintCategory = makeCategory(cpanel, language.GetPhrase("tool.ragdollposer.constraint"), "ControlPanel")
	local addConstraint = constraintCategory:Button(language.GetPhrase("tool.ragdollposer.constraint.add"))
	local openConstraint = constraintCategory:Button(language.GetPhrase("tool.ragdollposer.constraint.open"))
	constraintCategory:AddItem(addConstraint, openConstraint)
	local clearConstraints = constraintCategory:Button(language.GetPhrase("tool.ragdollposer.constraint.clear"))

	local constraintListForm =
		makeCategory(constraintCategory, language.GetPhrase("tool.ragdollposer.constraint.list"), "DForm")
	local constraintListContainer = vgui.Create("DPanel", constraintListForm)
	constraintListForm:AddItem(constraintListContainer)
	constraintListContainer:SizeTo(-1, 600, 0)
	---@class ConstraintForm: DCategoryList
	---@field Items ConstraintEntry[]
	---@field List DListLayout
	local constraintList = vgui.Create("DCategoryList", constraintListContainer)
	constraintList:Dock(FILL)
	constraintList.List = vgui.Create("DListLayout", constraintList)
	constraintList.List:Dock(FILL)
	constraintList.Items = {}
	-- print("constraint list items!")
	-- print(constraintList.Items)

	local tips = makeCategory(cpanel, "#tool.ragdollposer.tips", "ControlPanel")
	local tipList = vgui.Create("DListView", tips)
	tips:AddItem(tipList)
	tipList:SizeTo(-1, 600, 0)

	tipList:AddColumn("Id")
	tipList:AddColumn(language.GetPhrase("#tool.ragdollposer.tip"))
	for i = 1, tipCount do
		local line = tipList:AddLine(i, language.GetPhrase(tipBase .. i))
		if line.Columns[2].SetWrap then
			line.Columns[2]:SetWrap(true)
		end
		line.Columns[2]:SizeToContents()
	end
	function tipList:DataLayout()
		local y = 0

		local alt = false
		for k, Line in ipairs(self.Sorted) do
			if (not Line:IsVisible()) then continue end

			Line:SetPos(1, y)
			Line:SetSize(self:GetWide() - 2, Line.Columns[2]:GetTall())
			Line:DataLayout(self)

			Line:SetAltLine(alt)
			alt = ! alt

			y = y + Line:GetTall()
		end

		return y
	end

	local themes = makeCategory(cpanel, "#tool.ragdollposer.themes", "ControlPanel")
	RagdollPoser.Themes:ConstructUI(themes)

	local subtitles = makeCategory(cpanel, "#tool.ragdollposer.subtitles", "ControlPanel")
	self:ConstructSubtitleUI(subtitles)

	local function sheetContainer(panel)
		local background = vgui.Create("DPanel", propertySheet)
		local scroller = vgui.Create("DScrollPanel", background)
		background:SetPaintBackground(false)

		background:Dock(FILL)
		scroller:Dock(FILL)
		background:DockMargin(0, 0, 0, 0)

		scroller:Add(panel)
		scroller:DockMargin(0, 5, 0, 0)

		return background
	end

	---@param tab DTab
	local function tabPaint(tab)
		function tab:Paint(w, h)
			derma.SkinHook("Paint", "CollapsibleCategory", self, w, h)
			return false
		end

		-- function tab:UpdateColours(skin)
		-- 	if (not self:IsEnabled()) then return self:SetTextStyleColor(skin.Colours.Button.Disabled) end
		-- 	if (self:IsDown()) then return self:SetTextStyleColor(skin.Colours.Button.Down) end
		-- 	if (self.Hovered) then return self:SetTextStyleColor(skin.Colours.Button.Hover) end

		-- 	return self:SetTextStyleColor(skin.Colours.Button.Normal)
		-- end

		-- tab:SetContentAlignment(7)
		tab:SetTextInset(5, 0)
		tab:SetFont("DermaDefaultBold")

		function tab:UpdateColours(skin)
			self:SetExpensiveShadow(1, Color(0, 0, 0, 200))
			return self:SetTextStyleColor(skin.Colours.Category.Header)
		end

		function tab:GetTabHeight()
			if (self:IsActive()) then
				return 24
			else
				return 20
			end
		end

		function tab:GetHeaderHeight()
			if (self:IsActive()) then
				return 28
			else
				return 20
			end
		end

		function tab:GetExpanded()
			return true
		end

		-- tab:SetDark(true)
	end

	local pages = {}

	---@param label string
	---@param panel Panel
	---@param icon string
	---@param id string
	function propertySheet:AddNewTab(label, panel, icon, id)
		local sheet = propertySheet:AddSheet(label, sheetContainer(panel), icon)
		tabPaint(sheet.Tab)
		sheet.Tab:SetTooltip("#tool.ragdollposer.tab.tooltip")
		sheet.Tab.index = #propertySheet.Items
		sheet.Tab.id = id

		pages[id] = sheet.Tab
		return sheet
	end

	function propertySheet:OnActiveTabChanged(old, new)
		cookie.Set("rgp_tab", new.id)
	end

	propertySheet.tabScroller:SetOverlap(-2)
	propertySheet:AddNewTab("#tool.ragdollposer.gizmo", gizmoCategory, "icon16/wand.png", "gizmo")
	propertySheet:AddNewTab("#tool.ragdollposer.bone", boneManip, "icon16/brick.png", "bone")
	propertySheet:AddNewTab("#tool.ragdollposer.constraint", constraintCategory,
		"icon16/bullet_wrench.png", "constraints")
	propertySheet:AddNewTab("#tool.ragdollposer.misc.short", misc, "icon16/cog.png", "misc")
	propertySheet:AddNewTab("#tool.ragdollposer.themes", themes, "icon16/color_wheel.png", "themes")
	propertySheet:AddNewTab("#tool.ragdollposer.subtitles", subtitles, "icon16/page_white_text.png", "subtitles")
	propertySheet:AddNewTab("#tool.ragdollposer.tips", tips, "icon16/information.png", "tips")

	local cvar = GetConVar("ragdollposer_tab_default")
	local activeTab = pages[cookie.GetString("rgp_tab", nil) or string.lower(cvar:GetString()) or "gizmo"]
	propertySheet:SetActiveTab(activeTab)
	propertySheet.tabScroller:ScrollToChild(activeTab)

	local function setEnabledConstraintButtons()
		local enable = IsValid(entitySelector.selected)
		addConstraint:SetEnabled(enable)
		openConstraint:SetEnabled(enable)
		clearConstraints:SetEnabled(enable)
	end
	setEnabledConstraintButtons()

	function addConstraint:DoClick()
		if IsValid(entitySelector.selected) then
			MGR:ConstraintMenu(entitySelector.selected)
		end
	end

	function openConstraint:DoClick()
		openConstraintBrowser(MGR)
	end

	local function clearConstraintsUI()
		local oldScroll = constraintList:GetVBar():GetScroll()
		constraintList:Clear()
		constraintList.List = vgui.Create("DListLayout", constraintList)
		constraintListHook(constraintList.List)
		return function()
			constraintList:GetVBar():AnimateTo(oldScroll, 0.1, 0, 0)
		end
	end

	function clearConstraints:DoClick()
		local selected = RagdollPoser.Entity:GetEntityFromClient(entitySelector.selected)
		if IsValid(selected) then
			local menu = DermaMenu()
			menu:AddOption(language.GetPhrase("#tool.ragdollposer.constraint.clear.confirm"), function()
				selected = RagdollPoser.Entity:GetEntityFromClient(entitySelector.selected)
				clearConstraintsUI()

				RagdollPoser.Constraints:Clear(selected)
			end)
			menu:Open()
		end
	end

	--- @param client ClientEntity
	local function updateConstraintUI(client)
		local entity = RagdollPoser.Entity:GetEntityFromClient(client)
		-- constraintList.List:Dock(FILL)
		local restoreScroll = clearConstraintsUI()
		local constraints = RagdollPoser.Constraints:GetConstraintStack(entity)
		if constraints then
			for _, constraint in ipairs(constraints) do
				makeConstraintEntry(constraintList, entity, constraint)
			end
		end
		restoreScroll()
	end

	---@param client ClientEntity
	function entitySelector:EntitySelected(client)
		updateConstraintUI(client)
	end

	MGR.UpdateConstraintUI = updateConstraintUI

	-- Listen to system hooks and have that impact UI

	hook.Add("RagdollPoser_Gizmo_Transformed", "UI_UpdateTransform", function()
		local selection = RagdollPoser.Selection:GetSelection()
		-- If we've only selected one entity
		if #selection == 2 then
			local bone = selection[1] ---@as integer
			local selectedEntity = selection[2] ---@as ClientEntity

			positionEntry:SetTransform(convertTransformToStr(selectedEntity, bone, RagdollPoser.Gizmo.Mode.Translation))
			rotationEntry:SetTransform(convertTransformToStr(selectedEntity, bone, RagdollPoser.Gizmo.Mode.Rotation))
			scaleEntry:SetTransform(convertTransformToStr(selectedEntity, bone, RagdollPoser.Gizmo.Mode.Scale))
		else
			positionEntry:SetTransform()
			rotationEntry:SetTransform()
			scaleEntry:SetTransform()
		end
	end)

	---@type BoneType|boolean
	local boneTypeRestriction = false
	hook.Add("RagdollPoser_Selection_Selected", "UI_UpdateEntities", function(selection, selectedEntities)
		populateEntities(entitySelector, RagdollPoser.Entity:GetClientEntities(), selectedEntities)
		updateBoneTree(boneTree, selection, boneTypeRestriction)
		local selectedEntity = selection[#selection]
		if selectedEntity ~= entitySelector.selected then
			updateConstraintUI(selectedEntity)
		end
		entitySelector.selected = selectedEntity

		setEnabledConstraintButtons()

		-- If we've only selected one entity
		if #selection == 2 then
			local bone = selection[1]
			positionEntry:SetTransform(convertTransformToStr(selectedEntity, bone, RagdollPoser.Gizmo.Mode.Translation))
			rotationEntry:SetTransform(convertTransformToStr(selectedEntity, bone, RagdollPoser.Gizmo.Mode.Rotation))
			scaleEntry:SetTransform(convertTransformToStr(selectedEntity, bone, RagdollPoser.Gizmo.Mode.Scale))
		else
			positionEntry:SetTransform()
			rotationEntry:SetTransform()
			scaleEntry:SetTransform()
		end
	end)

	hook.Add("RagdollPoser_Constraints_ConstraintCreated", "UI_UpdateEntities", function(entity, constraints, offset)
		local client = RagdollPoser.Entity:GetClientFromEntity(entity)
		if client == entitySelector.selected then
			if offset then -- Too lazy to do prepending or inserting in generic positions here so gonna do this
				updateConstraintUI(client)
			else
				for _, constraint in ipairs(constraints) do
					makeConstraintEntry(constraintList, entity, constraint)
				end
			end
		end
	end)

	hook.Add("RagdollPoser_Constraints_ConstraintOrderChanged", "UI_UpdateEntities", function(entity)
		local client = RagdollPoser.Entity:GetClientFromEntity(entity)
		-- print("no don't do it!")
		-- if client == entitySelector.selected then
		-- 	updateConstraintUI(client)
		-- end
	end)

	hook.Add("RagdollPoser_UI_Bone_Show", "UI_ShowAllBones", function(boneCategory)
		boneTypeRestriction = self:CategoryToType(boneCategory)
		populateBoneTree(boneTree, RagdollPoser.Selection:GetSelection(), boneTypeRestriction)
	end)

	local function cycleTab(step)
		local currentTab = propertySheet:GetActiveTab()
		local currentIndex = currentTab.index
		local count = #propertySheet.Items
		local nextIndex = ((currentIndex - 1 + step) % count) + 1
		local nextTab = propertySheet.Items[nextIndex]
		if nextTab then
			propertySheet:SetActiveTab(nextTab.Tab)
		end
	end

	local function inputHandler(actions)
		if actions[RagdollPoser.Actions.CycleTabLeft] or actions[RagdollPoser.Actions.CycleTabRight] then
			local step = 0
			if actions[RagdollPoser.Actions.CycleTabLeft] then
				step = -1
			end
			if actions[RagdollPoser.Actions.CycleTabRight] then
				step = 1
			end
			cycleTab(step)
		end
	end
	hook.Add("RagdollPoser_Input_KeyPress", "UI_KeyPress", inputHandler)

	concommand.Remove("ragdollposer_tab_left")
	concommand.Add("ragdollposer_tab_left", function()
		cycleTab(-1)
	end)
	concommand.Remove("ragdollposer_tab_right")
	concommand.Add("ragdollposer_tab_right", function()
		cycleTab(1)
	end)
	concommand.Remove("ragdollposer_tab")
	concommand.Add("ragdollposer_tab", function(ply, cmd, args, argStr)
		local pageInput = args[1]
		local page = pages[pageInput]
		if page then
			propertySheet:SetActiveTab(page)
		else
			print("Usage: ragdollposer_tab <page_name>")
			print("Valid pages:")
			for name in pairs(pages) do
				print(Format("    - %s", name))
			end
		end
	end)
end

---@param cpanel ControlPanel
function MGR:Initialize(cpanel)
	hook.Remove("RagdollPoser_UI_Bone_Show", "UI_ShowAllBones")
	hook.Remove("RagdollPoser_Constraints_ConstraintCreated", "UI_UpdateEntities")
	hook.Remove("RagdollPoser_Selection_Selected", "UI_UpdateEntities")
	hook.Remove("RagdollPoser_Constraints_ConstraintOrderChanged", "UI_UpdateEntities")

	local success, msg = pcall(self.BuildCPanel, self, cpanel)
	if not success and msg then
		ErrorNoHaltWithStack(msg)
	end
end

local subtitleBase = "tool.ragdollposer.desc"
local phraseCount = 0
local phrase = language.GetPhrase("#tool.ragdollposer.desc1")
local tip = language.GetPhrase("#tool.ragdollposer.tip.base")
function MGR:SelectPhrase(index)
	index = index or math.random(1, phraseCount)
	if
		GetConVar("ragdollposer_funsubtitles"):GetBool()
		and subtitleConVar:GetString() ~= ""
		and self.subtitles[1]
		and self.subtitles[index]
	then
		return self.subtitles[index]
	else
		return language.GetPhrase(subtitleBase .. index)
	end
end

---@param index integer?
function MGR:SelectTip(index)
	local tipIndex = index or math.random(1, tipCount)
	return language.GetPhrase(tipBase .. tipIndex)
end

language.Add(subtitleBase, "placeholder")
function MGR:DrawPhrase(phrase)
	language.Add(subtitleBase, phrase)
end

local lastDisplayTime = SysTime()
-- Load all fun subtitles
function MGR:InitializeDraw(subtitleName)
	subtitleName = subtitleName or ""
	local subtitles = RagdollPoser.File:LoadSubtitles(subtitleName)
	self.subtitles = {}

	for i = 1, 100 do
		local test = language.GetPhrase(tipBase .. i)
		if string.find(test, tipBase) then
			tipCount = i - 1
			break
		end
	end

	if subtitleName == "" or not subtitles then
		for i = 1, 100 do
			local test = language.GetPhrase(subtitleBase .. i)
			if string.find(test, subtitleBase) then
				phraseCount = i - 1
				break
			end
		end
	elseif subtitles then
		phraseCount = #subtitles
		self.subtitles = subtitles
	end
	lastDisplayTime = -(1 + SysTime() + RealFrameTime())
end

local tipProbability = CreateClientConVar("ragdollposer_tip_probability", 0.75, true, false,
	"The frequency of which a tip will display", 0, 1)
local math_abs = math.abs
function MGR:Draw()
	local now = SysTime()

	if math_abs(now - lastDisplayTime - RealFrameTime()) > 0.5 then
		local roll = math.random()
		if roll < tipProbability:GetFloat() then
			phrase = language.FormatPhrase(tip, self:SelectTip())
		else
			if GetConVar("ragdollposer_funsubtitles"):GetBool() then
				-- Have the phrases change on tool equips
				phrase = self:SelectPhrase()
			else
				phrase = self:SelectPhrase(1)
			end
		end
	end
	lastDisplayTime = now

	self:DrawPhrase(phrase)
end

local function updateSubtitles(cvar, old, new)
	if tobool(new) then
		phrase = MGR:SelectPhrase()
		lastDisplayTime = -(0.5 + SysTime() + RealFrameTime())
	else
		phrase = MGR:SelectPhrase(1)
	end
end
cvars.RemoveChangeCallback("ragdollposer_funsubtitles", "ragdollposer_funsubtitles_update_subs")
cvars.AddChangeCallback("ragdollposer_funsubtitles", updateSubtitles, "ragdollposer_funsubtitles_update_subs")

---@return string[]
function MGR:GetCurrentSubtitles()
	return self.subtitles or {}
end

MGR:InitializeDraw(subtitleConVar:GetString())

function MGR:ConstructSubtitleUI(cPanel)
	---@class SubtitlePresets: ControlPresets
	local ctrlPresets = cPanel:ToolPresets("ragdollposer_funsubtitles_custom", {
		ragdollposer_funsubtitles_custom = ""
	})

	function ctrlPresets:Update()
		self:Clear()

		for name, data in pairs(self.Options) do
			self:AddOption(name, data)
		end
	end

	local function updatePresets()
		local subtitles = RagdollPoser.File:GetSubtitles()
		local options = {}
		for _, subtitleName in ipairs(subtitles) do
			options[subtitleName] = { ragdollposer_funsubtitles_custom = subtitleName }
		end
		ctrlPresets:SetOptions(options)
		ctrlPresets:Update()
	end
	updatePresets()

	cPanel:Help("#tool.ragdollposer.subtitles.help")

	local currentSubtitles = MGR:GetCurrentSubtitles()

	local subtitleList = vgui.Create("DListView", cPanel)
	cPanel:AddItem(subtitleList)
	subtitleList:SizeTo(-1, 300, 0)
	subtitleList:AddColumn("#tool.ragdollposer.subtitles.name")

	local addSubtitle = cPanel:Button("#tool.ragdollposer.subtitles.add")
	local subtitleEntry = cPanel:TextEntry("#tool.ragdollposer.subtitles.name")
	local selectedSubtitle

	local function addSubtitleButton(index, text)
		---@class SubtitleLine: DListView_Line
		local subtitleButton = subtitleList:AddLine(text)
		subtitleButton.index = index
		subtitleButton.text = text
		function subtitleButton:OnSelect()
			subtitleEntry:SetText(self.text)
			selectedSubtitle = self
			MGR:SelectPhrase(index)
		end
	end

	local function refreshSubtitles()
		subtitleList:Clear()
		for i, text in ipairs(currentSubtitles) do
			addSubtitleButton(i, text)
		end
	end

	function addSubtitle:DoClick()
		local text = "New subtitle"
		local index = table.insert(currentSubtitles, text)
		addSubtitleButton(index, text)
		phraseCount = #currentSubtitles
	end

	subtitleEntry:SetUpdateOnType(true)
	function subtitleEntry:OnValueChange(value)
		if value and selectedSubtitle then
			selectedSubtitle.text = value
			selectedSubtitle:SetValue(1, value)
			currentSubtitles[selectedSubtitle.index] = value
			MGR:SelectPhrase(selectedSubtitle.index)
		end
	end

	refreshSubtitles()

	local oldSelect = ctrlPresets.OnSelect
	function ctrlPresets:OnSelect(index, value, data)
		oldSelect(self, index, value, data)

		MGR:InitializeDraw(value)
		currentSubtitles = MGR:GetCurrentSubtitles()
		refreshSubtitles()

		selectedSubtitle = nil
	end

	ctrlPresets.Button:SetImage("icon16/arrow_refresh.png")
	function ctrlPresets.Button:DoClick()
		updatePresets()
	end

	function ctrlPresets:QuickSaveInternal(text)
		local success, msg = RagdollPoser.File:SaveSubtitles(text, currentSubtitles)
		if success then
			RunConsoleCommand(subtitleConVar:GetName(), text)
			updatePresets()
			RagdollPoser.Notifier:Notify(msg, RagdollPoser.Notifier.Contexts.File)
		else
			RagdollPoser.Notifier:Notify(msg, RagdollPoser.Notifier.Contexts.GenericLoadError)
		end
	end

	function ctrlPresets:QuickSavePreset()
		Derma_StringRequest("#preset.saveas_title", "#preset.saveas_desc", "", function(text)
			if (not text or text:Trim() == "") then
				presets.BadNameAlert()
				return
			end

			if file.Exists("ragdollposer/subtitles/" .. text .. ".txt", "DATA") then
				presets.OverwritePresetPrompt(function()
					self:QuickSaveInternal(text)
				end)
				return
			end

			self:QuickSaveInternal(text)
		end)
	end
end

RagdollPoser.UI = MGR

hook.Run("RagdollPoser_UI_Refresh")

hook.Add("ShutDown", "RagdollPoser_UI_Cleanup", function()
	-- Indicates the user about their previous state, if they did not leave gracefully
	cookie.Delete("rgp_tab")
end)
