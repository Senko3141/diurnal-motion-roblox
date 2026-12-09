# Diurnal Motion

Long-exposure star trails for Roblox: a couple thousand concentric arcs turning slowly around a celestial pole, like a night-sky timelapse. Use it as a UI background for a main menu or a loading screen, or put it in the 3D sky as a celestial object. It also comes with a ready-made **Solar Eclipse** sky event, synced across the server.

- **Pure UI under the hood.** No images, meshes or uploaded assets: just `Frame`, `UICorner`, `UIStroke` and `UIGradient`.
- **2D or 3D.** `DiurnalMotion` fills any GUI. `DiurnalMotion.Celestial` puts the same trails in the sky around the sun, the moon, or any direction.
- **Sky events.** A total solar eclipse: partial phases, a diamond ring, a corona, star trails at totality, and an exact lighting restore. Start times are synced, so every player sees the same moment.
- **Five presets**, plus every setting exposed for your own look.

<!-- Add a preview GIF here, e.g. ![Diurnal Motion](docs/preview.gif) -->

## Quick start

Everything lives in `src/shared` (synced to `ReplicatedStorage.Shared`). Copy `DiurnalMotion` (and `SkyEvents` if you want the eclipse) into your own game, or require them where they are. All of it is visual, so build it on the client.

**As a UI background:**

```lua
local DiurnalMotion = require(ReplicatedStorage.Shared.DiurnalMotion)

local sky = DiurnalMotion.new({
	Parent = screenGui, -- a ScreenGui (IgnoreGuiInset = true), Frame, SurfaceGui...
	Preset = "Classic",
})
sky:Reveal() -- trails fade in from the pole while the sky spins up and settles
```

**In the 3D sky:**

```lua
local Celestial = require(ReplicatedStorage.Shared.DiurnalMotion.Celestial)

local vortex = Celestial.new({
	Direction = "Sun", -- "Sun", "Moon", or any Vector3
	AngularRadius = 55, -- how far the trails reach across the sky, in degrees
	Preset = "Midnight",
})
vortex:Reveal()
```

**A Solar Eclipse event:**

```lua
local SkyEvents = require(ReplicatedStorage.Shared.SkyEvents)

-- on every client, with a StartTime the server chose (workspace:GetServerTimeNow())
local eclipse = SkyEvents.play("SolarEclipse", { StartTime = startTime, Seed = seed })
eclipse.Finished:Connect(function()
	print("the sun is back")
end)
```

## DiurnalMotion (UI)

| Member | Description |
| --- | --- |
| `DiurnalMotion.new(config?)` | Creates a sky that fills `config.Parent`. It starts spinning unless `AutoPlay = false`. |
| `DiurnalMotion.PresetNames` | `{ "Classic", "Midnight", "Ember", "Aurora", "Monochrome" }` |
| `DiurnalMotion.Presets` / `.Defaults` | The preset tables and the default settings (read-only). |
| `sky.Instance` | The root `Frame`. Parent it yourself if you didn't pass `Parent`. |
| `sky:Play()` / `sky:Pause()` / `sky:IsPlaying()` | Start, freeze, or query the rotation. |
| `sky:SetSpeed(degreesPerSecond, duration?)` | Positive is counter-clockwise. With `duration`, it eases to the new speed. |
| `sky:GetSpeed()` / `sky:GetAngle()` | The current speed (including easing in progress), and how far the sky has turned. |
| `sky:SetPole(udim2, duration?)` | Moves the point the sky turns around (it can sit off-screen). With `duration`, it glides there. |
| `sky:Reveal(duration?)` | Intro animation (3 s by default). |
| `sky:FadeTo(visibility, duration?)` / `sky:GetVisibility()` | Fades the whole effect between 0 (hidden) and 1. |
| `sky:Regenerate(seed?)` | Rebuilds the stars with a new seed, keeping every other setting. |
| `sky:GetStats()` | `{ Rings, Trails, Halos, Instances }`. Useful when tuning `Rings`. |
| `sky:Destroy()` | Disconnects everything and destroys the instances. |

The effect clips to its parent's rectangle. (`ClipsDescendants` ignores `UICorner`.)

