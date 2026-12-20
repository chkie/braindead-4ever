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

-- UI/Connect.lua: the only place where the interface reads the logic. Every window asks this adapter,
-- never ns.Route directly, so a change of its interface lands here (docs/ROUTE-RUNTIME.md, ns.Route):
-- steps, check, skip, back, undo, abandon question, XP balance, dungeon question, level notice.
-- A different source can be set (C.Use), so the developer preview and the tests render the real
-- windows with fixed content.
local _, ns = ...

local C = {}
ns.Connect = C

local source -- nil = ns.Route

function C.Use(src)
	source = src
end

local function R()
	return source or ns.Route
end

local function call(name, ...)
	local r = R()
	local fn = r and r[name]
	if type(fn) == "function" then
		return fn(...)
	end
end

-- Route ---------------------------------------------------------------------------------------------

function C.Current()
	return call("Current")
end

function C.Upcoming(n)
	if n <= 0 then
		return {}
	end
	return call("Upcoming", n) or {}
end

function C.StepState(key)
	return call("StepState", key)
end

function C.Balance()
	return call("Balance")
end

function C.Pending()
	return call("Pending")
end

function C.Check(key)
	return call("Check", key) == true
end

function C.Skip(key)
	return call("Skip", key) == true
end

function C.Back()
	return call("Back") == true
end

function C.Undo()
	return call("Undo") == true
end

function C.ResolveAbandon(choice)
	return call("ResolveAbandon", choice) == true
end

-- Format 2 (version 1): route format, texts of the route data, the dungeon question and menu answers.
function C.Format()
	return call("Format")
end

function C.Text(key)
	return call("Text", key)
end

function C.AnswerDungeon(yes, key)
	return call("AnswerDungeon", yes, key) == true
end

function C.LevelGapSeen(module, kind)
	return call("LevelGapSeen", module, kind) == true
end

function C.Choose(n, key)
	return call("Choose", n, key) == true
end

-- Whether a skip postpones a class chain (it comes back at the next zone change, KQ-1105).
function C.SkipPostpones(key)
	return call("SkipPostpones", key) == true
end

-- Follow-up quests a skip would take with it (list of quest IDs), or nil.
function C.SkipPreview(key)
	return call("SkipPreview", key)
end

function C.AbandonPreview()
	return call("AbandonPreview")
end

function C.LastAction()
	return call("LastAction")
end

function C.Mode()
	return call("Mode")
end

-- Open question of the replanning (Welle 7): "over the plan" or a switch point, or nil.
function C.Offer()
	return call("Offer")
end

-- yes = true takes the question's proposal, false keeps the route; true if answered.
function C.AnswerOffer(yes)
	return call("AnswerOffer", yes) == true
end

-- Quests the route passed on entry although they were not done (Welle 7), list of quest IDs.
function C.Earlier()
	return call("Earlier") or {}
end

-- Quests the route follows (set of quest IDs, skipped ones and their follow-ups left out).
function C.RouteQuests()
	return call("Quests") or {}
end

-- Why there is no route (race without start module), or nil.
function C.Missing()
	local r = R()
	return r and r.missing
end

-- Compiled module of a step (read only): label, sources, own runs.
function C.Module(key)
	return call("Module", key)
end

-- Number of own measured runs of a module; the route data carries none yet (0 until AP 10).
function C.Runs(key)
	local m = C.Module(key)
	return m and tonumber(m.runs) or 0
end

-- Quest title from the source, if it brings its own (developer preview); nil = ask the client.
function C.Title(q)
	local r = source
	return r and type(r.Title) == "function" and r.Title(q) or nil
end

function C.Register(event, owner, fn)
	local r = R()
	if r and r.RegisterCallback then
		r.RegisterCallback(event, owner, fn)
	end
end

-- Level cap of the game (WoW: Forever, like Classic Era).
C.MAX_LEVEL = 60

-- Highest level the route data reaches, or nil (requirement A32).
function C.TopLevel()
	return call("TopLevel")
end
