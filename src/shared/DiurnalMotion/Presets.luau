--!strict
--[[
	Default settings and the named looks ("presets") for DiurnalMotion.

	A preset only lists what it changes; everything else falls back to Defaults.
	Precedence when a config is resolved: Defaults < Preset < your own fields.
]]

export type ColorWeight = {
	Color: Color3,
	Weight: number,
}

export type PoleGlow = {
	Color: Color3,
	Radius: number, -- glow diameter as a fraction of the sky's diameter
	Intensity: number, -- 0..1 opacity right at the pole
}

export type Settings = {
	-- Star field
	Rings: number, -- trail rings to build; each one carries 2 to 6 trails
	ArcsPerRing: NumberRange, -- bands per gradient profile (1 to 3); each band draws two mirrored trails
	ArcLength: NumberRange, -- trail length, in degrees of rotation
	ArcGap: NumberRange, -- gap between trails that share a ring, in degrees
	ArcFade: number, -- share of each trail spent fading in and out at either end (0.02 to 0.5)
	Profiles: number, -- distinct gradient masks shared by every ring (keep this small)
	InnerRadius: number, -- empty space around the pole, as a fraction of the sky's radius
	EdgeFade: number, -- outer share of the sky's radius over which trails fade out (0 to 1)

	-- Look of each trail
	Thickness: NumberRange, -- stroke px at 1080p, dimmest to brightest
	Brightness: NumberRange, -- opacity, dimmest to brightest
	BrightnessCurve: number, -- higher means fewer bright stars
	Colors: { ColorWeight }, -- weighted palette
	WhitenBright: number, -- how far the brightest stars are pushed toward white (0 to 1)
	GlowThreshold: number, -- stars brighter than this (0 to 1) get a soft halo; 1 turns halos off
	GlowOpacity: number, -- halo opacity relative to its star

	-- Motion
	Pole: UDim2, -- where the sky turns, inside the parent (it may sit outside the parent)
	Speed: number, -- degrees per second; positive is counter-clockwise
	RevealSpin: number, -- extra degrees per second at the start of :Reveal(), easing out to 0

	-- Atmosphere
	Background: ColorSequence | false, -- vertical gradient, top to bottom; false for transparent
	PoleGlow: PoleGlow | false,
	PoleStar: boolean, -- a small bright star circling just off the pole
	Vignette: number, -- edge darkening, 0 to 1
}

export type Config = {
	Parent: Instance?, -- any GuiObject or LayerCollector (ScreenGui, SurfaceGui, ...)
	Preset: string?, -- name from DiurnalMotion.PresetNames
	Seed: number?, -- same seed + same settings = same sky
	ZIndex: number?, -- base ZIndex; the effect uses ZIndex .. ZIndex + 3
	AutoPlay: boolean?, -- start spinning immediately (default true)
	Bounds: ("Cover" | "Circle")?, -- "Cover" fills the parent to its corners; "Circle" keeps a round field inside it
	RotateFrame: boolean?, -- false: track the angle (GetAngle) but let something else do the rotating

	Rings: number?,
	ArcsPerRing: NumberRange?,
	ArcLength: NumberRange?,
	ArcGap: NumberRange?,
	ArcFade: number?,
	Profiles: number?,
	InnerRadius: number?,
	EdgeFade: number?,
	Thickness: NumberRange?,
	Brightness: NumberRange?,
	BrightnessCurve: number?,
	Colors: { ColorWeight }?,
	WhitenBright: number?,
	GlowThreshold: number?,
	GlowOpacity: number?,
	Pole: UDim2?,
	Speed: number?,
	RevealSpin: number?,
	Background: (ColorSequence | false)?,
	PoleGlow: (PoleGlow | false)?,
	PoleStar: boolean?,
	Vignette: number?,
}

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

local function gradient(stops: { { number | Color3 } }): ColorSequence
	local keypoints = {}
	for _, stop in stops do
		table.insert(keypoints, ColorSequenceKeypoint.new(stop[1] :: number, stop[2] :: Color3))
	end
	return ColorSequence.new(keypoints)