### Configuration

Precedence is `Defaults < Preset < your fields`. Every field is optional.

| Field | Default | What it does |
| --- | --- | --- |
| `Parent` | `nil` | Where the effect goes. It fills its parent and clips to it. |
| `Preset` | `nil` | One of `PresetNames`. |
| `Seed` | random | Same seed and settings give the same sky. |
| `ZIndex` | `1` | Base ZIndex. The effect uses `ZIndex` to `ZIndex + 3`. |
| `AutoPlay` | `true` | Start spinning right away. |
| `Bounds` | `"Cover"` | `"Cover"` reaches the parent's corners; `"Circle"` keeps a round field inside it. |
| `RotateFrame` | `true` | `false` tracks the angle (`GetAngle`) and leaves the rotating to you. Celestial uses this. |
| `Rings` | `480` | Trail rings to build. Each ring carries 2–6 trails. This is the main performance knob. |
| `ArcsPerRing` | `2–3` | Bands per gradient mask. Each band draws two mirrored trails. |
| `ArcLength` | `18–85` | Trail length, in degrees of rotation. |
| `ArcGap` | `8–50` | Gap between trails that share a ring, in degrees. |
| `ArcFade` | `0.3` | Share of each trail spent fading in and out at either end. |
| `Profiles` | `24` | Distinct gradient masks shared by all rings. Keep this small (see below). |
| `InnerRadius` | `0.012` | Empty space around the pole, as a fraction of the sky radius. |
| `EdgeFade` | `0` | Outer share of the radius over which trails fade out. |
| `Thickness` | `0.7–2.2` | Stroke px at 1080p, from the dimmest star to the brightest. |
| `Brightness` | `0.16–1` | Opacity, from the dimmest star to the brightest. |
| `BrightnessCurve` | `2.6` | Higher values mean fewer bright stars. |
| `Colors` | warm whites | Weighted palette: `{ { Color = Color3, Weight = number }, ... }`. |
| `WhitenBright` | `0.35` | How far the brightest stars are pushed toward white. |
| `GlowThreshold` | `0.9` | Stars brighter than this get a soft halo. Set `1` to turn halos off. |
| `GlowOpacity` | `0.16` | Halo opacity relative to its star. |
| `Pole` | `(0.58, 0.74)` | The centre of rotation, as a `UDim2` inside the parent. |
| `Speed` | `3` | Degrees per second. Positive is counter-clockwise. |
| `RevealSpin` | `45` | Extra deg/s at the start of `Reveal()`, easing out to 0. |
| `Background` | dark gradient | Vertical `ColorSequence` (top to bottom), or `false` for a transparent background. |
| `PoleGlow` | warm haze | `{ Color, Radius, Intensity }` or `false`. |
| `PoleStar` | `true` | A small star circling just off the pole. |
| `Vignette` | `0.55` | Edge darkening, `0`–`1`. |

### Presets

| Preset | Look |
| --- | --- |
| `Classic` | Warm long-exposure photo. Mostly white trails, a few amber and blue, brown haze near the pole. |
| `Midnight` | Pole centred on screen, cool blues: a hypnotic vortex for menus. |
| `Ember` | Gold and orange trails over a smouldering horizon. |
| `Aurora` | Teal, mint and violet, with the pole just below the bottom edge so the trails arch over. |
| `Monochrome` | Thin pure-white trails on black, no glow. |

## Celestial (3D sky)

`DiurnalMotion.Celestial` takes every setting above, plus:

| Field | Default | What it does |
| --- | --- | --- |
| `Direction` | `"Sun"` | The centre of the trails in the sky: `"Sun"`, `"Moon"` (both follow `Lighting`), or a `Vector3`. |
| `AngularRadius` | `50` | How far the trails reach from `Direction`, in degrees (1–80). |
| `Distance` | auto | Studs from the camera. By default, the largest the angular radius allows. |
| `Resolution` | `2048` | Canvas pixels across. |
| `Brightness` | `1.5` | `SurfaceGui.Brightness` of the trails. Above ~2 they bloom. |
| `OverlayBrightness` | `1` | `SurfaceGui.Brightness` of the overlay. |
| `Parent` | `CurrentCamera` | Where the part goes. |

