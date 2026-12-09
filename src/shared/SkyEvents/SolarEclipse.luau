--!strict
--[[
	SkyEvents.SolarEclipse
	A total solar eclipse: the moon slides over the sun and the world goes dark.
	At totality the corona flares out, a diamond ring flashes, and star trails
	sweep around the eclipsed sun. Then it all plays back, and the lighting is
	restored to exactly what it was.

		local eclipse = SolarEclipse.new({ StartTime = workspace:GetServerTimeNow() })
		eclipse.Finished:Connect(function()
			print("the sun is back")
		end)

	Everything is a function of the time since StartTime. Give every client the
	same StartTime (from workspace:GetServerTimeNow() on the server) and they
	all see the same moment, including players who join halfway through.

	Lighting: while it runs, the eclipse drives Lighting.Brightness,
	ExposureCompensation, Ambient and OutdoorAmbient, the Atmosphere's Density,
	Haze and Glare, and SunRays intensity. It also hides the real sun and moon (Sky.CelestialBodiesShown)
	and adds its own ColorCorrectionEffect. It records the originals when it
	begins and puts them back when it ends, is stopped, or is destroyed.
]]

local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = script.Parent.Parent
local Celestial = require(Shared:WaitForChild("DiurnalMotion"):WaitForChild("Celestial"))

export type Options = {
	StartTime: number?, -- workspace:GetServerTimeNow() when the moon first touches the sun (default: now)
	Seed: number?, -- same seed = same corona and star field on every client
	Direction: Vector3?, -- where in the sky; default is the sun (or high in the sky if the sun is down)
	Partial: number?, -- seconds from first contact to totality (default 10)
	Totality: number?, -- seconds of totality (default 30)
	Emerge: number?, -- seconds from the end of totality until the moon is gone (default 10)
	SunSize: number?, -- angular radius of the sun, in degrees (default 2.2)
	FieldRadius: number?, -- angular radius of the star-trail field, in degrees (default 60)
	Darkness: number?, -- 0 to 1: how dark totality gets (default 1)
	Preset: string?, -- DiurnalMotion preset for the trails (default "Classic")
	Speed: number?, -- trail spin, degrees per second (default 6)
	Rings: number?, -- trail rings (default 480)
}

export type Phase = "Waiting" | "Partial" | "Totality" | "Emerging" | "Finished"

type Resolved = {
	StartTime: number,
	Seed: number,
	Direction: Vector3,
	Partial: number,
	Totality: number,
	Emerge: number,
	SunSize: number,
	FieldRadius: number,
	Darkness: number,
	Preset: string,
	Speed: number,
	Rings: number,
}

type FaderEntry = {
	Object: Instance,
	Property: string,
	Base: number,
}

type Fader = {
	Entries: { FaderEntry },
	Alpha: number,
}

type LightingState = {
	Brightness: number,
	ExposureCompensation: number,
	Ambient: Color3,
	OutdoorAmbient: Color3,
	Sky: Sky?,
	CelestialBodiesShown: boolean,
	Atmosphere: Atmosphere?,
	Density: number,
	Haze: number,
	Glare: number,
	SunRays: SunRaysEffect?,
	SunRaysIntensity: number,
}

type Faders = {
	Corona: Fader,
	Glare: Fader,
	Sun: Fader,
	Chromosphere: Fader,
	Moon: Fader,
	Diamond: Fader,
}

type Fields = {
	Finished: RBXScriptSignal,
	StartTime: number,
	Duration: number,
	Celestial: Celestial.Celestial,

	_options: Resolved,
	_finishedEvent: BindableEvent,
	_faders: Faders,
	_moon: Frame,
	_diamond: Frame,
	_sunRadius: number,
	_path: Vector2,
	_lighting: LightingState?,
	_grade: ColorCorrectionEffect?,
	_darkness: number,
	_stopping: { Elapsed: number, Duration: number }?,
	_revealed: boolean,
	_faded: boolean,
	_connection: RBXScriptConnection?,
	_done: boolean,
}