end

-- Defaults double as the "Classic" look: a warm long-exposure photo.
local Defaults: Settings = {
	Rings = 480,
	ArcsPerRing = NumberRange.new(2, 3),
	ArcLength = NumberRange.new(18, 85),
	ArcGap = NumberRange.new(8, 50),
	ArcFade = 0.3,
	Profiles = 24,
	InnerRadius = 0.012,
	EdgeFade = 0,

	Thickness = NumberRange.new(0.7, 2.2),
	Brightness = NumberRange.new(0.16, 1),
	BrightnessCurve = 2.6,
	Colors = {
		{ Color = rgb(238, 238, 242), Weight = 68 },
		{ Color = rgb(255, 226, 192), Weight = 16 },
		{ Color = rgb(255, 196, 140), Weight = 6 },
		{ Color = rgb(200, 218, 255), Weight = 10 },
	},
	WhitenBright = 0.35,
	GlowThreshold = 0.9,
	GlowOpacity = 0.16,

	Pole = UDim2.fromScale(0.58, 0.74),
	Speed = 3,
	RevealSpin = 45,

	Background = gradient({
		{ 0, rgb(4, 4, 7) },
		{ 0.55, rgb(9, 8, 10) },
		{ 1, rgb(26, 18, 13) },
	}),
	PoleGlow = { Color = rgb(84, 62, 46), Radius = 0.55, Intensity = 0.26 },
	PoleStar = true,
	Vignette = 0.55,
}

local Looks: { [string]: Config } = {
	Classic = {},

	Midnight = {
		Pole = UDim2.fromScale(0.5, 0.5),
		Speed = 4,
		ArcLength = NumberRange.new(20, 95),
		Colors = {
			{ Color = rgb(230, 238, 255), Weight = 60 },
			{ Color = rgb(160, 190, 255), Weight = 28 },
			{ Color = rgb(120, 150, 255), Weight = 12 },
		},
		Background = gradient({
			{ 0, rgb(3, 5, 14) },
			{ 1, rgb(10, 16, 38) },
		}),
		PoleGlow = { Color = rgb(40, 70, 150), Radius = 0.45, Intensity = 0.35 },
	},

	Ember = {
		Pole = UDim2.fromScale(0.25, 0.88),
		Speed = 2.5,
		Brightness = NumberRange.new(0.2, 1),
		Colors = {
			{ Color = rgb(255, 214, 150), Weight = 45 },
			{ Color = rgb(255, 176, 96), Weight = 30 },
			{ Color = rgb(255, 140, 70), Weight = 15 },
			{ Color = rgb(255, 240, 220), Weight = 10 },
		},
		Background = gradient({
			{ 0, rgb(6, 3, 2) },
			{ 0.6, rgb(16, 7, 4) },
			{ 1, rgb(48, 20, 8) },
		}),
		PoleGlow = { Color = rgb(150, 70, 24), Radius = 0.6, Intensity = 0.4 },
	},

	Aurora = {
		Pole = UDim2.fromScale(0.5, 1.08),
		Speed = 3,
		ArcLength = NumberRange.new(18, 70),
		Colors = {
			{ Color = rgb(150, 255, 220), Weight = 35 },
			{ Color = rgb(120, 230, 255), Weight = 25 },
			{ Color = rgb(196, 160, 255), Weight = 15 },
			{ Color = rgb(235, 250, 245), Weight = 25 },
		},
		Background = gradient({
			{ 0, rgb(2, 5, 10) },
			{ 0.6, rgb(3, 14, 20) },
			{ 1, rgb(6, 34, 36) },
		}),
		PoleGlow = { Color = rgb(24, 120, 110), Radius = 0.7, Intensity = 0.32 },
	},

	Monochrome = {
		Pole = UDim2.fromScale(0.72, 0.36),
		Speed = 5,
		Colors = { { Color = Color3.new(1, 1, 1), Weight = 1 } },
		WhitenBright = 0,
		Thickness = NumberRange.new(0.6, 1.6),
		GlowThreshold = 1,
		Background = ColorSequence.new(Color3.new(0, 0, 0)),
		PoleGlow = false,
		PoleStar = false,
		Vignette = 0.35,
	},
}

