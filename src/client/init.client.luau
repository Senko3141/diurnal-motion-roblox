--!strict
--[[
	Demo client.

	- Plays whatever sky event the server announces (see src/server): the
	  first Solar Eclipse starts a few seconds after you join.
	- E: ask for a Solar Eclipse right now (Studio playtests only).
	- B: open or close the 2D star-trail background demo.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local SkyEvents = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("SkyEvents"))
local BackgroundDemo = require(script:WaitForChild("BackgroundDemo"))

local remote = ReplicatedStorage:WaitForChild(SkyEvents.RemoteName) :: RemoteEvent

remote.OnClientEvent:Connect(function(name: string, startTime: number, seed: number)
	SkyEvents.play(name, { StartTime = startTime, Seed = seed })
end)

-- A small reminder of the controls.
local hintGui = Instance.new("ScreenGui")
hintGui.Name = "DiurnalMotionHint"
hintGui.ResetOnSpawn = false
hintGui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

local hint = Instance.new("TextLabel")
hint.AnchorPoint = Vector2.new(1, 1)
hint.Position = UDim2.new(1, -24, 1, -20)
hint.Size = UDim2.fromOffset(420, 20)
hint.BackgroundTransparency = 1
hint.Font = Enum.Font.GothamMedium
hint.TextSize = 14
hint.TextColor3 = Color3.fromRGB(240, 240, 245)
hint.TextStrokeTransparency = 0.6
hint.TextXAlignment = Enum.TextXAlignment.Right
hint.Text = "E  Solar Eclipse (Studio)     B  2D background demo"
hint.Parent = hintGui

UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.E and not BackgroundDemo.isOpen() then
		remote:FireServer("Request", "SolarEclipse")
	elseif input.KeyCode == Enum.KeyCode.B then
		BackgroundDemo.toggle()
	end
end)
