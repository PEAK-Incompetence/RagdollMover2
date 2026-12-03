---@module "gizmos/base"
---@class GizmoBall: GizmoBase
---@field _color Color
---@field _selectedColor Color
---@field xDelta integer
---@field yDelta integer
local ball = include("base.lua")
---@module "quaternion"
local quaternion = include("ragdollposer/shared/quaternion.lua")

local VECTOR_ONE = RagdollPoser.Constants.VECTOR_ONE

local scaleMultiplier = 1.5
local BALL_SCALE = 0.6

-- This modifies how much we want to rotate our rotation such that when our mouse
-- reaches the end of the ball, we have rotated our bone by 90 degrees
-- Higher means more precision
local PRECISION_FACTOR = 120

---@param eyepos Vector
---@param direction Vector
---@param props GizmoProps
function ball:Intersect(eyepos, direction, props)
	if not props.drawsphere then
		return
	end

	local hit1, hit2 = util.IntersectRayWithSphere(
		eyepos,
		direction * 16384,
		props.finalPos,
		props.scale * BALL_SCALE * scaleMultiplier
	)

	if hit1 then
		-- debugoverlay.Sphere(eyepos + direction * hit1 * 16384, 2, 0.2, self._selectedColor, true)
		return eyepos + direction * hit1 * 16384
	end
end

---@param props GizmoProps
---@param themeProps table
---@param client ClientEntity
---@param bone integer
---@param accumulations number[]
---@param initials table
function ball:DrawMoving2D(props, themeProps, client, bone, accumulations, initials)
	local x, y = input.GetCursorPos()

	local degrees = Format("%.2f⁰", accumulations[1])
	local center = props.finalPos:ToScreen()
	if center.visible then
		surface.SetDrawColor(self._color)
		surface.DrawLine(center.x, center.y, x, y)
	end
	draw.SimpleTextOutlined(
		degrees,
		"RagdollPoserFont",
		x + 10,
		y - 20,
		color_white,
		TEXT_ALIGN_LEFT,
		TEXT_ALIGN_TOP,
		themeProps.outlineWidth,
		themeProps.outlineColor
	)
end

---@param props GizmoProps
---@param themeProps table
---@param client ClientEntity
---@param bone integer
---@param accumulations number[]
---@param initials table
function ball:DrawMoving3D(props, themeProps, client, bone, accumulations, initials)
	local initialPos = initials[1]
	local scale = props.scale
	if not initialPos then
		-- move the initialpos onto the edge of the disc
		-- then rotate the vector using the axis and degrees thingy
		local eyePos, eyeVec, eyeAng = RagdollPoser.View:GetView()
		local hit = util.IntersectRayWithSphere(eyePos, eyeVec * 16384, props.finalPos,
			scale * BALL_SCALE * scaleMultiplier)
		initialPos = eyePos + hit * eyeVec
		initials[1] = initialPos
	end

	render.DrawLine(props.finalPos, initialPos, self._color, true)
end


---@param props GizmoProps
---@param selected boolean
function ball:Draw(props, selected)
	if not props.drawsphere then
		return
	end

	local color = selected and self._selectedColor or self._color

	render.SetColorMaterialIgnoreZ()
	render.DrawSphere(props.finalPos, props.scale * BALL_SCALE * scaleMultiplier, 12, 12, color)
end

---Convert directions to quaternions
---@param direction Vector
---@param initials VMatrix[]
---@return any
function ball:PreTransform(direction, initials)
	local x, y = input.GetCursorPos()
	self.xi, self.yi = x, y
	self.xDelta, self.yDelta = 0, 0

	return Vector()
end

function ball:ProcessDelta(start, endPos, props, mirrorAxis, eyeDelta)
	local x, y = input.GetCursorPos()
	local eyePos, eyeVec, eyeAng = RagdollPoser.View:GetView()
	local eyedist = eyePos:Distance(props.finalPos) / PRECISION_FACTOR
	local forward = eyeAng:Forward()
	local right = eyeAng:Right()

	self.xDelta = self.xDelta + RagdollPoser.Input.xMove + right:Dot(eyeDelta) * props.scale / eyedist
	self.yDelta = self.yDelta + RagdollPoser.Input.yMove + forward:Dot(eyeDelta) * props.scale / eyedist

	local xSign, ySign = 1, 1
	if mirrorAxis == 0 then
		xSign = -xSign
	elseif mirrorAxis == 1 then
		ySign = -ySign
	end

	self.dx = xSign * ((x - self.xi) * 18 + self.xDelta * 4)
	self.dy = ySign * ((y - self.yi) * 18 + self.yDelta * 4)

	return { eyeDelta, start, endPos }
end

-- Define it here and modify the angle axis, so we don't have to create a quaternion every frame
local rotationQuaternion = quaternion.new(1)

local min, max = Vector(-1, -1, -1) * 5, Vector(1, 1, 1) * 5

local scaleFreeTransform = Matrix()
scaleFreeTransform:Identity()

