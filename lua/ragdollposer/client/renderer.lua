local RGPFontSize = math.max(math.Round(14 * ScrH() / 1080), 10)
local FLOAT_1DIVIDE540 = 0.00185185185
local MAX_BONE_SIZE = RagdollPoser.Constants.MAX_BONE_SIZE

if not RagdollPoser.Fonts then
    RagdollPoser.Fonts = true
    surface.CreateFont("RagdollPoserFont", {
        font = "Verdana",
        size = RGPFontSize,
        weight = 700,
        antialias = true,
    })

    surface.CreateFont("RagdollPoserHeaderFont", {
        font = "Verdana",
        size = RGPFontSize + 4,
        weight = 700,
        antialias = true,
    })
end

local OUTLINE_WIDTH = 1
local BLACK = Color(0, 0, 0, 255)
local YELLOW = Color(255, 255, 0, 255)
local GREEN = Color(0, 255, 0, 255)
local CYAN = Color(0, 128, 255, 255)
local RED = Color(255, 0, 0, 255)

---@class ScreenBoneInfo
---@field [1] integer x
---@field [2] integer y

---@alias ScreenBoneInfoSet table<Entity, table<integer, ScreenBoneInfo>>

---@alias HoveredEntityBone Entity[]|integer[]

--- [CLIENT]
---
---Generic rendering class which exposes some 2d elements for reuse
---@class RagdollPoser.Renderer
local MGR = {
    _themeProps = {
        selected = YELLOW,
        outlineColor = BLACK,
        outlineWidth = OUTLINE_WIDTH,
        boneTypeToColor = {
            [RagdollPoser.Bones.BoneType.Invalid] = color_white,
            [RagdollPoser.Bones.BoneType.Physics] = GREEN,
            [RagdollPoser.Bones.BoneType.Manipulate] = CYAN,
            [RagdollPoser.Bones.BoneType.Procedural] = RED,
        },
        vector = {
            GREEN,
            RED,
            CYAN,
            color_white
        },
    },
    ---@type HoveredEntityBone
    _mouseHovered = {},
    ---@type ScreenBoneInfo[]
    _visibleBones = {},
    ---@type ScreenBoneInfoSet
    _visibleBoneSet = {}
}

---@param theme Theme
local function updateTheme(theme)
    local gizmoTheme = MGR._themeProps

    gizmoTheme.selected = theme.gizmo.selected
    gizmoTheme.outlineColor = theme.gizmo.outlineColor
    gizmoTheme.outlineWidth = theme.gizmo.outlineWidth
    gizmoTheme.boneTypeToColor[RagdollPoser.Bones.BoneType.Invalid] = theme.gizmo.invalid
    gizmoTheme.boneTypeToColor[RagdollPoser.Bones.BoneType.Physics] = theme.gizmo.physics
    gizmoTheme.boneTypeToColor[RagdollPoser.Bones.BoneType.Manipulate] = theme.gizmo.manipulate
    gizmoTheme.boneTypeToColor[RagdollPoser.Bones.BoneType.Procedural] = theme.gizmo.procedural
    -- The order is off here cause one of our gizmos accumulation
    -- indices are off
    -- doesn't hurt us though. just keep this in mind
    gizmoTheme.vector = {
        theme.gizmo.y,
        theme.gizmo.x,
        theme.gizmo.z,
        theme.gizmo.w,
    }
end
hook.Add("RagdollPoser_Themes_Update", "Renderer", updateTheme)

---@type table<ClientEntity, integer>
local hovered = {}
-- This hook runs repeatedly!
hook.Add("RagdollPoser_Selection_Hover", "Gizmo", function(bone, client)
    hovered = {}
    if bone and IsValid(client) then
        hovered[client] = bone
    end
end)

function MGR:GetVisibleBones(client)
    return self._visibleBoneSet[client]
end

function MGR:GetAllVisibleBones(client)
    return self._visibleBoneSet
end

function MGR:ResetHovered()
    hovered = {}
end

