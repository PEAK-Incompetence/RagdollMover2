--- "Omniposition" gizmo: move something relative to your view plane

local VECTOR_ONE = RagdollPoser.Constants.VECTOR_ONE

---@module "gizmo/base"
---@class GizmoOmni: GizmoBase
---@field _color Color
---@field eyePos Vector
---@field eyeAng Angle
---@field eyeVec Vector
local omni = include("base.lua")

local dxLevel = render.GetDXLevel()
local dx11 = dxLevel >= 110 and dxLevel <= 114

local tempMin, tempMax = Vector(-1, -1, -1), Vector(1, 1, 1)
local centerPadding = 0.05

local developer = GetConVar("developer")

local scaleMultiplier = 0.05

---@param eyepos Vector
---@param direction Vector
---@param props GizmoProps
---@return Vector? intersectionPoint
function omni:Intersect(eyepos, direction, props)
	render.SetColorMaterialIgnoreZ()
	local scale = props.scale

	local angle = props.orientation == RagdollPoser.Gizmo.Orientation.Local and props.ang or angle_zero
	if developer:GetBool() then
		render.DrawBox(props.finalPos, angle, tempMin * scale * scaleMultiplier, tempMax * scale * scaleMultiplier)
	end
	local result = util.IntersectRayWithOBB(
		eyepos,
		direction * 16384,
		props.finalPos,
		angle,
		tempMin * scale * scaleMultiplier,
		tempMax * scale * scaleMultiplier
	)
	if result then
		debugoverlay.Box(result, tempMin, tempMax, 0.1)
	end
	return result
end

local YELLOW = Color(255, 255, 0)

---@param props GizmoProps
---@param selected boolean
function omni:Draw(props, selected)
	local color = selected and YELLOW or self._color

	local scale = props.scale
	render.SetColorMaterialIgnoreZ()
	-- literally a square breh
	cam.IgnoreZ(true)
	render.DrawSprite(props.finalPos, scale * scaleMultiplier, scale * scaleMultiplier, color)
	cam.IgnoreZ(false)
	if RagdollPoser.Gizmo:IsMoving() and props.snap and self.eyeVec then
		self:DrawGrid(props.finalPos, self.eyeVec, scale, props.width, props.snapValue)
	end
end

