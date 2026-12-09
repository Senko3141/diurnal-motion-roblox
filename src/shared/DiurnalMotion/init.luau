--!strict
--[[
	DiurnalMotion
	Long-exposure star-trail ("diurnal motion") effects for Roblox.

	UI background:

		local DiurnalMotion = require(path.to.DiurnalMotion)

		local sky = DiurnalMotion.new({
			Parent = screenGui, -- any ScreenGui, Frame, SurfaceGui, ...
			Preset = "Classic",
		})
		sky:Reveal()

	In the 3D sky: see DiurnalMotion.Celestial (a child module).

	How it works
	------------
	Every trail sits on a ring: a square Frame rounded into a circle by a
	UICorner and outlined by a UIStroke, with a UIGradient on the stroke masking
	it down to a few arcs (see Profiles.luau). A few hundred rings hold a couple
	thousand trails. They all live inside one "Sky" Frame centred on the pole, so
	spinning the whole sky is a single Rotation write per frame.
]]

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Presets = require(script.Presets)
local Profiles = require(script.Profiles)

export type ColorWeight = Presets.ColorWeight
export type PoleGlow = Presets.PoleGlow
export type Settings = Presets.Settings
export type Config = Presets.Config

export type Stats = {
	Rings: number,
	Trails: number,
	Halos: number,
	Instances: number,
}

type Ring = {
	Stroke: UIStroke,
	Halo: UIStroke?,
	Radius: number, -- 0..1 of the sky's radius
	Opacity: number, -- full opacity, edge fade included
	Thickness: number,
	HaloThickness: number,
	Shown: number, -- reveal progress, 0..1
	Applied: number, -- the visibility last written to the strokes (-1 = unknown)
}

type Tween<T> = {
	From: T,
	To: T,
	Elapsed: number,
	Duration: number,
}

type RevealState = {
	Elapsed: number,
	Duration: number,
}

type Fields = {
	Instance: Frame,
	Settings: Settings,

	_seed: number,
	_zIndex: number,
	_bounds: "Cover" | "Circle",
	_rotateFrame: boolean,
	_sky: Frame,
	_layer: Frame?,
	_glow: Frame?,
	_glowDiscs: { Frame },
	_glowOpacity: number,
	_glowShown: number,
	_poleStar: Frame?,
	_starShown: number,
	_rings: { Ring },
	_trails: number,
	_halos: number,

	_angle: number,
	_speed: number,
	_playing: boolean,
	_visibility: number,
	_speedTween: Tween<number>?,
	_poleTween: Tween<UDim2>?,
	_fade: Tween<number>?,
	_reveal: RevealState?,
	_thicknessScale: number,

	_connections: { RBXScriptConnection },
	_destroyed: boolean,
}

local DiurnalMotion = {}
DiurnalMotion.__index = DiurnalMotion

