--[[
Braindead 4ever
Copyright (C) 2026 Braindead 4ever contributors (see Git history)

This program is free software: you can redistribute it and/or modify it under the
terms of the GNU General Public License as published by the Free Software
Foundation, either version 3 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY
WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A
PARTICULAR PURPOSE. See the GNU General Public License for more details.

Additional permission under GNU GPL version 3 section 7

If you modify this Program, or any covered work, by linking or combining it with
the Ace3 libraries (or a modified version of that library), containing parts
covered by the terms of the Ace3 license, the licensors of this Program grant you
additional permission to convey the resulting work. Corresponding Source for a
non-source form of such a combination shall include the source code for the parts
of the Ace3 libraries used as well as that of the covered work.
]]
-- SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Braindead4Ever-Ace3-Exception

-- Probe/Names.lua: developer command "/bd4 names". Asks the client for the name of every creature and NPC
-- of the step texts (Probe/Data_CreatureIds.lua) through the tooltip data of a unit link, the same way
-- as UI/NpcNames.lua (N.FromClient), and keeps the names in BraindeadForeverDB.creatureNames with build,
-- language and date. The client may answer an unknown creature only after it asked the server, so a
-- second pass follows a few seconds after the first. Throttled: BATCH links per tick. Prints the count of
-- names after every pass. "/bd4 names stop" ends a run, "/bd4 names status" prints the count.
local _, ns = ...
local U = ns.Util

local P = {
	BATCH = 20, -- links per tick
	INTERVAL = 0.2, -- seconds between ticks
	WAIT = 5, -- seconds between the passes
	PASSES = 2,
}
ns.CreatureNames = P

local run -- { pass, todo, pos, found, ticker }

local function Say(fmt, ...)
	print(("Braindead 4ever names: " .. fmt):format(...))
end

-- The table of this build and language; a run in another build or language starts a new one.
function P.Store()
	local db = ns.db
	local version, number = GetBuildInfo()
	local build = ("%s.%s"):format(tostring(version), tostring(number))
	local locale = U.Str(GetLocale()) or "enUS"
	local t = db.creatureNames
	if type(t) ~= "table" or t.build ~= build or t.locale ~= locale or type(t.names) ~= "table" then
		t = { build = build, locale = locale, names = {} }
		db.creatureNames = t
	end
	return t
end

local function Count(t)
	local n = 0
	for _, id in ipairs(ns.CreatureIds or {}) do
		if t.names[id] then
			n = n + 1
		end
	end
	return n
end

local function Missing(t)
	local out = {}
	for _, id in ipairs(ns.CreatureIds or {}) do
		if not t.names[id] then
			out[#out + 1] = id
		end
	end
	return out
end

local StartPass

local function EndPass()
	local t = P.Store()
	t.date = date("%Y-%m-%d %H:%M")
	local total = #(ns.CreatureIds or {})
	Say("pass %d: %d new, %d of %d names", run.pass, run.found, Count(t), total)
	if run.pass < P.PASSES and Count(t) < total then
		local nextPass = run.pass + 1
		local current = run
		C_Timer.After(P.WAIT, function()
			-- "/bd4 names stop" clears run while the client waits; then no further pass starts.
			if run == current then
				StartPass(nextPass)
			end
		end)
	else
		Say("done. Type /reload so the game writes the file.")
		run = nil
	end
end

local function Tick()
	local t = P.Store()
	local stop = math.min(run.pos + P.BATCH - 1, #run.todo)
	for i = run.pos, stop do
		local id = run.todo[i]
		local name = ns.NpcNames and ns.NpcNames.FromClient(id)
		if name and not t.names[id] then
			t.names[id] = name
			run.found = run.found + 1
		end
	end
	run.pos = stop + 1
	if run.pos > #run.todo then
		run.ticker:Cancel()
		EndPass()
	end
end

function StartPass(pass)
	local t = P.Store()
	run = { pass = pass, todo = Missing(t), pos = 1, found = 0 }
	if #run.todo == 0 then
		EndPass()
		return
	end
	run.ticker = C_Timer.NewTicker(P.INTERVAL, Tick)
end

ns.Commands.names = function(rest)
	local a = (rest or ""):lower():match("^(%S*)")
	if a == "status" then
		local t = P.Store()
		Say("%d of %d names, build %s, %s, %s", Count(t), #(ns.CreatureIds or {}), t.build, t.locale, t.date or "-")
		return
	end
	if a == "stop" then
		if run and run.ticker then
			run.ticker:Cancel()
		end
		run = nil
		Say("stopped")
		return
	end
	if run then
		Say("already running, pass %d", run.pass)
		return
	end
	Say("asking the client for %d creatures and NPCs", #(ns.CreatureIds or {}))
	StartPass(1)
end
