--!strict
--[[
	Gradient "profiles": the transparency masks that cut a full ring into trails.

	A UIGradient is linear. Sampled around a circle at angle θ from the gradient's
	axis, it reads position p = (1 + cos θ) / 2. So any opaque band of p lights two
	arcs, one on each side of the axis. Bands are laid out in θ (degrees, 0..180)
	so trail lengths come out in real degrees, then converted to p.

	NumberSequences cap at 20 keypoints. A band uses 6 (soft fade in, plateau,
	soft fade out) and the sequence needs its two end keypoints, so a profile
	holds at most 3 bands: up to 6 trails per ring.

	Profiles are cached by their settings and built from a fixed seed, so every
	DiurnalMotion with the same arc settings shares the same few gradients. That
	matters: the engine shares gradient textures between identical sequences, but
	stops applying UIStroke gradients once too many distinct ones exist.
]]

local Profiles = {}

export type Options = {
	Profiles: number,
	ArcsPerRing: NumberRange,
	ArcLength: NumberRange,
	ArcGap: NumberRange,
	ArcFade: number,
}

export type Profile = {
	Sequence: NumberSequence,
	Trails: number,
}

type Band = {
	From: number,
	To: number,
	Opacity: number,
}

local MAX_BANDS = 3
local EDGE = 2 -- keep bands off θ = 0 and θ = 180, where p barely moves
local EPSILON = 1e-4
local PROFILE_SEED = 31415

local cache: { [string]: { Profile } } = {}

local function thetaToP(theta: number): number
	return 0.5 + 0.5 * math.cos(math.rad(theta))
end

local function layoutBands(rng: Random, options: Options): { Band }
	local minBands = math.clamp(math.floor(options.ArcsPerRing.Min), 1, MAX_BANDS)
	local maxBands = math.clamp(math.floor(options.ArcsPerRing.Max), minBands, MAX_BANDS)
	local wanted = rng:NextInteger(minBands, maxBands)
	local limit = 180 - EDGE

	local bands: { Band } = {}
	local cursor = EDGE + rng:NextNumber(0, options.ArcGap.Max * 0.5)
	for _ = 1, wanted do
		local length = rng:NextNumber(options.ArcLength.Min, options.ArcLength.Max)
		if cursor + length > limit then
			length = limit - cursor
			if length < options.ArcLength.Min * 0.5 then
				break
			end
		end
		table.insert(bands, {
			From = cursor,
			To = cursor + length,
			Opacity = rng:NextNumber(0.6, 1),
		})
		cursor += length + rng:NextNumber(options.ArcGap.Min, options.ArcGap.Max)
	end

	if #bands == 0 then
		local length = math.min(options.ArcLength.Max, limit - EDGE)
		local from = rng:NextNumber(EDGE, limit - length)
		table.insert(bands, { From = from, To = from + length, Opacity = 1 })
	end

	return bands
end

local function toSequence(bands: { Band }, fade: number): NumberSequence
	-- (θ, transparency) pairs in ascending θ
	local points: { { number } } = {}
	for _, band in bands do
		local fadeLength = (band.To - band.From) * fade
		local opacity = band.Opacity
		table.insert(points, { band.From, 1 })
		table.insert(points, { band.From + fadeLength * 0.5, 1 - opacity * 0.3 })
		table.insert(points, { band.From + fadeLength, 1 - opacity })
		table.insert(points, { band.To - fadeLength, 1 - opacity })
		table.insert(points, { band.To - fadeLength * 0.5, 1 - opacity * 0.3 })
		table.insert(points, { band.To, 1 })
	end

	-- descending θ is ascending p
	local keypoints = { NumberSequenceKeypoint.new(0, 1) }
	local last = 0
	for i = #points, 1, -1 do
		local p = thetaToP(points[i][1])
		if p > last + EPSILON and p < 1 - EPSILON then
			table.insert(keypoints, NumberSequenceKeypoint.new(p, points[i][2]))
			last = p
		end
	end
	table.insert(keypoints, NumberSequenceKeypoint.new(1, 1))

	return NumberSequence.new(keypoints)
end

local function cacheKey(options: Options): string
	return string.format(
		"%d|%g:%g|%g:%g|%g:%g|%g",
		options.Profiles,
		options.ArcsPerRing.Min,
		options.ArcsPerRing.Max,
		options.ArcLength.Min,
		options.ArcLength.Max,
		options.ArcGap.Min,
		options.ArcGap.Max,
		options.ArcFade
	)
end

--[[
	Returns the shared profile set for these arc settings, building it once.
]]
function Profiles.get(options: Options): { Profile }
	local key = cacheKey(options)
	local cached = cache[key]
	if cached then
		return cached
	end

	local rng = Random.new(PROFILE_SEED)
	local set: { Profile } = table.create(options.Profiles)
	for i = 1, options.Profiles do
		local bands = layoutBands(rng, options)
		set[i] = {
			Sequence = toSequence(bands, options.ArcFade),
			Trails = #bands * 2,
		}
	end

	table.freeze(set)
	cache[key] = set
	return set
end

return Profiles