local SolarEclipse = {}
SolarEclipse.__index = SolarEclipse

export type SolarEclipse = typeof(setmetatable({} :: Fields, SolarEclipse))

local DEFAULTS = {
	Partial = 10,
	Totality = 30,
	Emerge = 10,
	SunSize = 2.2,
	FieldRadius = 60,
	Darkness = 1,
	Preset = "Classic",
	Speed = 6,
	Rings = 480,
}

local SETTLE = 1.5 -- seconds of plain sun after the moon leaves, before cleanup
local MOON_SCALE = 1.06 -- moon radius / sun radius (slightly bigger, so totality lasts)
local PATH_ANGLE = math.rad(-32) -- the moon crosses from upper right to lower left
local MIN_SUN_ALTITUDE = math.sin(math.rad(12))
local FALLBACK_ALTITUDE = math.rad(50)

local EXPOSURE_STOPS = 3 -- exposure drop at full darkness
local TRAIL_BRIGHTNESS = 1.6
local OVERLAY_BRIGHTNESS = 3.2 -- above Bloom's threshold, so the sun and corona glow

local SUN_COLOR = Color3.fromRGB(255, 249, 234)
local CORONA_COLOR = Color3.fromRGB(255, 243, 226)
local STREAMER_COLOR = Color3.fromRGB(255, 247, 236)
local CHROMOSPHERE_COLOR = Color3.fromRGB(255, 110, 140)
local PROMINENCE_COLOR = Color3.fromRGB(255, 92, 132)
local MOON_COLOR = Color3.fromRGB(10, 11, 16)
local MOON_RIM_COLOR = Color3.fromRGB(95, 105, 140)
local NIGHT_AMBIENT = Color3.fromRGB(28, 34, 58)
local ECLIPSE_TINT = Color3.fromRGB(206, 216, 255)
local WHITE = Color3.new(1, 1, 1)

local STREAMER_FADE = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0),
	NumberSequenceKeypoint.new(0.3, 0.45),
	NumberSequenceKeypoint.new(1, 1),
})
local FLARE_FADE = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1),
	NumberSequenceKeypoint.new(0.5, 0),
	NumberSequenceKeypoint.new(1, 1),
})

-- Helpers ------------------------------------------------------------------

local function clamp01(x: number): number
	return math.clamp(x, 0, 1)
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function smoothstep(t: number): number
	t = clamp01(t)
	return t * t * (3 - 2 * t)
end

-- A 0..1 bump that peaks at `center`, rising over `rise` seconds and falling over `fall`.
local function pulse(t: number, center: number, rise: number, fall: number): number
	if t < center then
		return smoothstep(1 - (center - t) / rise)
	end
	return smoothstep(1 - (t - center) / fall)
end

-- Share of a unit-radius sun hidden by a moon of radius r whose centre is d away.
local function coverage(d: number, r: number): number
	d = math.abs(d)
	if d >= 1 + r then
		return 0
	elseif d <= r - 1 then
		return 1
	elseif d <= 1 - r then
		return r * r
	end
	local a = math.acos(math.clamp((d * d + 1 - r * r) / (2 * d), -1, 1))
	local b = math.acos(math.clamp((d * d + r * r - 1) / (2 * d * r), -1, 1))
	local kite = math.sqrt(math.max((-d + 1 + r) * (d + 1 - r) * (d - 1 + r) * (d + 1 + r), 0))
	return clamp01((a + r * r * b - 0.5 * kite) / math.pi)
end

local function newFader(): Fader
	return { Entries = {}, Alpha = -1 }
end

local function track(fader: Fader, object: Instance, property: string)
	table.insert(fader.Entries, { Object = object, Property = property, Base = (object :: any)[property] })
end

local function setAlpha(fader: Fader, alpha: number)
	if math.abs(alpha - fader.Alpha) < 1e-3 then
		return
	end
	fader.Alpha = alpha
	for _, entry in fader.Entries do
		(entry.Object :: any)[entry.Property] = 1 - (1 - entry.Base) * alpha
	end
