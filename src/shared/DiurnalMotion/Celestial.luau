--!strict
--[[
	DiurnalMotion.Celestial
	Puts the star trails into the 3D world: a field of trails centred on a point
	in the sky (the sun, the moon, or any direction) that you see as part of the
	sky from anywhere you stand.

		local Celestial = require(ReplicatedStorage.Shared.DiurnalMotion.Celestial)

		local vortex = Celestial.new({
			Direction = "Sun", -- or "Moon", or any Vector3
			AngularRadius = 55, -- how far the trails reach across the sky, in degrees
			Preset = "Midnight", -- every DiurnalMotion setting works here too
		})
		vortex:Reveal()

	Create it on the client (LocalScript). Every player who should see it
	creates their own, the same way the server tells them to.

	How it sits in the sky
	----------------------
	The trails are drawn on a SurfaceGui on a flat, invisible part. Every frame
	the part is re-centred on the camera, at a fixed distance along Direction
	and facing the camera, so it acts as if it were infinitely far away: no
	parallax, always the same patch of sky. Seen from the centre, concentric
	circles on a plane are circles around a point in the sky, so the trails turn
	around Direction the way real stars turn around the celestial pole.

	The sky spins by rolling the part around its own axis. The GUI never
	re-lays out, so spinning costs almost nothing.

	Overlay
	-------
	`celestial.Overlay` is a Frame on a second SurfaceGui, drawn above the
	trails and centred on the pole. It does not spin. Put your own sky objects
	in it (an eclipsed sun, a moon, a portal...) and size them with
	:AngularScale(). Its SurfaceGui is `celestial.OverlayGui`.
]]

local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local DiurnalMotion = require(script.Parent)

export type Direction = Vector3 | "Sun" | "Moon"

export type Config = DiurnalMotion.Config & {
	Direction: Direction?, -- centre of the trails in the sky (default "Sun")
	AngularRadius: number?, -- how far the trails reach from Direction, in degrees (1 to 80, default 50)
	Distance: number?, -- studs from the camera; by default the largest the angular radius allows
	Resolution: number?, -- SurfaceGui canvas pixels across (default 2048)
	Brightness: number?, -- SurfaceGui.Brightness of the trails; above ~2 they bloom (default 1.5)
	OverlayBrightness: number?, -- SurfaceGui.Brightness of the overlay (default 1)
}

type DirectionTween = {
	From: Vector3,
	To: Vector3,
	Target: Direction,
	Elapsed: number,
	Duration: number,
}

type Fields = {
	Instance: Part,
	Sky: DiurnalMotion.DiurnalMotion,
	TrailsGui: SurfaceGui,
	OverlayGui: SurfaceGui,
	Overlay: Frame,
	AngularRadius: number,
	Distance: number,

	_direction: Direction,
	_current: Vector3,
	_directionTween: DirectionTween?,
	_bindName: string?,
	_connection: RBXScriptConnection?,
	_destroyed: boolean,
}

local Celestial = {}
Celestial.__index = Celestial

export type Celestial = typeof(setmetatable({} :: Fields, Celestial))

local MAX_PART_SIZE = 2048 -- the engine's limit for a part's size on any axis
local DEFAULT_ANGULAR_RADIUS = 50
local DEFAULT_RESOLUTION = 2048
local DEFAULT_EDGE_FADE = 0.35

-- Config fields Celestial handles itself, rather than passing to DiurnalMotion.
local OWN_FIELDS = {
	Parent = true,
	Direction = true,
	AngularRadius = true,
	Distance = true,
	Resolution = true,
	Brightness = true,
	OverlayBrightness = true,
}

local bindCount = 0

local function resolveDirection(direction: Direction): Vector3
	if direction == "Sun" then
		return Lighting:GetSunDirection()
	elseif direction == "Moon" then
		return Lighting:GetMoonDirection()
	end
	local vector = direction :: Vector3
	if vector.Magnitude < 1e-6 then
		return Vector3.yAxis
	end
	return vector.Unit
end

-- An orientation whose LookVector points back at the camera, so the part's
-- Front face (and its SurfaceGuis) faces the viewer.
local function facing(direction: Vector3): CFrame
	local up = if math.abs(direction.Y) > 0.98 then Vector3.zAxis else Vector3.yAxis
	return CFrame.lookAt(Vector3.zero, -direction, up)
