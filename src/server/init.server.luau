--!strict
--[[
	Sky event scheduler (server).

	Every few minutes it picks a random sky event and tells every client to play
	it, with a shared start time so everyone sees the same moment. Players who
	join halfway through are caught up.

	In Studio, a client can also ask for an event right away (the demo binds
	this to E) so you can test without waiting. Live servers ignore that request.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local SkyEvents = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("SkyEvents"))

local FIRST_EVENT_DELAY = 8 -- seconds after the first player joins
local INTERVAL = NumberRange.new(240, 480) -- seconds between random events
local START_LEAD = 1 -- seconds of notice, so every client is ready when it begins

type Running = {
	Name: string,
	StartTime: number,
	EndTime: number,
	Seed: number,
}

local remote = Instance.new("RemoteEvent")
remote.Name = SkyEvents.RemoteName
remote.Parent = ReplicatedStorage

local rng = Random.new()
local running: Running? = nil

local function current(): Running?
	if running and Workspace:GetServerTimeNow() < running.EndTime then
		return running
	end
	return nil
end

local function startEvent(name: string): boolean
	if current() then
		return false
	end
	local startTime = Workspace:GetServerTimeNow() + START_LEAD
	local event: Running = {
		Name = name,
		StartTime = startTime,
		EndTime = startTime + SkyEvents.getDuration(name),
		Seed = rng:NextInteger(1, 2 ^ 31 - 1),
	}
	running = event
	remote:FireAllClients(event.Name, event.StartTime, event.Seed)
	return true
end

-- Catch up anyone who joins mid-event (RemoteEvents queue until the client listens).
Players.PlayerAdded:Connect(function(player: Player)
	local event = current()
	if event then
		remote:FireClient(player, event.Name, event.StartTime, event.Seed)
	end
end)

-- Studio-only test trigger.
remote.OnServerEvent:Connect(function(_player: Player, action: unknown, name: unknown)
	if not RunService:IsStudio() or action ~= "Request" then
		return
	end
	if typeof(name) == "string" and SkyEvents.Events[name] then
		startEvent(name)
	end
end)

-- The random schedule.
task.spawn(function()
	if #Players:GetPlayers() == 0 then
		Players.PlayerAdded:Wait()
	end
	task.wait(FIRST_EVENT_DELAY)
	while true do
		local names = SkyEvents.list()
		startEvent(names[rng:NextInteger(1, #names)])
		task.wait(rng:NextNumber(INTERVAL.Min, INTERVAL.Max))
	end
end)