-- Instead of creating a matrix with `GetMatrix`, copy the values
-- to this one, to reduce garbace collection cycles
local mat = Matrix()

-- Make sure you are in the 2D rendering context
function MGR:DrawBones()
    ---@type HoveredEntityBone
    local mouseHovered = {}
    ---@type ScreenBoneInfoSet
    self._mouseHovered = mouseHovered
    local visibleBoneSet = self._visibleBoneSet

    local boneTypeToColor = self._themeProps.boneTypeToColor
    local selectedColor = self._themeProps.selected
    local bones = RagdollPoser.Bones
    local boneTypes = bones.BoneType
    local selection = RagdollPoser.Selection
    local selected = RagdollPoser.Selection:GetSelectedEntities()

    local inSelectMode = selection:GetEnabled()
    local alphaMultiplier = inSelectMode and 1 or 0.25
    if inSelectMode or RagdollPoser.Gizmo:GetDrawSkeleton() then
        local clients = RagdollPoser.Entity:GetClientEntities()
        for _, client in ipairs(clients) do
            if not IsValid(client) then
                continue
            end
            if RagdollPoser.Gizmo:GetDrawSelected() and not selected[client] then
                continue
            end

            RagdollPoser.Entity:ExposeBones(client)

            if inSelectMode then
                table.insert(mouseHovered, client)
            end
            visibleBoneSet[client] = visibleBoneSet[client] or {}
            for b = 0, client:GetBoneCount() - 1 do
                local name = client:GetBoneName(b)
                if name == "__INVALIDBONE__" then
                    continue
                end

                client:CopyBoneMatrix(b, mat)
                local p = mat:GetTranslation()
                local data = p:ToScreen()
                if not data.visible then
                    visibleBoneSet[client][b] = nil
                    continue
                end
                local tx, ty = data.x, data.y
                visibleBoneSet[client][b] = visibleBoneSet[client][b] or { tx, ty }
                visibleBoneSet[client][b][1] = tx
                visibleBoneSet[client][b][2] = ty
                local x, y = input.GetCursorPos()
                local boneType = bones:GetBoneType(client, b)
                if boneType == boneTypes.Procedural then
                    continue
                end
                if selection._filter and selection._filter ~= boneType then
                    continue
                end
                local color = boneTypeToColor[boneType]

                if inSelectMode and RagdollPoser.UI:IsHoveringWorld() then
                    local pointSelected = selection:RaycastBone(x, y, tx, ty)
                    if pointSelected then
                        color = selectedColor
                        table.insert(mouseHovered, b)
                    end
                end

                surface.DrawCircle(tx, ty, MAX_BONE_SIZE, color.r, color.g, color.b, color.a * alphaMultiplier)

                local childSelected = false
                for _, childBone in ipairs(client:GetChildBones(b)) do
                    client:CopyBoneMatrix(childBone, mat)
                    local c = mat:GetTranslation()
                    local data = visibleBoneSet[client][childBone] or c:ToScreen()
                    if not data or (not data[1] and not data.visible) then
                        continue
                    end

                    local cx, cy = data[1] or data.x, data[2] or data.y

                    if
                        inSelectMode
                        and RagdollPoser.UI:IsHoveringWorld()
                        and not pointSelected
                        and not childSelected
                        and selection:RaycastBoneLine(x, y, tx, ty, cx, cy)
                    then
                        color = selectedColor
                        table.insert(mouseHovered, b)
                        childSelected = true
                    end

                    surface.SetDrawColor(color.r, color.g, color.b, color.a * alphaMultiplier)
                    surface.DrawLine(tx, ty, cx, cy)
                end
            end
        end
    end
end