end

local function layer(parent: Instance, name: string, zIndex: number): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.ZIndex = zIndex
	frame.Parent = parent
	return frame
end

local function circle(parent: Instance, diameter: number, color: Color3, transparency: number, name: string): Frame
	local zIndex = if parent:IsA("GuiObject") then parent.ZIndex else 1
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.Size = UDim2.fromScale(diameter, diameter)
	frame.BackgroundColor3 = color
	frame.BackgroundTransparency = transparency
	frame.BorderSizePixel = 0
	frame.ZIndex = zIndex
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = frame
	frame.Parent = parent
	return frame
end

-- Stacked translucent discs: a soft radial glow without any image assets.
local function glow(parent: Frame, fader: Fader, count: number, inner: number, outer: number, falloff: number, intensity: number, color: Color3)
	local perDisc = 1 - (1 - intensity) ^ (1 / count)
	for i = count, 1, -1 do
		local diameter = inner + (outer - inner) * (i / count) ^ falloff
		track(fader, circle(parent, diameter, color, 1 - perDisc, "Glow"), "BackgroundTransparency")
	end
end

local function pickDirection(direction: Vector3?): Vector3
	if direction and direction.Magnitude > 1e-6 then
		return direction.Unit
	end
	local sun = Lighting:GetSunDirection()
	if sun.Y >= MIN_SUN_ALTITUDE then
		return sun
	end
	-- The sun is down or too low: put the eclipse high in the sky on the sun's side.
	local flat = Vector3.new(sun.X, 0, sun.Z)
	if flat.Magnitude < 1e-3 then
		flat = Vector3.new(0, 0, -1)
	end
	return (flat.Unit * math.cos(FALLBACK_ALTITUDE) + Vector3.yAxis * math.sin(FALLBACK_ALTITUDE)).Unit
end

local function resolve(options: Options?): Resolved
	local given: Options = options or {}
	return {
		StartTime = given.StartTime or Workspace:GetServerTimeNow(),
		Seed = given.Seed or Random.new():NextInteger(1, 2 ^ 31 - 1),
		Direction = pickDirection(given.Direction),
		Partial = math.max(given.Partial or DEFAULTS.Partial, 1),
		Totality = math.max(given.Totality or DEFAULTS.Totality, 2),
		Emerge = math.max(given.Emerge or DEFAULTS.Emerge, 1),
		SunSize = math.clamp(given.SunSize or DEFAULTS.SunSize, 0.3, 15),
		FieldRadius = math.clamp(given.FieldRadius or DEFAULTS.FieldRadius, 10, 80),
		Darkness = clamp01(given.Darkness or DEFAULTS.Darkness),
		Preset = given.Preset or DEFAULTS.Preset,
		Speed = given.Speed or DEFAULTS.Speed,
		Rings = given.Rings or DEFAULTS.Rings,
	}
end

--[[ Total running time in seconds for these options, cleanup included. ]]
function SolarEclipse.getDuration(options: Options?): number
	local given: Options = options or {}
	local partial = math.max(given.Partial or DEFAULTS.Partial, 1)
	local totality = math.max(given.Totality or DEFAULTS.Totality, 2)
	local emerge = math.max(given.Emerge or DEFAULTS.Emerge, 1)
	return partial + totality + emerge + SETTLE
end

-- Construction -------------------------------------------------------------