--[[ Named looks, the order they're listed in, and the default settings. ]]
DiurnalMotion.Presets = Presets.Looks
DiurnalMotion.PresetNames = Presets.Order
DiurnalMotion.Defaults = Presets.Defaults

export type DiurnalMotion = typeof(setmetatable({} :: Fields, DiurnalMotion))

local REFERENCE_SIZE = 1080 -- Thickness is authored for a 1080px-tall view
local MIN_THICKNESS = 0.5
local HALO_WIDTH = 2.6 -- halo stroke = star stroke * HALO_WIDTH + HALO_PAD
local HALO_PAD = 1.6
local GLOW_DISCS = 14
local GLOW_FALLOFF = 1.5 -- >1 piles discs near the pole for a softer edge
local REVEAL_SWEEP = 0.7 -- share of a reveal spent sweeping out from the pole
local REVEAL_SOFTNESS = 0.22 -- width of the reveal's wavefront, in sky radii
local POLE_STAR_OFFSET = 0.004 -- the pole star's distance from the pole, as a share of the sky's size
local POLE_STAR_HALO = 0.22

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function smoothstep(t: number): number
	return t * t * (3 - 2 * t)
end

local function easeOutCubic(t: number): number
	return 1 - (1 - t) ^ 3
end

local function newSeed(): number
	return Random.new():NextInteger(0, 2 ^ 31 - 1)
end

local function round(parent: GuiObject)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = parent
end

local function pickColor(rng: Random, colors: { ColorWeight }, totalWeight: number): Color3
	local roll = rng:NextNumber() * totalWeight
	for _, entry in colors do
		roll -= math.max(entry.Weight, 0)
		if roll <= 0 then
			return entry.Color
		end
	end
	return colors[#colors].Color
end

local function newRing(
	radius: number,
	color: Color3,
	thickness: number,
	mask: NumberSequence,
	rotation: number,
	zIndex: number
): (Frame, UIStroke)
	local frame = Instance.new("Frame")
	frame.Name = "Ring"
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.Size = UDim2.fromScale(radius, radius)
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.ZIndex = zIndex
	round(frame)

	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = thickness
	stroke.Transparency = 1 -- set by _applyOpacity
	stroke.Parent = frame

	local gradient = Instance.new("UIGradient")
	gradient.Transparency = mask
	gradient.Rotation = rotation
	gradient.Parent = stroke

	return frame, stroke
end

--[[
	Creates a new star-trail sky. It fills `config.Parent` (or parent
	`sky.Instance` yourself) and starts spinning unless AutoPlay is false.
]]
function DiurnalMotion.new(config: Config?): DiurnalMotion
	local options: Config = config or {}
	local settings = Presets.resolve(options)
	local zIndex = options.ZIndex or 1

	local root = Instance.new("Frame")
	root.Name = "DiurnalMotion"
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundTransparency = 1
	root.BorderSizePixel = 0
	root.ClipsDescendants = true
	root.ZIndex = zIndex

	local sky = Instance.new("Frame")
	sky.Name = "Sky"
	sky.AnchorPoint = Vector2.new(0.5, 0.5)
	sky.Position = settings.Pole
	sky.BackgroundTransparency = 1
	sky.BorderSizePixel = 0
	sky.ZIndex = zIndex + 2

	local self = setmetatable({
		Instance = root,
		Settings = settings,

		_seed = options.Seed or newSeed(),
		_zIndex = zIndex,
		_bounds = if options.Bounds == "Circle" then "Circle" else "Cover",
		_rotateFrame = options.RotateFrame ~= false,
		_sky = sky,
		_layer = nil,
		_glow = nil,
		_glowDiscs = {},
		_glowOpacity = 0,
		_glowShown = 1,
		_poleStar = nil,
		_starShown = 1,
		_rings = {},
		_trails = 0,
		_halos = 0,

		_angle = 0,
		_speed = settings.Speed,
		_playing = options.AutoPlay ~= false,
		_visibility = 1,
		_speedTween = nil,
		_poleTween = nil,
		_fade = nil,
		_reveal = nil,
		_thicknessScale = 1,

		_connections = {},
		_destroyed = false,
	} :: Fields, DiurnalMotion)

	self:_buildBackground()
	self:_buildPoleGlow()
	sky.Parent = root
	self:_buildPoleStar()
	self:_buildRings()
	self:_buildVignette()

	if options.Parent then
		root.Parent = options.Parent
	end
	-- AbsoluteSize is accurate once parented; later resizes come through the signal below.
	self:_layout()

	table.insert(
		self._connections,
		root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			self:_layout()
		end)
	)

	local stepSignal = if RunService:IsClient() then RunService.PreRender else RunService.Heartbeat
	table.insert(
		self._connections,
		stepSignal:Connect(function(deltaTime: number)
			self:_step(deltaTime)
		end)
	)

	return self
end

--[[ Starts (or resumes) spinning. ]]
function DiurnalMotion.Play(self: DiurnalMotion)
	self._playing = true
end

--[[ Freezes the sky where it is. Reveals and fades still finish. ]]
function DiurnalMotion.Pause(self: DiurnalMotion)
	self._playing = false
end

function DiurnalMotion.IsPlaying(self: DiurnalMotion): boolean
	return self._playing
end

--[[
	Sets the spin speed in degrees per second (positive is counter-clockwise).
	With a duration, the change eases out over that many seconds.
]]
function DiurnalMotion.SetSpeed(self: DiurnalMotion, speed: number, duration: number?)
	self.Settings.Speed = speed
	if duration and duration > 0 then
		self._speedTween = { From = self._speed, To = speed, Elapsed = 0, Duration = duration }
	else
		self._speedTween = nil
		self._speed = speed
	end
end

--[[ The current spin speed, including any SetSpeed easing in progress. ]]
function DiurnalMotion.GetSpeed(self: DiurnalMotion): number
	return self._speed
end

--[[
	How far the sky has turned, in degrees (0 to 360, counter-clockwise).
	Useful when something else does the rotating (see RotateFrame).
]]
function DiurnalMotion.GetAngle(self: DiurnalMotion): number
	return self._angle
end

--[[
	Moves the pole (the point the sky turns around). UDim2 inside the parent;
	values outside 0..1 put the pole off-screen. With a duration, it glides there.
]]
function DiurnalMotion.SetPole(self: DiurnalMotion, pole: UDim2, duration: number?)
	if duration and duration > 0 then
		self._poleTween = { From = self.Settings.Pole, To = pole, Elapsed = 0, Duration = duration }
	else
		self._poleTween = nil
		self.Settings.Pole = pole
		self:_layout()
	end
end

--[[
	Fades the trails in from the pole outward while the sky spins up fast and
	settles to its normal speed. Default duration: 3 seconds. Cancels any fade.
]]
function DiurnalMotion.Reveal(self: DiurnalMotion, duration: number?)
	self._fade = nil
	self._visibility = 1
	self._reveal = { Elapsed = 0, Duration = math.max(duration or 3, 0.05) }
	self:_updateReveal(0)
end

--[[
	Fades the whole effect to a visibility between 0 (hidden) and 1 (normal).
	Without a duration the change is instant.
]]
function DiurnalMotion.FadeTo(self: DiurnalMotion, visibility: number, duration: number?)
	local target = math.clamp(visibility, 0, 1)
	if duration and duration > 0 then
		self._fade = { From = self._visibility, To = target, Elapsed = 0, Duration = duration }
	else
		self._fade = nil
		self._visibility = target
		self:_applyOpacity()
	end
end

function DiurnalMotion.GetVisibility(self: DiurnalMotion): number
	return self._visibility
end

--[[ Rebuilds the star field with a new seed (random if omitted), keeping every other setting. ]]
function DiurnalMotion.Regenerate(self: DiurnalMotion, seed: number?)
	self._seed = seed or newSeed()
	self:_buildRings()
end

--[[ Counts, handy for tuning Rings against your performance budget. ]]
function DiurnalMotion.GetStats(self: DiurnalMotion): Stats
	return {
		Rings = #self._rings,
		Trails = self._trails,
		Halos = self._halos,
		Instances = #self.Instance:GetDescendants() + 1,
	}
end

function DiurnalMotion.Destroy(self: DiurnalMotion)
	if self._destroyed then
		return
	end
	self._destroyed = true
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._rings)
	table.clear(self._glowDiscs)
	self.Instance:Destroy()
end

-- Building -----------------------------------------------------------------

function DiurnalMotion._buildBackground(self: DiurnalMotion)
	local colors = self.Settings.Background
	if not colors then
		return
	end

	local background = Instance.new("Frame")
	background.Name = "Background"
	background.Size = UDim2.fromScale(1, 1)
	background.BackgroundColor3 = Color3.new(1, 1, 1)
	background.BorderSizePixel = 0
	background.ZIndex = self._zIndex

	local gradient = Instance.new("UIGradient")
	gradient.Color = colors
	gradient.Rotation = 90
	gradient.Parent = background

	background.Parent = self.Instance
end

function DiurnalMotion._buildPoleGlow(self: DiurnalMotion)
	local glowSettings = self.Settings.PoleGlow
	if not glowSettings then
		return
	end

	local glow = Instance.new("Frame")
	glow.Name = "PoleGlow"
	glow.AnchorPoint = Vector2.new(0.5, 0.5)
	glow.BackgroundTransparency = 1
	glow.BorderSizePixel = 0
	glow.ZIndex = self._zIndex + 1

	-- Stacked translucent discs: opacity at the pole = 1 - (1 - perDisc) ^ GLOW_DISCS = Intensity.
	local intensity = math.clamp(glowSettings.Intensity, 0, 0.99)
	self._glowOpacity = 1 - (1 - intensity) ^ (1 / GLOW_DISCS)
	for i = GLOW_DISCS, 1, -1 do
		local size = (i / GLOW_DISCS) ^ GLOW_FALLOFF
		local disc = Instance.new("Frame")
		disc.Name = "Disc"
		disc.AnchorPoint = Vector2.new(0.5, 0.5)
		disc.Position = UDim2.fromScale(0.5, 0.5)
		disc.Size = UDim2.fromScale(size, size)
		disc.BackgroundColor3 = glowSettings.Color
		disc.BackgroundTransparency = 1 - self._glowOpacity
		disc.BorderSizePixel = 0
		disc.ZIndex = self._zIndex + 1
		round(disc)
		disc.Parent = glow
		table.insert(self._glowDiscs, disc)
	end

	glow.Parent = self.Instance
	self._glow = glow
end

function DiurnalMotion._buildPoleStar(self: DiurnalMotion)
	if not self.Settings.PoleStar then
		return
	end

	-- Sits just off the pole, so it traces a tiny circle as the sky turns.
	local star = Instance.new("Frame")
	star.Name = "PoleStar"
	star.AnchorPoint = Vector2.new(0.5, 0.5)
	star.Position = UDim2.fromScale(0.5 + POLE_STAR_OFFSET, 0.5)
	star.Size = UDim2.fromOffset(3, 3)
	star.BackgroundColor3 = Color3.fromRGB(255, 250, 240)
	star.BorderSizePixel = 0
	star.ZIndex = self._zIndex + 2
	round(star)

	local halo = Instance.new("UIStroke")
	halo.Color = Color3.fromRGB(255, 244, 225)
	halo.Thickness = 3
	halo.Transparency = 1 - POLE_STAR_HALO
	halo.Parent = star

	star.Parent = self._sky
	self._poleStar = star
end

function DiurnalMotion._buildRings(self: DiurnalMotion)
	local settings = self.Settings
	local rng = Random.new(self._seed)
	local profiles = Profiles.get(settings)
	local zIndex = self._zIndex + 2
	local scale = self._thicknessScale

	local totalWeight = 0
	for _, entry in settings.Colors do
		totalWeight += math.max(entry.Weight, 0)
	end

	-- Built off-tree and parented once, so a rebuild is a single insert.
	local layer = Instance.new("Frame")
	layer.Name = "Trails"
	layer.Size = UDim2.fromScale(1, 1)
	layer.BackgroundTransparency = 1
	layer.BorderSizePixel = 0
	layer.ZIndex = zIndex

	local rings: { Ring } = table.create(settings.Rings)
	local trails, halos = 0, 0
	local inner2 = settings.InnerRadius * settings.InnerRadius
	local edgeStart = 1 - settings.EdgeFade

	for _ = 1, settings.Rings do
		-- sqrt keeps star density even per unit of area, like a real sky
		local radius = math.sqrt(inner2 + (1 - inner2) * rng:NextNumber())
		local magnitude = rng:NextNumber() ^ settings.BrightnessCurve
		local color = pickColor(rng, settings.Colors, totalWeight):Lerp(Color3.new(1, 1, 1), magnitude * settings.WhitenBright)
		local thickness = lerp(settings.Thickness.Min, settings.Thickness.Max, magnitude)
		local opacity = lerp(settings.Brightness.Min, settings.Brightness.Max, magnitude)
		local profile = profiles[rng:NextInteger(1, #profiles)]
		local rotation = rng:NextNumber(0, 360)

		if settings.EdgeFade > 0 and radius > edgeStart then
			opacity *= 1 - smoothstep(math.clamp((radius - edgeStart) / settings.EdgeFade, 0, 1))
		end

		local halo: UIStroke? = nil
		local haloThickness = 0
		if magnitude >= settings.GlowThreshold and settings.GlowThreshold < 1 then
			haloThickness = thickness * HALO_WIDTH + HALO_PAD
			local haloFrame, haloStroke = newRing(radius, color, haloThickness * scale, profile.Sequence, rotation, zIndex)
			haloFrame.Name = "Halo"
			haloFrame.Parent = layer
			halo = haloStroke
			halos += 1
		end

		local frame, stroke = newRing(
			radius,
			color,
			math.max(thickness * scale, MIN_THICKNESS),
			profile.Sequence,
			rotation,
			zIndex
		)
		frame.Parent = layer

		trails += profile.Trails
		table.insert(rings, {
			Stroke = stroke,
			Halo = halo,
			Radius = radius,
			Opacity = opacity,
			Thickness = thickness,
			HaloThickness = haloThickness,
			Shown = 1,
			Applied = -1,
		})
	end

	local old = self._layer
	self._rings = rings
	self._trails = trails
	self._halos = halos
	self._layer = layer

	local reveal = self._reveal
	if reveal then
		self:_updateReveal(math.clamp(reveal.Elapsed / reveal.Duration, 0, 1))
	else
		self:_applyOpacity()
	end

	layer.Parent = self._sky
	if old then
		old:Destroy()
	end
end

function DiurnalMotion._buildVignette(self: DiurnalMotion)
	local strength = self.Settings.Vignette
	if strength <= 0 then
		return
	end

	local vignette = Instance.new("Frame")
	vignette.Name = "Vignette"
	vignette.Size = UDim2.fromScale(1, 1)
	vignette.BackgroundTransparency = 1
	vignette.BorderSizePixel = 0
	vignette.ZIndex = self._zIndex + 3

	local fade = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1 - strength),
		NumberSequenceKeypoint.new(0.45, 1 - strength * 0.35),
		NumberSequenceKeypoint.new(1, 1),
	})

	-- { size, position, gradient rotation (points away from the edge) }
	local edges: { { any } } = {
		{ UDim2.fromScale(1, 0.4), UDim2.fromScale(0, 0), 90 }, -- top
		{ UDim2.fromScale(1, 0.4), UDim2.fromScale(0, 0.6), 270 }, -- bottom
		{ UDim2.fromScale(0.3, 1), UDim2.fromScale(0, 0), 0 }, -- left
		{ UDim2.fromScale(0.3, 1), UDim2.fromScale(0.7, 0), 180 }, -- right
	}
	for _, edge in edges do
		local frame = Instance.new("Frame")
		frame.Name = "Edge"
		frame.Size = edge[1]
		frame.Position = edge[2]
		frame.BackgroundColor3 = Color3.new(0, 0, 0)
		frame.BorderSizePixel = 0
		frame.ZIndex = self._zIndex + 3

		local gradient = Instance.new("UIGradient")
		gradient.Transparency = fade
		gradient.Rotation = edge[3]
		gradient.Parent = frame

		frame.Parent = vignette
	end

	vignette.Parent = self.Instance
