---@class TOOL.ragdollposer: TOOL
---@field SWEP Entity
local TOOL = TOOL

TOOL.Name = "#tool.ragdollposer.name"
TOOL.Category = "Poser"
TOOL.Command = nil
TOOL.ConfigName = ""

TOOL.ClientConVar["width"] = 0.25
TOOL.ClientConVar["scale"] = 30
TOOL.ClientConVar["scale_preset"] = 2
TOOL.ClientConVar["partial"] = 1
TOOL.ClientConVar["local"] = 0
TOOL.ClientConVar["localoffset"] = 0
TOOL.ClientConVar["relativerotate"] = 0
TOOL.ClientConVar["xray"] = 0
TOOL.ClientConVar["drawsphere"] = 1
TOOL.ClientConVar["tab_default"] = "gizmo"
TOOL.ClientConVar["funsubtitles"] = 1
TOOL.ClientConVar["selection"] = 1
TOOL.ClientConVar["selection_type"] = 0
TOOL.ClientConVar["snap"] = 0
TOOL.ClientConVar["snap_value"] = 45
TOOL.ClientConVar["skeleton"] = 0
TOOL.ClientConVar["drawselected"] = 0
TOOL.ClientConVar["children_scale"] = 1
TOOL.ClientConVar["children_move"] = 1
TOOL.ClientConVar["children_rotate"] = 1
TOOL.ClientConVar["stretch"] = 0
TOOL.ClientConVar["brush"] = 0

--Thing from legacy so we can get (Advanced) Camera support
---@param pl Player
---@param viewent Entity
local function EyePosAng(pl, viewent)
	local eyepos, eyeang = pl:EyePos(), pl:EyeAngles()
	if not viewent then viewent = pl:GetViewEntity() end

	if IsValid(viewent) and viewent ~= pl then
		eyepos = viewent:GetPos()
		-- Advanced Camera support
		if viewent:GetClass() == "hl_camera" and viewent.GetViewOffset then
			eyepos = viewent:LocalToWorld(viewent:GetViewOffset())
		end
	end

	local lookang = pl:GetAimVector():Angle()
	return eyepos, lookang
end

-- Use Random Array Tool's method to allow brush entity selection
-- Then we'll use CPPI for the other CanTool stuff
local function OverrideCanTool(player, trace, tool)
	if (tool == "ragdollposer") then
		return true
	end
end
hook.Add("CanTool", "RagdollPoser_OverrideCanTool", OverrideCanTool)

---@param tr TraceResult
function TOOL:LeftClick(tr)
	local pl = self:GetOwner()

	local viewEnt = pl:GetViewEntity()
	local eyePos, eyeAng = EyePosAng(pl, viewEnt)

	tr = util.TraceLine({
		start = eyePos,
		endpos = eyePos + eyeAng:Forward() * 16384,
		filter = { pl, viewEnt },
		ignoreworld = RagdollPoser.Helpers.CanXRaySelect(pl, tobool(self:GetClientBool("xray"))),
	})

	if pl:KeyDown(IN_USE) and tr.HitPos then
		if SERVER then
			RagdollPoser.Data:SetOffset(pl, tr.HitPos)
		end
		return true
	end

	local entity = tr.Entity

	if CLIENT then
		return false
	end

	if IsValid(entity) and not entity:CPPICanTool(pl, self.Mode) then
		return false
	end

	if not self:GetClientBool("selection") then
		RagdollPoser.Data:Notify(pl, RagdollPoser.Notifications.SelectionFailed)
		return false
	end

	local data = RagdollPoser.Data.Players[pl]
	if data.Hovering then
		return false
	end

	if not self:GetClientBool("brush") and RagdollPoser.Helpers.CheckBrush(entity) then
		return false
	end

	local entitySet = data.SelectedEntitySet
	local phys = tr.PhysicsBone
	if
		entity
		and IsValid(entity)
		and not (entitySet and entitySet[entity])
		and phys
		and entity:GetPhysicsObjectNum(phys)
	then
		local constrainedList, constrainedTab = RagdollPoser.Data.GetConstrainedEntities(entity)
		local constraints = data.Constraints or {}

		if not entity.rgpbonecached then -- also taken from locrotscale. some hacky way to cache the bones?
			pl.rgpSwep = self.SWEP
			local p = pl.rgpSwep:GetParent()
			pl.rgpSwep:FollowBone(entity, 0)
			pl.rgpSwep:SetParent(p)
			entity.rgpbonecached = true
		end

		-- Send entity info to the client
		local bone = math.max(entity:TranslatePhysBoneToBone(phys) or 0, 0)
		RagdollPoser.Data:RefreshEntities(pl, entity, bone, constrainedList, constraints)
		RagdollPoser.Data:UpdatePhysBoneCount(entity, entity:GetPhysicsObjectCount())
		RagdollPoser.Data:Update(pl, entity, bone, constrainedList, constrainedTab)
	end

	return false
end

---@param tr TraceResult
function TOOL:RightClick(tr) end

function TOOL:Holster()
	if SERVER then
		local pl = self:GetOwner()
		local data = RagdollPoser.Data.Players[pl]
		if data then
			RagdollPoser.History:Holster(pl, data)
		end
	end
end

function TOOL:Deploy()
	if SERVER then
		local pl = self:GetOwner()
		local data = RagdollPoser.Data.Players[pl]
		if data then
			local entity = data.SelectedEntity
			local bone = data.SelectedBone
			local constraints = data.Constraints or {}
			if IsValid(entity) then
				local entities, constrainedEntities = RagdollPoser.Data.GetConstrainedEntities(entity)
				RagdollPoser.Data:RefreshEntities(pl, entity, bone, entities, constraints)
				RagdollPoser.Data:Update(pl, entity, bone, entities, constrainedEntities)
			end
			RagdollPoser.History:Deploy(pl, data)
		end
	end
end

-- Lose everything if you die.
local function clearOwners(pl)
	local data = RagdollPoser.Data.Players[pl]
	local entity = data.SelectedEntity
	if IsValid(entity) then
		entity:CPPISetOwner(NULL)
		local entities, constrainedEntities = RagdollPoser.Data.GetConstrainedEntities(entity)
		for _, e in ipairs(entities) do
			e:CPPISetOwner(NULL)
		end
	end
	RagdollPoser.Data:RefreshEntities(pl, NULL, 0, {}, {})
	RagdollPoser.Data:Update(player, nil, nil, nil, nil)
	data.Hovering = false
end
hook.Add("PostPlayerDeath", "RagdollPoser_ClearOwners", clearOwners)

if SERVER then
	return
end

local cvars = TOOL:BuildConVarList()

---@param cPanel ControlPanel
function TOOL.BuildCPanel(cPanel)
	RagdollPoser.UI:Initialize(cPanel)
end

-- Gizmo rendering entrypoint
function TOOL:DrawHUD()
	RagdollPoser.Renderer:Render()
	RagdollPoser.UI:Draw()
end

hook.Add("RagdollPoser_UI_Refresh", "ToolUI", function()
	local tool = LocalPlayer():GetTool(RagdollPoser.Mode)
	---@cast tool TOOL
	tool:RebuildControlPanel()
end)

TOOL.Information = {
	{ name = "left" },
	{ name = "left_use",      icon2 = "gui/e.png" },
	{ name = "info_advselect" },
	{ name = "info_c" },
}

RagdollPoser.Tool = {
	ConVars = TOOL.ClientConVar
}

hook.Run("RagdollPoser_Tool_Refresh")