---@param props GizmoProps
---@param themeProps table
---@param client ClientEntity
---@param bone integer
---@param accumulations number[]
---@param initials table
function omni:DrawMoving2D(props, themeProps, client, bone, accumulations, initials)
	local x, y = input.GetCursorPos()

	local move = Format("%.2f", accumulations[1])

	draw.SimpleTextOutlined(
		move,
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
---@return Vector axis
function omni:GetDirection(props)
	return vector_origin
end

local sharedDeltaProps = {
	Vector(),
	Vector(),
	Vector(),
}

local mirrorMatrix = Matrix()
mirrorMatrix:Identity()

function omni:ProcessDelta(start, endPos, props, mirrorAxis, eyeDelta)
	local eyePos, eyeVec, eyeAng = self.eyePos, self.eyeVec, self.eyeAng
	local forward = eyeAng:Forward()
	local back = -forward

	local startHit = (
		util.IntersectRayWithPlane(eyePos + eyeDelta, start * 16384, props.finalPos + eyeDelta, back) or start
	)
	local endHit = (
		util.IntersectRayWithPlane(eyePos + eyeDelta, endPos * 16384, props.finalPos + eyeDelta, back) or endPos
	)

	sharedDeltaProps[1]:Set(endHit)
	sharedDeltaProps[1]:Sub(startHit)
	sharedDeltaProps[1]:Add(self:ProjectVectorToPlane(eyeDelta, back))

	if mirrorAxis >= 0 then
		local length = sharedDeltaProps[1]:Length()
		local vector = sharedDeltaProps[1]:Angle()
		vector:RotateAroundAxis(eyeAng:Up(), 180)
		sharedDeltaProps[1]:Set(vector:Forward())
		sharedDeltaProps[1]:Mul(length)
	end

	sharedDeltaProps[2]:Set(startHit)
	sharedDeltaProps[3]:Set(endHit)

	return sharedDeltaProps
end

function omni:PreTransform(v)
	local eyePos, eyeVec, eyeAng = RagdollPoser.View:GetView()

	self.eyePos = eyePos
	self.eyeVec = eyeVec
	self.eyeAng = eyeAng

	return v
end

function omni:UpdateOrientation(orientation, props) end

-- Try to prevent some matrix creations to avoid gc cycles
local scaleFreeTransform = Matrix()
scaleFreeTransform:Identity()

---@param directions Vector[]
---@param deltaProps DeltaProps
---@param transform VMatrix
---@param accumulations number[]
---@param props GizmoProps
function omni:Transform(directions, deltaProps, transform, accumulations, initials, props)
	local delta = deltaProps[1]
	local vector = directions[1]

	scaleFreeTransform:Set(transform)
	scaleFreeTransform:SetScale(VECTOR_ONE)

	local eyePos, eyeVec, eyeAng = self.eyePos, self.eyeVec, self.eyeAng

	local right = self.eyeAng:Right()
	local up = self.eyeAng:Up()
	local rightLength = right:Dot(delta)
	local upLength = up:Dot(delta)

	if props.precision then
		rightLength = rightLength * 0.5
		upLength = upLength * 0.5
	end

	accumulations[1] = accumulations[1] + rightLength
	accumulations[2] = accumulations[2] + upLength
	local lastSnap = initials[1]
	if not lastSnap then
		lastSnap = 0
		local initialTransform = Matrix()
		initialTransform:Set(transform)
		initials[1] = lastSnap
		initials[2] = lastSnap
		initials[3] = initialTransform
		-- This needs to handle multiple bones, so we need to use the gizmo position as the
		-- origin point for this
		initials[4] = initialTransform:GetTranslation() - props.finalPos
	end

	if props.snap then
		local rightSnap = math.Truncate(accumulations[1] / props.snapValue) * props.snapValue
		local upSnap = math.Truncate(accumulations[2] / props.snapValue) * props.snapValue
		rightLength = rightSnap - initials[1]
		upLength = upSnap - initials[2]
		initials[1] = rightSnap
		initials[2] = upSnap
	end

	local trace = RagdollPoser.View:GetTrace()

	local scale = transform:GetScale()
	local movement = right * rightLength + up * upLength
	movement:Rotate(scaleFreeTransform:GetInverse():GetAngles())
	local moveDelta = movement / scale
	if props.attach and trace.HitPos then
		if not initials[5] then
			-- Store the transform at the point when we press our
			-- attach to surface button
			initials[5] = Matrix()
			initials[5]:Set(transform)
		end
		transform:SetTranslation(trace.HitPos + initials[4])
		-- Continue moving the transform behind the scene
		-- so when we attach back, we return to this position
		initials[5]:Translate(moveDelta)
	else
		if props._attachBack then
			-- Go back to the plane
			transform:Set(initials[5])
			initials[5] = nil
		end
		transform:Translate(moveDelta)
	end
	debugoverlay.Axis(transform:GetTranslation(), transform:GetAngles(), 1, 0.1, true)
	debugoverlay.Line(transform:GetTranslation(), transform:GetTranslation() + delta * 10, 0.5)

	return transform
end

function omni:PostTransform(transform, locals, parents, props, output)
	if not props.childrenMove then return end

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

---@param theme Theme
function omni:UpdateTheme(theme)
	self._color = theme.gizmo.omni
end

---@return GizmoOmni arrow
local function initialize()
	local base = omni:Init()
	---@cast base GizmoOmni

	-- TODO: Make the omni gizmo customizable by the player
	base._color = Color(255, 165, 0, 255)
	if RagdollPoser.Themes then
		base:UpdateTheme(RagdollPoser.Themes:GetCurrentTheme())
	end

	return base
end

if RagdollPoser.Gizmo and not RagdollPoser.Gizmo:IsRefreshing() then
	hook.Run("RagdollPoser_Gizmo_Refresh", "omni")
end

return initialize