end

-- Runtime ------------------------------------------------------------------

function DiurnalMotion._layout(self: DiurnalMotion)
	if self._destroyed then
		return
	end

	local size = self.Instance.AbsoluteSize
	if size.X < 2 or size.Y < 2 then
		local camera = Workspace.CurrentCamera
		size = if camera then camera.ViewportSize else Vector2.new(1920, 1080)
	end

	local pole = self.Settings.Pole
	local center = Vector2.new(pole.X.Scale * size.X + pole.X.Offset, pole.Y.Scale * size.Y + pole.Y.Offset)
	local diameter
	if self._bounds == "Circle" then
		-- the largest circle around the pole that fits inside the parent
		local reach = math.min(center.X, size.X - center.X, center.Y, size.Y - center.Y)
		diameter = math.floor(math.max(reach, 8) * 2)
	else
		-- reach the parent's farthest corner, so no edge of the sky shows
		local reach = 0
		for _, corner in { Vector2.zero, Vector2.new(size.X, 0), Vector2.new(0, size.Y), size } do
			reach = math.max(reach, (corner - center).Magnitude)
		end
		diameter = math.ceil(math.max(reach, 16) * 2 + 8)
	end

	self._sky.Position = pole
	self._sky.Size = UDim2.fromOffset(diameter, diameter)

	local glow = self._glow
	local glowSettings = self.Settings.PoleGlow
	if glow and glowSettings then
		local glowDiameter = math.ceil(diameter * glowSettings.Radius)
		glow.Position = pole
		glow.Size = UDim2.fromOffset(glowDiameter, glowDiameter)
	end

	-- Keep strokes looking the same weight across resolutions.
	local scale = math.clamp(math.min(size.X, size.Y) / REFERENCE_SIZE, 0.6, 3)
	if math.abs(scale - self._thicknessScale) > 0.01 then
		self._thicknessScale = scale
		for _, ring in self._rings do
			ring.Stroke.Thickness = math.max(ring.Thickness * scale, MIN_THICKNESS)
			local halo = ring.Halo
			if halo then
				halo.Thickness = ring.HaloThickness * scale
			end
		end
	end