end

local function newSurface(name: string, part: Part, resolution: number, brightness: number, zOffset: number): SurfaceGui
	local gui = Instance.new("SurfaceGui")
	gui.Name = name
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = Vector2.new(resolution, resolution)
	gui.LightInfluence = 0
	gui.Brightness = brightness
	gui.MaxDistance = 0
	gui.ZOffset = zOffset -- SurfaceGuis on the same face draw in ZOffset order
	gui.ClipsDescendants = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = part
	return gui
end

--[[
	Creates a star-trail field in the sky. Takes every DiurnalMotion setting plus
	the Celestial fields in Config. By default it has no background, vignette,
	pole glow or pole star, and its trails fade out toward the edge (EdgeFade).
	Pole and Bounds are fixed: the field is a circle centred on Direction.
]]
function Celestial.new(config: Config?): Celestial
	local options: Config = config or {} :: Config

	local angularRadius = math.clamp(options.AngularRadius or DEFAULT_ANGULAR_RADIUS, 1, 80)
	local tangent = math.tan(math.rad(angularRadius))
	local maxRadius = MAX_PART_SIZE / 2 - 1
	local distance = options.Distance or maxRadius / tangent
	local radius = distance * tangent
	if radius > maxRadius then
		if options.Distance then
			warn(
				`DiurnalMotion.Celestial: Distance {options.Distance} is too far for an AngularRadius of {angularRadius}° `
					.. "(parts are at most 2048 studs wide); moving it closer"
			)
		end
		radius = maxRadius
		distance = radius / tangent
	end
	local resolution = math.clamp(math.floor(options.Resolution or DEFAULT_RESOLUTION), 256, 4096)

	local part = Instance.new("Part")
	part.Name = "DiurnalMotionCelestial"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Locked = true
	part.Transparency = 1
	part.Size = Vector3.new(radius * 2, radius * 2, 0.05)

	local trailsGui = newSurface("Trails", part, resolution, options.Brightness or 1.5, 0)
	local overlayGui = newSurface("Overlay", part, resolution, options.OverlayBrightness or 1, 1)

	local overlay = Instance.new("Frame")
	overlay.Name = "Overlay"
	overlay.AnchorPoint = Vector2.new(0.5, 0.5)
	overlay.Position = UDim2.fromScale(0.5, 0.5)
	overlay.Size = UDim2.fromScale(1, 1)
	overlay.BackgroundTransparency = 1
	overlay.BorderSizePixel = 0
	overlay.Parent = overlayGui

	-- Star settings for DiurnalMotion: the caller's, with sky-friendly defaults.
	local skyConfig: { [string]: any } = {}
	for key, value in options :: any do
		if not OWN_FIELDS[key] then
			skyConfig[key] = value
		end
	end
	local function default(key: string, value: any)
		if (options :: any)[key] == nil then
			skyConfig[key] = value
		end
	end
	default("Background", false)
	default("Vignette", 0)
	default("PoleGlow", false)
	default("PoleStar", false)
	default("EdgeFade", DEFAULT_EDGE_FADE)
	skyConfig.Pole = UDim2.fromScale(0.5, 0.5)
	skyConfig.Bounds = "Circle"
	skyConfig.RotateFrame = false
	skyConfig.Parent = trailsGui

	local sky = DiurnalMotion.new(skyConfig :: any)

	local direction: Direction = options.Direction or "Sun"
	local self = setmetatable({
		Instance = part,
		Sky = sky,
		TrailsGui = trailsGui,
		OverlayGui = overlayGui,
		Overlay = overlay,
		AngularRadius = angularRadius,
		Distance = distance,

		_direction = direction,
		_current = resolveDirection(direction),
		_directionTween = nil,
		_bindName = nil,
		_connection = nil,
		_destroyed = false,
	} :: Fields, Celestial)

	part.Parent = options.Parent or Workspace.CurrentCamera
	self:_update(0)

	-- Run right after the camera moves, so the sky never lags a frame behind it.
	bindCount += 1
	local bindName = `DiurnalMotionCelestial{bindCount}`
	local bound = pcall(function()
		RunService:BindToRenderStep(bindName, Enum.RenderPriority.Camera.Value + 1, function(deltaTime: number)
			self:_update(deltaTime)
		end)
	end)
	if bound then
		self._bindName = bindName
	else
		self._connection = RunService.Heartbeat:Connect(function(deltaTime: number)
			self:_update(deltaTime)
		end)
	end

	return self