local IDENTITY_MATRIX = Matrix()
IDENTITY_MATRIX:Identity()

---@param directions Quaternion[]
---@param deltaProps DeltaProps
---@param transform VMatrix
---@param accumulations number[]
---@param props GizmoProps
function ball:Transform(directions, deltaProps, transform, accumulations, initials, props)
	local eyePos, eyeVec, eyeAng = RagdollPoser.View:GetView()
	local right = eyeAng:Right()
	local up = eyeAng:Up()

	local quatInfo = initials[1]
	local quat = quatInfo and quatInfo[1]
	local initialTransform = quatInfo and quatInfo[2]
	local initialScale = quatInfo and quatInfo[3]

	scaleFreeTransform:Set(transform)
	scaleFreeTransform:SetScale(VECTOR_ONE)
	if not quat then
		local qi = quaternion.fromAngle(scaleFreeTransform:GetAngles())
		local w, x, y, z = qi:Unpack()
		quat = quaternion.new(w, x, y, z)
		initialTransform = transform * IDENTITY_MATRIX
		initialScale = initialTransform:GetScale()
		initialTransform:SetScale(VECTOR_ONE)
		quatInfo = { quat, initialTransform, initialScale, 0 }
		initials[1] = quatInfo
	end

	local dx, dy = self.dx, self.dy

	-- The closer we are to the gizmo, the more precise the movement should be
	local eyedist = eyePos:Distance(props.finalPos) / PRECISION_FACTOR
	local distance = math.sqrt(dx ^ 2 + dy ^ 2)
	local scale = props.scale
	-- The smaller the ball, the more rotation we give
	local angle = distance / scale * eyedist

	local accumulationIndex = 1
	local axis = right * dy + up * dx
	axis:Normalize()

	accumulations[1] = angle
	if props.snap then
		local snap = math.Truncate(angle / props.snapValue) * props.snapValue
		angle = snap - quatInfo[4]
		quatInfo[4] = snap
	end

	if props.precision then
		angle = angle * 0.5
	end

	rotationQuaternion:SetAngleAxis(angle, axis)

	debugoverlay.BoxAngles(props.finalPos, min, max, rotationQuaternion:Angle(), 0.2)

	rotationQuaternion:Mul(quat)
	if props.relativerotate then
		-- For each initial transform, get the offset from the gizmo position, and then
		-- apply rotation.
		local ang = rotationQuaternion:Angle()
		local offsetPos =
			WorldToLocal(initialTransform:GetTranslation(), angle_zero, props.finalPos, initialTransform:GetAngles())
		local pos = LocalToWorld(offsetPos, ang, props.finalPos, ang)
		scaleFreeTransform:SetTranslation(pos)
		scaleFreeTransform:SetAngles(ang)
	else
		scaleFreeTransform:SetAngles(rotationQuaternion:Angle())
	end

	scaleFreeTransform:SetAngles(rotationQuaternion:Angle())
	-- We set the scaleFree transform first, and then scale.
	-- Because if we don't do this, mouse movement will scale with how big the
	-- transform is
	transform:Set(scaleFreeTransform)
	transform:SetScale(initialScale)
	return transform
end

function ball:PostTransform(transform, locals, parents, props, output)
	if not props.childrenRotate then return end

	local worldMatrix = {}
	local worldMatrixCount = 0
	for i, localMatrixInfo in ipairs(locals) do
		local childBone = localMatrixInfo[1]
		local localChildMatrix = localMatrixInfo[2]
		local parentBone = parents[childBone]
		if not worldMatrix[parentBone] then
			if worldMatrixCount == 0 then
				worldMatrix[parentBone] = transform
				worldMatrixCount = 1
			end
		end

		if localChildMatrix then
			local newMatrix = worldMatrix[parentBone] * localChildMatrix
			output[childBone] = newMatrix
			worldMatrix[childBone] = newMatrix
			worldMatrixCount = worldMatrixCount + 1
		end
	end
end

function ball:FinishTransform() end

function ball:GetDirection()
	return Vector()
end

---@param theme Theme
function ball:UpdateTheme(theme)
	self._color = ColorAlpha(theme.gizmo.ball, 24)
	self._selectedColor = ColorAlpha(theme.gizmo.ball, 48)
end

---@return GizmoBall ball
local function initialize()
	local base = ball:Init()

	base._color = Color(255, 255, 0, 24)
	base._selectedColor = Color(255, 255, 0, 48)
	base.xDelta = 0
	base.yDelta = 0
	base.xi = 0
	base.yi = 0
	base.dx = 0
	base.dy = 0
	if RagdollPoser.Themes then
		base:UpdateTheme(RagdollPoser.Themes:GetCurrentTheme())
	end

	---@cast base GizmoBall
	return base
end

if RagdollPoser.Gizmo and not RagdollPoser.Gizmo:IsRefreshing() then
	hook.Run("RagdollPoser_Gizmo_Refresh", "ball")
end

return initialize