end

-- Works out how far the reveal's wavefront has reached each ring.
function DiurnalMotion._updateReveal(self: DiurnalMotion, progress: number)
	local sweep = math.clamp(progress / REVEAL_SWEEP, 0, 1)
	local front = sweep * (1 + REVEAL_SOFTNESS)
	for _, ring in self._rings do
		ring.Shown = math.clamp((front - ring.Radius) / REVEAL_SOFTNESS, 0, 1)
	end
	self._glowShown = sweep
	self._starShown = math.clamp(front / REVEAL_SOFTNESS, 0, 1)
	self:_applyOpacity()
end

-- Writes reveal progress x visibility into every stroke that changed.
function DiurnalMotion._applyOpacity(self: DiurnalMotion)
	local visibility = self._visibility
	local haloOpacity = self.Settings.GlowOpacity

	for _, ring in self._rings do
		local value = smoothstep(ring.Shown) * visibility
		if value ~= ring.Applied then
			ring.Applied = value
			ring.Stroke.Transparency = 1 - ring.Opacity * value
			local halo = ring.Halo
			if halo then
				halo.Transparency = 1 - ring.Opacity * haloOpacity * value
			end
		end
	end

	local glowValue = smoothstep(self._glowShown) * visibility
	for _, disc in self._glowDiscs do
		disc.BackgroundTransparency = 1 - self._glowOpacity * glowValue
	end

	local star = self._poleStar
	if star then
		local starValue = smoothstep(self._starShown) * visibility
		star.BackgroundTransparency = 1 - starValue
		local halo = star:FindFirstChildOfClass("UIStroke")
		if halo then
			halo.Transparency = 1 - POLE_STAR_HALO * starValue
		end
	end