end

function Celestial.Play(self: Celestial)
	self.Sky:Play()
end

function Celestial.Pause(self: Celestial)
	self.Sky:Pause()
end

function Celestial.IsPlaying(self: Celestial): boolean
	return self.Sky:IsPlaying()
end

--[[ Degrees per second; positive turns counter-clockwise as you look at it. ]]
function Celestial.SetSpeed(self: Celestial, speed: number, duration: number?)
	self.Sky:SetSpeed(speed, duration)
end

function Celestial.GetSpeed(self: Celestial): number
	return self.Sky:GetSpeed()
end

--[[ The trails fade in from the centre outward while the sky spins up. ]]
function Celestial.Reveal(self: Celestial, duration: number?)
	self.Sky:Reveal(duration)
end

--[[ Fades the trails (not the Overlay) to a visibility from 0 to 1. ]]
function Celestial.FadeTo(self: Celestial, visibility: number, duration: number?)
	self.Sky:FadeTo(visibility, duration)
end

--[[ Fades the trails out, then destroys everything unless keep is true. ]]
function Celestial.FadeOut(self: Celestial, duration: number?, keep: boolean?)
	local time = duration or 2
	self.Sky:FadeTo(0, time)
	if not keep then
		task.delay(time, function()
			self:Destroy()
		end)
	end
end

--[[
	Points the field somewhere else in the sky: "Sun", "Moon" or a Vector3.
	With a duration, it glides there.
]]
function Celestial.SetDirection(self: Celestial, direction: Direction, duration: number?)
	if duration and duration > 0 then
		self._directionTween = {
			From = self._current,
			To = resolveDirection(direction),
			Target = direction,
			Elapsed = 0,
			Duration = duration,
		}
	else
		self._directionTween = nil
		self._direction = direction
		self._current = resolveDirection(direction)
	end
end

--[[ The unit vector from the camera to the centre of the field, this frame. ]]
function Celestial.GetDirection(self: Celestial): Vector3
	return self._current
end

--[[
	How far `degrees` (measured from the centre of the field) reaches on the
	Overlay, as a fraction of its width. A disc with an angular radius r is
	UDim2.fromScale(2 * s, 2 * s) where s = AngularScale(r); a point d degrees
	from the centre is AngularScale(d) away from 0.5.
]]
function Celestial.AngularScale(self: Celestial, degrees: number): number
	return math.tan(math.rad(degrees)) / (2 * math.tan(math.rad(self.AngularRadius)))
end

function Celestial.GetStats(self: Celestial): DiurnalMotion.Stats
	return self.Sky:GetStats()
end

function Celestial.Destroy(self: Celestial)
	if self._destroyed then
		return
	end
	self._destroyed = true
	if self._bindName then
		RunService:UnbindFromRenderStep(self._bindName)
	end
	if self._connection then
		self._connection:Disconnect()
	end
	self.Sky:Destroy()
	self.Instance:Destroy()
end

function Celestial._update(self: Celestial, deltaTime: number)
	if self._destroyed then
		return
	end

	local tween = self._directionTween
	if tween then
		tween.Elapsed += deltaTime
		local alpha = math.clamp(tween.Elapsed / tween.Duration, 0, 1)
		local eased = alpha * alpha * (3 - 2 * alpha)
		local blended = tween.From:Lerp(tween.To, eased)
		self._current = if blended.Magnitude > 1e-4 then blended.Unit else tween.To
		if alpha >= 1 then
			self._directionTween = nil
			self._direction = tween.Target
		end
	else
		self._current = resolveDirection(self._direction)
	end

	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end

	local direction = self._current
	local angle = self.Sky:GetAngle()
	-- Rolling about the part's own Z (which points away from the viewer) by -angle
	-- turns the trails counter-clockwise on screen for positive speeds.
	self.Instance.CFrame = CFrame.new(camera.CFrame.Position + direction * self.Distance)
		* facing(direction)
		* CFrame.Angles(0, 0, -math.rad(angle))
	-- Undo the roll for the overlay so whatever is on it stays put.
	self.Overlay.Rotation = angle
end

return Celestial