function SolarEclipse.new(options: Options?): SolarEclipse
	local resolved = resolve(options)
	local rng = Random.new(resolved.Seed)

	local celestial = Celestial.new({
		Direction = resolved.Direction,
		AngularRadius = resolved.FieldRadius,
		Preset = resolved.Preset,
		Seed = resolved.Seed,
		Speed = resolved.Speed,
		Rings = resolved.Rings,
		InnerRadius = 0.1,
		Brightness = TRAIL_BRIGHTNESS,
		OverlayBrightness = OVERLAY_BRIGHTNESS,
	})
	celestial:FadeTo(0)

	local overlay = celestial.Overlay
	overlay.Visible = false

	local sunRadius = celestial:AngularScale(resolved.SunSize)
	local sunDiameter = sunRadius * 2
	local faders: Faders = {
		Corona = newFader(),
		Glare = newFader(),
		Sun = newFader(),
		Chromosphere = newFader(),
		Moon = newFader(),
		Diamond = newFader(),
	}

	-- Corona: a soft glow plus streamers radiating from the sun's edge.
	local corona = layer(overlay, "Corona", 1)
	-- Lots of faint discs: the exposure compensation multiplies brightness, which
	-- would turn a few strong steps into visible bands.
	glow(corona, faders.Corona, 60, sunDiameter, sunDiameter * 7, 1.9, 0.8, CORONA_COLOR)
	for _ = 1, 64 do
		local angle = rng:NextNumber(0, math.pi * 2)
		local long = rng:NextNumber() < 0.12
		local length = sunRadius * (if long then rng:NextNumber(4.5, 7.5) else rng:NextNumber(0.6, 3.6))
		local width = sunRadius * rng:NextNumber(0.03, 0.12)
		local middle = sunRadius * 0.9 + length / 2

		local streamer = Instance.new("Frame")
		streamer.Name = "Streamer"
		streamer.AnchorPoint = Vector2.new(0.5, 0.5)
		streamer.Position = UDim2.fromScale(0.5 + math.cos(angle) * middle, 0.5 + math.sin(angle) * middle)
		streamer.Size = UDim2.fromScale(length, width)
		streamer.Rotation = math.deg(angle)
		streamer.BackgroundColor3 = STREAMER_COLOR
		streamer.BackgroundTransparency = rng:NextNumber(0.35, 0.7)
		streamer.BorderSizePixel = 0
		streamer.ZIndex = corona.ZIndex
		local fade = Instance.new("UIGradient")
		fade.Transparency = STREAMER_FADE
		fade.Parent = streamer
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0.5, 0)
		corner.Parent = streamer
		streamer.Parent = corona
		track(faders.Corona, streamer, "BackgroundTransparency")
	end

	-- The sun, with a glare that dies away as the moon covers it.
	local glare = layer(overlay, "Glare", 2)
	glow(glare, faders.Glare, 24, sunDiameter, sunDiameter * 3.2, 1.6, 0.7, SUN_COLOR)
	local sunLayer = layer(overlay, "Sun", 3)
	track(faders.Sun, circle(sunLayer, sunDiameter, SUN_COLOR, 0, "Disc"), "BackgroundTransparency")

	-- Chromosphere: a thin pink rim and a few prominences, seen right at totality.
	local chromosphere = layer(overlay, "Chromosphere", 4)
	local rim = circle(chromosphere, sunDiameter * 1.012, CHROMOSPHERE_COLOR, 1, "Rim")
	local rimStroke = Instance.new("UIStroke")
	rimStroke.Color = CHROMOSPHERE_COLOR
	rimStroke.Thickness = 1.5
	rimStroke.Transparency = 0.15
	rimStroke.Parent = rim
	track(faders.Chromosphere, rimStroke, "Transparency")
	for _ = 1, 9 do
		local angle = rng:NextNumber(0, math.pi * 2)
		local blob = circle(chromosphere, sunDiameter * rng:NextNumber(0.03, 0.08), PROMINENCE_COLOR, 0.1, "Prominence")
		blob.Position = UDim2.fromScale(0.5 + math.cos(angle) * sunRadius * 1.03, 0.5 + math.sin(angle) * sunRadius * 1.03)
		track(faders.Chromosphere, blob, "BackgroundTransparency")
	end

	-- The moon.
	local moonLayer = layer(overlay, "Moon", 5)
	local moon = circle(moonLayer, sunDiameter * MOON_SCALE, MOON_COLOR, 0, "Disc")
	local moonRim = Instance.new("UIStroke")
	moonRim.Color = MOON_RIM_COLOR
	moonRim.Thickness = 1
	moonRim.Transparency = 0.75
	moonRim.Parent = moon
	track(faders.Moon, moon, "BackgroundTransparency")
	track(faders.Moon, moonRim, "Transparency")

	-- Diamond ring: a bead of sunlight with a cross flare, at second and third contact.
	local diamondLayer = layer(overlay, "DiamondRing", 6)
	local diamond = Instance.new("Frame")
	diamond.Name = "Bead"
	diamond.AnchorPoint = Vector2.new(0.5, 0.5)
	diamond.Size = UDim2.fromScale(sunDiameter * 0.85, sunDiameter * 0.85)
	diamond.BackgroundTransparency = 1
	diamond.ZIndex = diamondLayer.ZIndex
	diamond.Parent = diamondLayer
	glow(diamond, faders.Diamond, 14, 0.12, 1, 1.4, 0.97, WHITE)
	for _, flare in { { 9, 0 }, { 9, 90 }, { 3.5, 45 }, { 3.5, 135 } } do
		local line = Instance.new("Frame")
		line.Name = "Flare"
		line.AnchorPoint = Vector2.new(0.5, 0.5)
		line.Position = UDim2.fromScale(0.5, 0.5)
		line.Size = UDim2.fromScale(flare[1], 0.045)
		line.Rotation = flare[2]
		line.BackgroundColor3 = WHITE
		line.BackgroundTransparency = 0.05
		line.BorderSizePixel = 0
		line.ZIndex = diamond.ZIndex
		local fade = Instance.new("UIGradient")
		fade.Transparency = FLARE_FADE
		fade.Parent = line
		line.Parent = diamond
		track(faders.Diamond, line, "BackgroundTransparency")
	end

	for _, fader in faders :: { [string]: Fader } do
		setAlpha(fader, 0)
	end

	local finishedEvent = Instance.new("BindableEvent")
	local self = setmetatable({
		Finished = finishedEvent.Event,
		StartTime = resolved.StartTime,
		Duration = resolved.Partial + resolved.Totality + resolved.Emerge + SETTLE,
		Celestial = celestial,

		_options = resolved,
		_finishedEvent = finishedEvent,
		_faders = faders,
		_moon = moon,
		_diamond = diamond,
		_sunRadius = sunRadius,
		_path = Vector2.new(math.cos(PATH_ANGLE), math.sin(PATH_ANGLE)),
		_lighting = nil,
		_grade = nil,
		_darkness = 0,
		_stopping = nil,
		_revealed = false,
		_faded = false,
		_connection = nil,
		_done = false,
	} :: Fields, SolarEclipse)

	self._connection = RunService.PreRender:Connect(function(deltaTime: number)
		self:_update(deltaTime)
	end)

	return self