end

function DiurnalMotion._step(self: DiurnalMotion, deltaTime: number)
	local speedTween = self._speedTween
	if speedTween then
		speedTween.Elapsed += deltaTime
		local alpha = math.clamp(speedTween.Elapsed / speedTween.Duration, 0, 1)
		self._speed = lerp(speedTween.From, speedTween.To, easeOutCubic(alpha))
		if alpha >= 1 then
			self._speedTween = nil
		end
	end

	local poleTween = self._poleTween
	if poleTween then
		poleTween.Elapsed += deltaTime
		local alpha = math.clamp(poleTween.Elapsed / poleTween.Duration, 0, 1)
		self.Settings.Pole = poleTween.From:Lerp(poleTween.To, smoothstep(alpha))
		self:_layout()
		if alpha >= 1 then
			self._poleTween = nil
		end
	end

	local fade = self._fade
	if fade then
		fade.Elapsed += deltaTime
		local alpha = math.clamp(fade.Elapsed / fade.Duration, 0, 1)
		self._visibility = lerp(fade.From, fade.To, smoothstep(alpha))
		if alpha >= 1 then
			self._fade = nil
		end
	end

	local extraSpin = 0
	local reveal = self._reveal
	if reveal then
		reveal.Elapsed += deltaTime
		local progress = math.clamp(reveal.Elapsed / reveal.Duration, 0, 1)
		local direction = if self._speed < 0 then -1 else 1
		extraSpin = direction * self.Settings.RevealSpin * (1 - progress) ^ 2
		self:_updateReveal(progress)
		if progress >= 1 then
			self._reveal = nil
		end
	elseif fade then
		self:_applyOpacity()
	end

	if self._playing then
		local delta = (self._speed + extraSpin) * deltaTime
		if delta ~= 0 then
			self._angle = (self._angle + delta) % 360
			if self._rotateFrame then
				-- GuiObject.Rotation is clockwise, so negate for counter-clockwise speeds
				self._sky.Rotation = -self._angle
			end
		end
	end
end

return DiurnalMotion
