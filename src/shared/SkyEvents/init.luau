--!strict
--[[
	SkyEvents
	A small registry of client-side sky events (eclipses, and whatever you add)
	plus the glue to play them in sync across a server.

		-- client
		SkyEvents.play("SolarEclipse", { StartTime = startTime, Seed = seed })

	Server and client agree on events through a RemoteEvent named
	SkyEvents.RemoteName (see src/server and src/client for the demo wiring).

	Adding an event: make a module next to SolarEclipse that exports
	new(options) and getDuration(options?). The object new() returns needs
	Stop(fadeTime?), Destroy() and a Finished signal. Then list it in
	SkyEvents.Events below. Options always include StartTime (server time)
	and Seed, so every client can show the same thing at the same moment.
]]

local SolarEclipse = require(script.SolarEclipse)

export type Event = {
	Finished: RBXScriptSignal,
	Stop: (self: any, fadeTime: number?) -> (),
	Destroy: (self: any) -> (),
}

type EventModule = {
	new: (options: any) -> any,
	getDuration: (options: any?) -> number,
}

local SkyEvents = {}

SkyEvents.RemoteName = "SkyEvent"

SkyEvents.Events = {
	SolarEclipse = SolarEclipse,
} :: { [string]: EventModule }

local active: Event? = nil

--[[ Names of every registered event, sorted. ]]
function SkyEvents.list(): { string }
	local names = {}
	for name in SkyEvents.Events do
		table.insert(names, name)
	end
	table.sort(names)
	return names
end

--[[ Seconds an event runs for, from its start to its cleanup. ]]
function SkyEvents.getDuration(name: string, options: { [string]: any }?): number
	local event = SkyEvents.Events[name]
	if not event then
		error(`SkyEvents: unknown event "{name}"`, 2)
	end
	return event.getDuration(options)
end

--[[ Starts an event on this client, replacing whichever one is running. ]]
function SkyEvents.play(name: string, options: { [string]: any }?): Event
	local event = SkyEvents.Events[name]
	if not event then
		error(`SkyEvents: unknown event "{name}" (have: {table.concat(SkyEvents.list(), ", ")})`, 2)
	end
	if active then
		active:Destroy()
	end
	local handle: Event = event.new(options or {})
	active = handle
	handle.Finished:Connect(function()
		if active == handle then
			active = nil
		end
	end)
	return handle
end

--[[ Fades out the running event, if there is one. ]]
function SkyEvents.stop(fadeTime: number?)
	if active then
		active:Stop(fadeTime)
	end
end

function SkyEvents.getActive(): Event?
	return active
end

return SkyEvents
