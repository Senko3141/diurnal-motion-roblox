--!strict
--[[
	The 2D demo: a full-screen star-trail background with live controls.
	The main client script opens and closes it with B.

		1-5    switch preset          [  ]   slower / faster
		R      replay the reveal       N      new random sky
		P      pause / resume          H      hide the help text
		Touch: tap to cycle presets
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local DiurnalMotion = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("DiurnalMotion"))

local SPEED_STEPS = { 0, 1, 2, 3, 5, 8, 12, 20, 32, 40, 64, 80, 128 }
local DEMO_SEED = 2107
local REVEAL_TIME = 3

local PRESET_KEYS: { [Enum.KeyCode]: number } = {
	[Enum.KeyCode.One] = 1,
	[Enum.KeyCode.Two] = 2,
	[Enum.KeyCode.Three] = 3,
	[Enum.KeyCode.Four] = 4,
	[Enum.KeyCode.Five] = 5,
	[Enum.KeyCode.Six] = 6,
	[Enum.KeyCode.Seven] = 7,
	[Enum.KeyCode.Eight] = 8,
	[Enum.KeyCode.Nine] = 9,
}

local presetNames = DiurnalMotion.PresetNames

local BackgroundDemo = {}

local screenGui: ScreenGui? = nil
local help: TextLabel? = nil
local sky: DiurnalMotion.DiurnalMotion? = nil
local connections: { RBXScriptConnection } = {}
local presetIndex = 1
local speedIndex = 4

local function nearestSpeedStep(speed: number): number
	local best, bestDifference = 1, math.huge
	for index, step in SPEED_STEPS do
		local difference = math.abs(step - math.abs(speed))
		if difference < bestDifference then
			best, bestDifference = index, difference
		end
	end
	return best
end

local function refreshHelp()
	if not sky or not help then
		return
	end
	local stats = sky:GetStats()
	help.Text = string.format(
		'<b>%s</b>    %g°/s%s    %d trails on %d rings\n<font transparency="0.4">[1-%d] preset    [ ] speed    R reveal    N new sky    P pause    H hide    B close</font>',
		presetNames[presetIndex],
		SPEED_STEPS[speedIndex],
		if sky:IsPlaying() then "" else " (paused)",
		stats.Trails,
		stats.Rings,
		#presetNames
	)
end

local function load(index: number)
	if sky then
		sky:Destroy()
	end
	presetIndex = index
	local newSky = DiurnalMotion.new({
		Parent = screenGui,
		Preset = presetNames[index],
		Seed = DEMO_SEED,
	})
	speedIndex = nearestSpeedStep(newSky:GetSpeed())
	newSky:Reveal(REVEAL_TIME)
	sky = newSky
	refreshHelp()
end

local function onInput(input: InputObject, gameProcessed: boolean)
	if gameProcessed or not sky or not help then
		return
	end

	local key = input.KeyCode
	local presetSlot = PRESET_KEYS[key]
	if presetSlot and presetSlot <= #presetNames then
		load(presetSlot)
	elseif key == Enum.KeyCode.RightBracket or key == Enum.KeyCode.LeftBracket then
		speedIndex = math.clamp(speedIndex + (if key == Enum.KeyCode.RightBracket then 1 else -1), 1, #SPEED_STEPS)
		sky:SetSpeed(SPEED_STEPS[speedIndex], 0.8)
	elseif key == Enum.KeyCode.R then
		sky:Reveal(REVEAL_TIME)
	elseif key == Enum.KeyCode.N then
		sky:Regenerate()
		sky:Reveal(REVEAL_TIME * 0.7)
	elseif key == Enum.KeyCode.P then
		if sky:IsPlaying() then
			sky:Pause()
		else
			sky:Play()
		end
	elseif key == Enum.KeyCode.H then
		help.Visible = not help.Visible
	else
		return
	end
	refreshHelp()
end

function BackgroundDemo.isOpen(): boolean
	return screenGui ~= nil
end

function BackgroundDemo.open()
	if screenGui then
		return
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "DiurnalMotionDemo"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 10
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	screenGui = gui

	local label = Instance.new("TextLabel")
	label.Name = "Help"
	label.AnchorPoint = Vector2.new(0, 1)
	label.Position = UDim2.new(0, 28, 1, -24)
	label.Size = UDim2.new(1, -56, 0, 44)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamMedium
	label.TextSize = 14
	label.TextColor3 = Color3.fromRGB(236, 232, 224)
	label.TextTransparency = 0.2
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Bottom
	label.RichText = true
	label.ZIndex = 100
	label.Parent = gui
	help = label

	table.insert(connections, UserInputService.InputBegan:Connect(onInput))
	table.insert(
		connections,
		UserInputService.TouchTap:Connect(function(_touchPositions: { Vector2 }, gameProcessed: boolean)
			if not gameProcessed then
				load(presetIndex % #presetNames + 1)
			end
		end)
	)

	load(presetIndex)
end

function BackgroundDemo.close()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	if sky then
		sky:Destroy()
		sky = nil
	end
	if screenGui then
		screenGui:Destroy()
		screenGui = nil
	end
	help = nil
end

function BackgroundDemo.toggle()
	if screenGui then
		BackgroundDemo.close()
	else
		BackgroundDemo.open()
	end
end

return BackgroundDemo