In the sky it defaults to no background, vignette, pole glow or pole star, and `EdgeFade = 0.35`. `Pole` and `Bounds` are fixed. It has the same playback methods as above (`Play`, `Pause`, `SetSpeed`, `Reveal`, `FadeTo`, `GetStats`, `Destroy`), plus:

| Member | Description |
| --- | --- |
| `celestial:SetDirection(direction, duration?)` / `:GetDirection()` | Points the field elsewhere in the sky, gliding if given a duration. |
| `celestial:FadeOut(duration?, keep?)` | Fades the trails out, then destroys everything unless `keep`. |
| `celestial.Overlay` | A non-spinning `Frame` drawn above the trails, centred on `Direction`. Put your own sky objects here. |
| `celestial:AngularScale(degrees)` | How far `degrees` from the centre reaches on the Overlay, as a fraction of its width. A disc with angular radius `r` is `UDim2.fromScale(2 * s, 2 * s)` where `s = AngularScale(r)`. |
| `celestial.Instance`, `.Sky`, `.TrailsGui`, `.OverlayGui` | The part, the inner `DiurnalMotion`, and the two `SurfaceGui`s. |

**How it sits in the sky.** The trails are drawn on a `SurfaceGui` on a flat, invisible part. Every frame, the part is re-centred on the camera at a fixed distance along `Direction`, facing the camera, so it acts like it's infinitely far away. Seen from the centre, circles on that plane are circles around a point in the sky, so the trails turn around `Direction` the way stars turn around the celestial pole. The sky spins by rolling the part around its own axis, so the GUI never re-lays out.

**Limits.**
- Parts are at most 2048 studs wide, so a wide field sits closer. 55° puts it about 700 studs away. Scenery farther than that, in that direction, is drawn behind the trails.
- The Atmosphere adds haze to it like any distant object.
- Two separate sky planes don't sort reliably against each other, so draw extra sky objects on `Overlay` (layered with `ZOffset`) rather than on another part.

## Sky events

`SkyEvents` is a small registry of client-side events. Each event is a function of time since a `StartTime` taken from `workspace:GetServerTimeNow()`. So every client that gets the same `StartTime` shows the same moment, including players who join halfway through.

### SolarEclipse

A total solar eclipse, about 50 seconds by default:
1. **Partial phases.** The moon slides over the sun and the light sinks.
2. **Diamond ring.**
3. **Totality.** The corona flares, a pink chromosphere glints at the moon's edge, and star trails sweep around the eclipsed sun.
4. **Emerge.** It all plays back in reverse.

| Option | Default | What it does |
| --- | --- | --- |
| `StartTime` | now | Server time when the moon first touches the sun. |
| `Seed` | random | Same seed gives the same corona and star field. |
| `Direction` | the sun | Where in the sky. If the sun is below 12°, it moves high into the sky on the sun's side. |
| `Partial` / `Totality` / `Emerge` | `10` / `30` / `10` | Phase lengths, in seconds. |
| `SunSize` | `2.2` | Angular radius of the sun, in degrees. |
| `FieldRadius` | `60` | Angular radius of the star-trail field. |
| `Darkness` | `1` | How dark totality gets, `0`–`1`. |
| `Preset` / `Speed` / `Rings` | `"Classic"` / `6` / `480` | The star trails. |

`SkyEvents.play` returns a handle with `.Finished`, `:GetPhase()` (`"Waiting"`, `"Partial"`, `"Totality"`, `"Emerging"`, `"Finished"`), `:Stop(fadeTime?)` and `:Destroy()`.

**Lighting.** While it runs, the eclipse drives:
- `Lighting.Brightness`, `ExposureCompensation`, `Ambient` and `OutdoorAmbient`
- the Atmosphere's `Density`, `Haze` and `Glare`
- the `SunRays` intensity

It also hides the real sun (`Sky.CelestialBodiesShown`), draws its own, and adds a `ColorCorrectionEffect`. The originals are recorded when it begins and restored exactly when it ends, stops, or is destroyed. If your game runs its own day/night or lighting script, pause it for the event.