end

-- Control ------------------------------------------------------------------

function SolarEclipse.GetPhase(self: SolarEclipse): Phase
	if self._done then
		return "Finished"
	end
	local options = self._options
	local t = Workspace:GetServerTimeNow() - self.StartTime
	if t < 0 then
		return "Waiting"
	elseif t < options.Partial then
		return "Partial"
	elseif t < options.Partial + options.Totality then
		return "Totality"
	end
	return "Emerging"
end

--[[ Ends early: everything fades out over fadeTime seconds (default 2), then Finished fires. ]]
function SolarEclipse.Stop(self: SolarEclipse, fadeTime: number?)
	if self._done or self._stopping then
		return
	end
	if not self._lighting then
		-- hadn't begun yet: nothing to fade
		self:_cleanup()
		self._finishedEvent:Fire()
		return
	end
	self._stopping = { Elapsed = 0, Duration = math.max(fadeTime or 2, 0.05) }
end

--[[ Ends immediately and restores the lighting. Finished does not fire. ]]
function SolarEclipse.Destroy(self: SolarEclipse)
	self:_cleanup()
end

-- Runtime ------------------------------------------------------------------

function SolarEclipse._begin(self: SolarEclipse)
	local sky = Lighting:FindFirstChildOfClass("Sky")
	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	local sunRays = Lighting:FindFirstChildOfClass("SunRaysEffect")
	self._lighting = {
		Brightness = Lighting.Brightness,
		ExposureCompensation = Lighting.ExposureCompensation,
		Ambient = Lighting.Ambient,
		OutdoorAmbient = Lighting.OutdoorAmbient,
		Sky = sky,
		CelestialBodiesShown = if sky then sky.CelestialBodiesShown else true,
		Atmosphere = atmosphere,
		Density = if atmosphere then atmosphere.Density else 0,
		Haze = if atmosphere then atmosphere.Haze else 0,
		Glare = if atmosphere then atmosphere.Glare else 0,
		SunRays = sunRays,
		SunRaysIntensity = if sunRays then sunRays.Intensity else 0,
	}

	-- Our own sun takes over from the real one for the duration.
	if sky then
		sky.CelestialBodiesShown = false
	end

	local grade = Instance.new("ColorCorrectionEffect")
	grade.Name = "SolarEclipseGrade"
	grade.Parent = Lighting
	self._grade = grade

	self.Celestial.Overlay.Visible = true
