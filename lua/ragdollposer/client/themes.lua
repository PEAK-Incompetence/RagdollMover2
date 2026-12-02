---[CLIENT]
---
---Provide additional, cosmetic customization for the user, such as bone colors and client ghost colors
---
---@class RagdollPoser.Themes
local MGR = {}

local COLOR = FindMetaTable("Color")

local themeConVar = CreateClientConVar("ragdollposer_theme", "default", true, false,
	"The theme to use for changing component looks, based on the name of the theme file in garrysmod/data/ragdollposer/themes")

local function updateTheme(cvar, old, new)
	MGR:Init()
	MGR:UpdateTheme()
end
cvars.AddChangeCallback("ragdollposer_theme", updateTheme, "ragdollposer_theme_callback")

local function isUpper(char)
	local byte = string.byte(char)
	return byte >= 65 and byte < 97
end
local function niceName(text)
	local textTable = {}
	for i = 1, #text do
		if i == 1 then
			textTable[#textTable + 1] = string.upper(text[i])
		elseif isUpper(text[i]) then
			textTable[#textTable + 1] = " " .. text[i]
		else
			textTable[#textTable + 1] = text[i]
		end
	end

	return table.concat(textTable)
end

local localization = {
	gizmo = "#tool.ragdollposer.gizmo",
	entity = "#tool.ragdollposer.entity",
	constraints = "#tool.ragdollposer.constraint",
}

---@class Theme
local default = {
	-- Gizmo should copy and cache these using the respective `BoneType`
	gizmo = {
		invalid = Color(255, 255, 255),
		physics = Color(0, 255, 0),
		manipulate = Color(0, 128, 255),
		procedural = Color(255, 0, 0),
		selected = Color(255, 255, 0),
		hovered = Color(0, 0, 255),

		outlineColor = Color(0, 0, 0),
		outlineWidth = 1,

		w = Color(192, 192, 192), -- Big gray disc that faces us
		x = Color(255, 0, 0),
		y = Color(0, 255, 0),
		z = Color(0, 0, 255),
		ball = Color(255, 255, 0), -- The alpha which indicates selection state will be determined in the gizmo
		omni = Color(255, 165, 0),
		grid = Color(255, 255, 255)
	},
	entity = {
		ghost = Color(217, 217, 217),
	},
	constraints = {
		ikLine = Color(0, 220, 255),
		lockBoneEnabled = Color(255, 0, 0),
		lockBoneDisabled = Color(255, 0, 0),
		enabled = Color(255, 255, 255),
		disabled = Color(255, 255, 255)
	}
}

MGR.theme = table.Copy(default)

local function validateThemeData(themeData)
	for category, colorSet in pairs(themeData) do
		for name, color in pairs(colorSet) do
			if istable(color) and color.r then
				colorSet[name] = setmetatable(color, COLOR)
			end
		end
	end
end

function MGR:Init()
	local theme = string.lower(themeConVar:GetString())
	self.theme = table.Copy(default)
	if theme ~= "default" then
		-- TODO: If RagdollPoser.File doesn't load first, we might have to consider renaming it
		-- to something else
		local themeData = RagdollPoser.File:LoadTheme(theme)
		if themeData then
			validateThemeData(themeData)
			self.theme = themeData
		end
	end
end

function MGR:UpdateTheme()
	hook.Run("RagdollPoser_Themes_Update", self:GetCurrentTheme())
end

function MGR:GetCurrentTheme()
	return table.Copy(self.theme)
end

RagdollPoser.Themes = MGR

MGR:Init()
MGR:UpdateTheme()

-- TODO: Do away with the preset editor and use our own. UI should be similar to the constraint presets
local function buildUI(cPanel)
	---@class ThemeColorPresets: ControlPresets
	local ctrlPresets = cPanel:ToolPresets("ragdollposer_themes", {
		ragdollposer_theme = "default"
	})

	function ctrlPresets:Update()
		self:Clear()

		for name, data in pairs(self.Options) do
			self:AddOption(name, data)
		end
	end

	local function updatePresets()
		ctrlPresets:Update()
		local themes = RagdollPoser.File:GetThemes()
		for _, themeName in ipairs(themes) do
			ctrlPresets:AddOption(themeName, { ragdollposer_theme = themeName })
		end
	end
	updatePresets()

	-- Modify the existing theme and stuff
	cPanel:Help("#tool.ragdollposer.themes.help")

	local themeColors = MGR:GetCurrentTheme()
	local colorList = vgui.Create("DListView", cPanel)
	cPanel:AddItem(colorList)
	colorList:SizeTo(-1, 300, 0)
	colorList:SetMultiSelect(true)
	colorList:AddColumn("#tool.ragdollposer.themes.name")
	colorList:AddColumn("#tool.ragdollposer.themes.category")

	local colorPicker
	---@type ThemeColorLine
	local selected
	---@type ThemeColorLine[]
	local selectedList = {}
	local function refreshColors()
		colorList:Clear()
		for category, colorSet in SortedPairs(themeColors) do
			for name, color in SortedPairs(colorSet) do
				if IsColor(color) then
					local niceColorName = niceName(name)
					---@class ThemeColorLine: DListView_Line
					local colorButton = colorList:AddLine(niceColorName, niceName(language.GetPhrase(category)))
					colorButton.color = color
					colorButton.category = category
					colorButton.name = name

					local colorIndicator = vgui.Create("DPanel", colorButton)
					colorIndicator:Dock(RIGHT)

					function colorIndicator:Paint(w, h)
						surface.SetDrawColor(colorButton.color)
						surface.DrawRect(0, 0, w, h)
					end

					function colorButton:OnSelect()
						if colorPicker then
							selected = self
							selectedList = colorList:GetSelected()
							colorPicker:SetEnabled(IsValid(self))
							colorPicker.Mixer:SetColor(self.color)
							colorPicker:SetLabel(niceColorName)
						end
					end
				end
			end
		end
	end
	refreshColors()

	---@diagnostic disable-next-line
	colorPicker = cPanel:ColorPicker("")
	colorPicker:SetEnabled(IsValid(selected))

	function colorPicker.Mixer:ValueChanged(newColor)
		newColor = setmetatable(newColor, COLOR)
		for _, selected in ipairs(selectedList) do
			local category, name = selected and selected.category, selected and selected.name
			selected.color = newColor
			if category and name and MGR.theme[category] and MGR.theme[category][name] then
				MGR.theme[category][name] = newColor
			end
		end
		MGR:UpdateTheme()
	end

	local oldSelect = ctrlPresets.OnSelect
	function ctrlPresets:OnSelect(index, value, data)
		oldSelect(self, index, value, data)

		MGR:Init()
		MGR:UpdateTheme()
		refreshColors()

		selected = nil
		selectedList = {}
		colorPicker:SetEnabled(false)
	end

	function ctrlPresets:QuickSaveInternal(text)
		RagdollPoser.File:SaveTheme(text, MGR.theme)
		RunConsoleCommand("ragdollposer_theme", text)
	end

	function ctrlPresets:QuickSavePreset()
		Derma_StringRequest("#preset.saveas_title", "#preset.saveas_desc", "", function(text)
			if (not text or text:Trim() == "") then
				presets.BadNameAlert()
				return
			end

			if file.Exists("ragdollposer/themes/" .. text .. ".txt", "DATA") then
				presets.OverwritePresetPrompt(function()
					self:QuickSaveInternal(text)
				end)
				return
			end

			self:QuickSaveInternal(text)
		end)
	end
end
hook.Remove("PopulateToolMenu", "RagdollPoser_Themes")
hook.Add("PopulateToolMenu", "RagdollPoser_Themes", function()
	spawnmenu.AddToolMenuOption("Utilities", language.GetPhrase("#tool.ragdollposer.name"), "themes", "Themes", "", "",
		buildUI)
end)