function MGR:DrawHovered()
    local bones = RagdollPoser.Bones
    local boneTypeToColor = self._themeProps.boneTypeToColor
    local outlineColor = self._themeProps.outlineColor
    local outlineWidth = self._themeProps.outlineWidth
    for entity, bone in pairs(hovered) do
        local visibleBoneSet = self._visibleBoneSet[entity]
        if not visibleBoneSet then continue end

        local data = visibleBoneSet[bone]
        if not data then continue end

        local tx, ty = data[1], data[2]
        local boneType = bones:GetBoneType(entity, bone)
        local color = boneTypeToColor[boneType]

        surface.DrawCircle(tx, ty, MAX_BONE_SIZE, color)
        for _, childBone in ipairs(entity:GetChildBones(bone)) do
            local childData = visibleBoneSet[childBone]
            if not childData then
                continue
            end

            local cx, cy = childData[1], childData[2]

            surface.DrawLine(tx, ty, cx, cy)
        end
        local boneName = entity:GetBoneName(bone)
        draw.SimpleTextOutlined(
            boneName,
            "RagdollPoserFont",
            tx,
            ty,
            color,
            TEXT_ALIGN_LEFT,
            TEXT_ALIGN_BOTTOM,
            outlineWidth,
            outlineColor
        )
    end
    hovered = {}
end

function MGR:DrawSelected()
    local selection = RagdollPoser.Selection:GetSelection()
    local selectedColor = self._themeProps.selected
    for i = 1, #selection - 1, 2 do
        local bone, client = selection[i], selection[i + 1]
        ---@cast bone integer
        ---@cast client ClientEntity

        if not IsValid(client) then
            continue
        end
        RagdollPoser.Entity:ExposeBones(client)
        local matrix = client:GetBoneMatrix(bone)
        if not matrix then
            continue
        end

        local data = self._visibleBoneSet[client] and self._visibleBoneSet[client][bone]
        if not data then
            continue
        end
        surface.DrawCircle(data[1], data[2], MAX_BONE_SIZE, selectedColor)
    end
end

function MGR:DrawBoneNames()
    local mouseHovered = self._mouseHovered
    local boneTypeToColor = self._themeProps.boneTypeToColor
    local outlineColor = self._themeProps.outlineColor
    local outlineWidth = self._themeProps.outlineWidth
    local targetEntity = NULL
    local mx, my = input.GetCursorPos()

    local maxItemsPerColumn = 257 * (RGPFontSize + 3)
    local scrH = ScrH() - 100 -- Some padding to keep the bones centered
    local columns = 0

    local midw, midh = ScrW() / 2, ScrH() / 2
    local meanNameLength = 0
    -- Assume default font is about this wide
    local fontWidth = 10 * FLOAT_1DIVIDE540 * midh
    if fontWidth < 6.5 then
        fontWidth = 6.5
    end
    for i = 1, #mouseHovered do
        local entry = mouseHovered[i]
        if isentity(entry) then
            ---@cast entry Entity
            targetEntity = entry
            meanNameLength = meanNameLength + #targetEntity:GetModel() * fontWidth * 1.1
        elseif IsValid(targetEntity) then
            ---@cast entry integer
            meanNameLength = meanNameLength + #targetEntity:GetBoneName(entry) * fontWidth
        end
    end
    meanNameLength = meanNameLength / #mouseHovered

    local j = 0
    for i = 1, #mouseHovered do
        local entry = mouseHovered[i]
        local nextEntry = mouseHovered[i + 1]
        local shouldIncrement = isnumber(entry) or isnumber(nextEntry)

        if shouldIncrement then
            j = j + 1
        end

        -- List the selected bones. If they attempt to overflow through the screen, add the items to another column.
        local yPos = my + (j % maxItemsPerColumn) * (RGPFontSize + 3)
        local xPos = mx + 5 + meanNameLength * columns
        if yPos > scrH then
            maxItemsPerColumn = j + 1
        end
        if j > 1 and j % maxItemsPerColumn == 0 then
            columns = columns + 1
            xPos = mx + 5 + meanNameLength * columns
        end

        if isentity(entry) then
            ---@cast entry Entity
            targetEntity = entry
            if isnumber(nextEntry) then
                draw.SimpleTextOutlined(
                    targetEntity:GetModel() or "",
                    "RagdollPoserHeaderFont",
                    xPos,
                    yPos,
                    color_white,
                    TEXT_ALIGN_LEFT,
                    TEXT_ALIGN_BOTTOM,
                    outlineWidth,
                    outlineColor
                )
            end
        elseif IsValid(targetEntity) then
            ---@cast entry integer
            local boneName = targetEntity:GetBoneName(entry)
            local color = color_white
            local boneType = RagdollPoser.Bones:GetBoneType(targetEntity, entry)
            color = boneTypeToColor[boneType] or color

            draw.SimpleTextOutlined(
                boneName,
                "RagdollPoserFont",
                xPos,
                yPos,
                color,
                TEXT_ALIGN_LEFT,
                TEXT_ALIGN_BOTTOM,
                outlineWidth,
                outlineColor
            )
        end
    end