end

function SolarEclipse._applyLighting(self: SolarEclipse, darkness: number)
	local original = self._lighting
	if not original then
		return
	end
	local strength = darkness * self._options.Darkness

	Lighting.Brightness = original.Brightness * (1 - 0.85 * strength)
	Lighting.ExposureCompensation = original.ExposureCompensation - EXPOSURE_STOPS * strength
	Lighting.Ambient = original.Ambient:Lerp(NIGHT_AMBIENT, 0.65 * strength)
	Lighting.OutdoorAmbient = original.OutdoorAmbient:Lerp(NIGHT_AMBIENT, 0.65 * strength)

	local atmosphere = original.Atmosphere
	if atmosphere then
		-- thinner air keeps the moon dark instead of hazed over
		atmosphere.Density = original.Density * (1 - 0.6 * strength)
		atmosphere.Haze = original.Haze * (1 - strength)
		atmosphere.Glare = original.Glare * (1 - strength)
	end
	local sunRays = original.SunRays
	if sunRays then
		sunRays.Intensity = original.SunRaysIntensity * (1 - strength)
	end
	local grade = self._grade
	if grade then
		grade.Saturation = -0.3 * strength
		grade.Contrast = 0.08 * strength
		grade.TintColor = WHITE:Lerp(ECLIPSE_TINT, strength)
	end

	-- Exposure darkens our sky objects too; win it back so they keep their glow.
	local compensation = 2 ^ (EXPOSURE_STOPS * strength)
	self.Celestial.TrailsGui.Brightness = TRAIL_BRIGHTNESS * compensation
	self.Celestial.OverlayGui.Brightness = OVERLAY_BRIGHTNESS * compensation
end

function SolarEclipse._restoreLighting(self: SolarEclipse)
	local original = self._lighting
	if not original then
		return
	end
	self._lighting = nil

	Lighting.Brightness = original.Brightness
	Lighting.ExposureCompensation = original.ExposureCompensation
	Lighting.Ambient = original.Ambient
	Lighting.OutdoorAmbient = original.OutdoorAmbient
	if original.Sky then
		original.Sky.CelestialBodiesShown = original.CelestialBodiesShown
	end
	if original.Atmosphere then
		original.Atmosphere.Density = original.Density
		original.Atmosphere.Haze = original.Haze
		original.Atmosphere.Glare = original.Glare
	end
	if original.SunRays then
		original.SunRays.Intensity = original.SunRaysIntensity
	end
	if self._grade then
		self._grade:Destroy()
		self._grade = nil
	end
end