### Wiring it into a game

- `src/server/init.server.luau` creates a `RemoteEvent` named `SkyEvents.RemoteName`. It starts a random event every 4–8 minutes (the first one 8 seconds after the first player joins), and sends late joiners the event in progress.
- `src/client/init.client.luau` plays whatever the server announces.
- In Studio, a client can request an event right away (`E` in the demo). Live servers ignore that request.

**Adding an event.** Make a module next to `SolarEclipse` that exports `new(options)` and `getDuration(options?)`, and returns an object with `Finished`, `Stop` and `Destroy`. Then add it to `SkyEvents.Events`. `Celestial` plus its `Overlay` gives you a sky object to build on: a blood moon, a meteor shower, a portal.

## How the trails work

**Each trail is part of a ring.** A ring is a square `Frame` with `UICorner` at 50% (a circle) and a `UIStroke` outline. A `UIGradient` parented to the stroke masks it.

**One gradient draws several trails.** A `UIGradient` is linear. Sampled around a circle at angle θ from its axis, it reads position `p = (1 + cos θ) / 2`. Any opaque band of the gradient therefore lights two arcs, mirrored across the axis. A `NumberSequence` has 20 keypoints, enough for three soft-edged bands. So one ring carries up to six trails, and ~480 rings give ~2,000 trails.

**Gradients are shared.** Roblox reuses gradient textures for identical sequences, but in testing, stroke gradients **silently stopped applying** once there were too many distinct ones. It worked at 200 and failed at 1,500, and every ring rendered as a full circle. So the rings draw from a small pool of shared masks (`Profiles`, 24 by default), each turned to a random angle. The pool is cached per arc settings, so several skies on screen still share one set.

**Rotation is one write.** In the UI version, every ring is concentric, so the sky is a single `Frame` centred on the pole, and spinning it is `Sky.Rotation = angle` each frame. That turned out much cheaper than rotating each ring's gradient. In the 3D version, the part rolls instead, which is cheaper still.

## Performance

Measured in a Studio playtest at 1080p on a desktop PC, with 480 rings (~1,950 trails):

| Case | Extra frame time |
| --- | --- |
| UI background, paused | ~0.5 ms |
| UI background, spinning | ~2.4 ms |
| Solar Eclipse at totality (3D trails + corona + lighting) | ~1.5 ms |

The UI version's spinning cost is the engine re-transforming every ring under the rotated frame, so it scales with `Rings`. The 3D version spins by moving one part. For mobile, start with `Rings = 200–250`. While a UI sky is off-screen, disable its `ScreenGui` or call `Pause()`; a disabled `ScreenGui` costs next to nothing.

## Running the demo

The repo is a [Rojo](https://rojo.space) project.

```bash
rojo serve
```

Connect from the Rojo plugin in Studio and press Play. About 9 seconds in, a Solar Eclipse starts above you. Look toward the sun.

| Key | Action |
| --- | --- |
| `E` | Start a Solar Eclipse now (Studio only) |
| `B` | Open or close the 2D background demo |

While the 2D demo is open:

| Key | Action |
| --- | --- |
| `1`–`5` | Switch preset |
| `[` / `]` | Slower / faster |
| `R` | Replay the reveal |
| `N` | New random sky |
| `P` | Pause / resume |
| `H` | Hide the help text |

On touch devices, tap to cycle presets. To build a place file instead: `rojo build -o "diurnal-motion-roblox.rbxlx"`.

## Project layout

```
src/
  shared/
    DiurnalMotion/
      init.luau        -- the UI star trails: building, layout, animation
      Profiles.luau    -- the shared multi-arc gradient masks
      Presets.luau     -- defaults, presets, config validation
      Celestial.luau   -- the 3D sky version
    SkyEvents/
      init.luau        -- event registry and playback
      SolarEclipse.luau
  server/
    init.server.luau   -- random event scheduler + RemoteEvent
  client/
    init.client.luau   -- plays announced events; E and B keys
    BackgroundDemo.luau -- the 2D background demo
```