end

local scaleVector = Vector(1, 1, 1)
local defaultScaleVector = Vector(1, 1, 1)
function MGR:DrawScaling()
    local mouseHovered = self._mouseHovered
    local targetEntity = NULL

    local sin = 1.05 + 0.125 * math.sin(1.666 * math.pi * RealTime()) ^ 2
    scaleVector:SetUnpacked(sin, sin, sin)

    for ent, bone in pairs(hovered) do
        ent:ManipulateBoneScale(bone, scaleVector)
    end

    for i = 1, #mouseHovered do
        local entry = mouseHovered[i]
        local nextEntry = mouseHovered[i + 1]

        if isentity(entry) then
            ---@cast entry Entity
            targetEntity = entry
        elseif IsValid(targetEntity) then
            ---@cast entry integer
            targetEntity:ManipulateBoneScale(entry, scaleVector)
        end
    end
end

function MGR:ResetHoverScale()
    local entities = RagdollPoser.Entity:GetClientEntities()
    for _, entity in ipairs(entities) do
        for b = 0, entity:GetBoneCount() - 1 do
            entity:ManipulateBoneScale(b, defaultScaleVector)
        end
    end
end

local brushCheck = GetConVar("ragdollposer_brush")

function MGR:DrawTraced()
    if not RagdollPoser.Gizmo:IsEnabled() then return end

    local eyeTrace = LocalPlayer():GetEyeTrace()
    local entity = eyeTrace.Entity
    local physColor = self._themeProps.boneTypeToColor[0]
    local outlineColor = self._themeProps.outlineColor
    local outlineWidth = self._themeProps.outlineWidth
    brushCheck = brushCheck or GetConVar("ragdollposer_brush")

    if RagdollPoser.Helpers.CheckBrush(entity) and (brushCheck and not brushCheck:GetBool()) or (not brushCheck) then
        return
    end

    -- Only show entities that aren't selected
    if IsValid(entity) and RagdollPoser.Filter:Check(entity) and RagdollPoser.UI:IsHoveringWorld() and not self._hovering then
        local physBone = eyeTrace.PhysicsBone
        local bone = entity:TranslatePhysBoneToBone(physBone)
        bone = bone and bone >= 0 and bone or 0

        local bonePos = entity:GetBoneMatrix(bone)
        bonePos = bonePos and bonePos:GetTranslation() or entity:GetPos()
        local data = bonePos:ToScreen()
        if not data.visible then return end

        RagdollPoser.Entity:ExposeBones(entity)
        local boneName = entity:GetBoneName(bone)
        if boneName and data then
            local x, y = data.x, data.y
            surface.DrawCircle(x, y, MAX_BONE_SIZE, physColor)
            draw.SimpleTextOutlined(
                boneName,
                "RagdollPoserFont",
                x,
                y,
                physColor,
                TEXT_ALIGN_LEFT,
                TEXT_ALIGN_TOP,
                outlineWidth,
                outlineColor
            )
        end
    end
end