function SolarEclipse._cleanup(self: SolarEclipse)
	if self._done then
		return
	end
	self._done = true
	if self._connection then
		self._connection:Disconnect()
		self._connection = nil
	end
	self:_restoreLighting()
	self.Celestial:Destroy()
end

function SolarEclipse._finish(self: SolarEclipse)
	if self._done then
		return
	end
	self:_cleanup()
	self._finishedEvent:Fire()
end

-- Where the moon's centre is, in sun radii along the path (positive = the side it came from).
function SolarEclipse._moonOffset(self: SolarEclipse, t: number): number
	local options = self._options
	local inner = MOON_SCALE - 1 -- moon edge flush with the sun's edge, covering it
	local outer = MOON_SCALE + 1 -- discs just touching
	if t < options.Partial then
		return lerp(outer, inner, t / options.Partial)
	elseif t < options.Partial + options.Totality then
		return lerp(inner, -inner, (t - options.Partial) / options.Totality)
	end
	return lerp(-inner, -outer, clamp01((t - options.Partial - options.Totality) / options.Emerge))
end

function SolarEclipse._update(self: SolarEclipse, deltaTime: number)
	if self._done then
		return
	end

	local options = self._options
	local t = Workspace:GetServerTimeNow() - self.StartTime
	if t < 0 then
		return
	end
	if not self._lighting then
		self:_begin()
	end

	local fade = 1
	local stopping = self._stopping
	if stopping then
		stopping.Elapsed += deltaTime
		fade = 1 - clamp01(stopping.Elapsed / stopping.Duration)
		if fade <= 0 then
			self:_finish()
			return
		end
	elseif t >= self.Duration then
		self:_finish()
		return
	end

	local partial, totality = options.Partial, options.Totality
	local totalityEnd = partial + totality
	local moving = totalityEnd + options.Emerge

	-- Moon position and how much of the sun it hides.
	local offset = self:_moonOffset(t)
	local covered = coverage(offset, MOON_SCALE)
	local path = self._path
	local sunRadius = self._sunRadius
	self._moon.Position = UDim2.fromScale(0.5 + path.X * offset * sunRadius, 0.5 + path.Y * offset * sunRadius)

	-- The light sinks as the moon covers more of the sun, then totality drops like a switch.
	local targetDarkness = (if covered >= 1 then 1 else 0.8 * covered ^ 2.5) * fade
	self._darkness += (targetDarkness - self._darkness) * (1 - math.exp(-deltaTime * 6))
	self:_applyLighting(self._darkness)

	local faders = self._faders
	setAlpha(faders.Sun, fade)
	setAlpha(faders.Moon, clamp01(t / 1.5) * clamp01((moving - t) / 1.5) * fade)
	setAlpha(faders.Glare, (1 - covered) ^ 0.6 * fade)
	setAlpha(faders.Corona, smoothstep((t - (partial - 1.6)) / 2.6) * smoothstep((totalityEnd + 1.6 - t) / 2.6) * fade)
	setAlpha(faders.Chromosphere, smoothstep((covered - 0.985) / 0.015) * fade)

	-- Diamond ring: the last bead of sun before totality, and the first after.
	local second = pulse(t, partial - 0.15, 1.4, 0.6)
	local third = pulse(t, totalityEnd + 0.15, 0.6, 1.4)
	local side = if second >= third then -1 else 1
	self._diamond.Position = UDim2.fromScale(0.5 + path.X * side * sunRadius, 0.5 + path.Y * side * sunRadius)
	setAlpha(faders.Diamond, math.max(second, third) * fade)

	-- Star trails sweep in at totality and fade as the sun returns.
	if not self._revealed and not stopping and t >= partial + 0.3 and t < totalityEnd then
		self._revealed = true
		self.Celestial:Reveal(if t < partial + 2 then 4.5 else 1.5)
	end
	if not self._faded and (stopping or t >= totalityEnd - 0.5) then
		self._faded = true
		self.Celestial:FadeTo(0, if stopping then stopping.Duration else 3)
	end
end

return SolarEclipse