local Order = { "Classic", "Midnight", "Ember", "Aurora", "Monochrome" }

-- Fields of a Config that aren't look settings.
local META_FIELDS = {
	Parent = true,
	Preset = true,
	Seed = true,
	ZIndex = true,
	AutoPlay = true,
	Bounds = true,
	RotateFrame = true,
}

-- Settings that may also be set to `false` to switch a layer off.
local FALSE_ALLOWED = {
	Background = true,
	PoleGlow = true,
}

local function apply(target: { [string]: any }, source: { [string]: any }, origin: string)
	for key, value in source do
		if META_FIELDS[key] then
			continue
		end
		local default = (Defaults :: any)[key]
		if default == nil then
			warn(`DiurnalMotion: unknown setting "{key}" in {origin} was ignored`)
			continue
		end
		local ok = typeof(value) == typeof(default) or (value == false and FALSE_ALLOWED[key] == true)
		if not ok then
			error(`DiurnalMotion: setting "{key}" in {origin} should be a {typeof(default)}, got {typeof(value)}`, 4)
		end
		target[key] = value
	end
end

local function clampRange(range: NumberRange, low: number, high: number): NumberRange
	return NumberRange.new(math.clamp(range.Min, low, high), math.clamp(range.Max, low, high))
end

local function sanitize(settings: Settings)
	settings.Rings = math.clamp(math.floor(settings.Rings), 1, 5000)
	settings.Profiles = math.clamp(math.floor(settings.Profiles), 1, 64)
	settings.ArcsPerRing = clampRange(settings.ArcsPerRing, 1, 3)
	settings.ArcLength = clampRange(settings.ArcLength, 1, 170)
	settings.ArcGap = clampRange(settings.ArcGap, 0, 170)
	settings.ArcFade = math.clamp(settings.ArcFade, 0.02, 0.5)
	settings.InnerRadius = math.clamp(settings.InnerRadius, 0, 0.95)
	settings.EdgeFade = math.clamp(settings.EdgeFade, 0, 1)
	settings.Thickness = clampRange(settings.Thickness, 0.1, 50)
	settings.Brightness = clampRange(settings.Brightness, 0, 1)
	settings.BrightnessCurve = math.max(settings.BrightnessCurve, 0.05)
	settings.WhitenBright = math.clamp(settings.WhitenBright, 0, 1)
	settings.GlowThreshold = math.clamp(settings.GlowThreshold, 0, 1)
	settings.GlowOpacity = math.clamp(settings.GlowOpacity, 0, 1)
	settings.Vignette = math.clamp(settings.Vignette, 0, 1)

	local totalWeight = 0
	for _, entry in settings.Colors do
		totalWeight += math.max(entry.Weight, 0)
	end
	if totalWeight <= 0 then
		warn("DiurnalMotion: Colors needs at least one entry with Weight > 0; using the defaults")
		settings.Colors = Defaults.Colors
	end
end

local Presets = {}

Presets.Defaults = table.freeze(table.clone(Defaults))
Presets.Looks = table.freeze(Looks)
Presets.Order = table.freeze(Order)

--[[
	Merges Defaults, the chosen preset and the caller's own fields into one
	complete Settings table.
]]
function Presets.resolve(config: Config?): Settings
	local settings = table.clone(Defaults)
	local user = config or {}

	local presetName = user.Preset
	if presetName ~= nil then
		local look = Looks[presetName]
		if not look then
			error(`DiurnalMotion: unknown preset "{presetName}" (expected one of: {table.concat(Order, ", ")})`, 3)
		end
		apply(settings :: any, look :: any, `preset "{presetName}"`)
	end

	apply(settings :: any, user :: any, "config")
	sanitize(settings)
	return settings
end

return Presets