---@param gizmoParent RagdollPoser.Gizmo
function MGR:DrawGizmo(gizmoParent)
    -- Make sure you are in the 3D rendering context
    RagdollPoser.Constraints:Draw()
    if not gizmoParent:IsEnabled() then
        return
    end

    local props = gizmoParent._gizmoProps

    if props.pos then
        if gizmoParent:IsMoving() then
            local direction = gizmoParent._directions[gizmoParent._gizmoIndex]
            direction:Draw(props, true)
        else
            local selected = gizmoParent:TestIntersect()
            -- Make arrows draw over each other if they are closer to the player.
            render.OverrideDepthEnable(true, gizmoParent._mode ~= gizmoParent.Mode.Rotation)
            for i, direction in ipairs(gizmoParent._directions) do
                direction:Draw(props, selected and i == gizmoParent._gizmoIndex)
            end
            render.OverrideDepthEnable(false, false)
        end
    end
end

---@param gizmoParent RagdollPoser.Gizmo
function MGR:DrawGrid(gizmoParent)
    local _, _, eyeAng = RagdollPoser.View:GetView()
    local gridDrawer = gizmoParent:GetGridDrawer()
    gridDrawer:DrawGrid(
        gizmoParent:GetFinalPosition(),
        eyeAng:Forward(),
        gizmoParent._gizmoProps.scale,
        gizmoParent._gizmoProps.width,
        gizmoParent._gizmoProps.snapValue
    )
end

-- Draw accumulation values per bone on screen, using the
-- the selected gizmo's draw moving functions
---@param gizmoParent RagdollPoser.Gizmo
function MGR:DrawMoving2D(gizmoParent)
    local selection = RagdollPoser.Selection:GetSelection()
    local gizmo = gizmoParent._directions[gizmoParent._gizmoIndex]
    local themeProps = self._themeProps
    local props = gizmoParent._gizmoProps
    for i = 1, #selection - 1, 2 do
        local bone, client = selection[i], selection[i + 1]
        ---@cast bone integer
        ---@cast client ClientEntity

        if gizmoParent._accumulations[client][bone] then
            gizmo:DrawMoving2D(props, themeProps, client, bone, gizmoParent._accumulations[client][bone],
                gizmoParent._movingInitials[client][bone])
        end
    end
end

-- Draw accumulation values per bone on screen, using the
-- the selected gizmo's draw moving functions
---@param gizmoParent RagdollPoser.Gizmo
function MGR:DrawMoving3D(gizmoParent)
    local selection = RagdollPoser.Selection:GetSelection()
    local gizmo = gizmoParent._directions[gizmoParent._gizmoIndex]
    local themeProps = self._themeProps
    local props = gizmoParent._gizmoProps
    for i = 1, #selection - 1, 2 do
        local bone, client = selection[i], selection[i + 1]
        ---@cast bone integer
        ---@cast client ClientEntity

        if gizmoParent._accumulations[client][bone] then
            gizmo:DrawMoving3D(props, themeProps, client, bone, gizmoParent._accumulations[client][bone],
                gizmoParent._movingInitials[client][bone])
        end
    end
end

function MGR:Render()
    cam.Start2D()
    self:DrawBones()
    self:ResetHoverScale()
    self:DrawBoneNames()
    self:DrawScaling()
    self:DrawSelected()
    self:DrawHovered()
    self:DrawTraced()

    RagdollPoser.Selection:DrawSelect()
    cam.End2D()

    local gizmoParent = RagdollPoser.Gizmo
    cam.Start3D()
    if IsValid(RagdollPoser.UI.snapValue) and RagdollPoser.UI.snapValue:IsEditing() then
        self:DrawGrid(gizmoParent)
    end
    self:DrawGizmo(gizmoParent)
    if RagdollPoser.Gizmo:IsMoving() then
        self:DrawMoving3D(gizmoParent)
    end
    cam.End3D()

    cam.Start2D()
    if RagdollPoser.Gizmo:IsMoving() then
        self:DrawMoving2D(gizmoParent)
    end
    cam.End2D()
end

hook.Add("EntityRemoved", "RagdollPoser_Renderer_Cleanup", function(entity)
    MGR._visibleBoneSet[entity] = nil
end)

RagdollPoser.Renderer = MGR
