-- SPDX-License-Identifier: GPL-3.0-or-later
-- Danger line (UI/StepFrame.lua, docs/ROUTE-RUNTIME.md §Format 2, window): a step whose waypoints pass hostile
-- creatures carries their highest level (danger); the step window warns in red when it lies 5 or more above the
-- character, where Blizzard shows a creature in red. A step with a task (complete, kill, collect, use) only names the
-- level: its waypoints lead to the task. Counter cases: 4 levels above, a step without the element,
-- the mini view, a step ahead. Invented IDs from 900001; the character is level 5.
local S = require("spec.helpers.uisession")

local A, B = 900001, 900002
local SRC = 32
local MAP = 1429

local function go(west, north, via)
	return { 5, MAP, west, north, 10, SRC, 0, via = via or nil }
end
local function acc(q)
	return { 1, q, SRC, 0 }
end
local function danger(level)
	return { 38, level, SRC, 0 }
end

local function login(steps)
	local d = {
		format = 2,
		faction = "Horde",
		compose = { speed = { starts = { { key = "m1" } }, inserts = {}, core = {} } },
		modules = {
			m1 = { kind = "start", mode = "speed", levels = { 1, 60 }, label = "", version = 1, steps = steps },
		},
		quests = {},
		maps = { [MAP] = 0 },
		texts = {},
	}
	return S.login({
		level = 5,
		before = function(W)
			W.player.faction = { "Horde", "" }
			W.player.race = { "-", "-", 2 }
			W.player.class = { "-", "-", 1 }
			W.titles[A] = "Alpha"
			W.titles[B] = "Beta"
		end,
		loaded = function(ns)
			ns.RouteData.Horde = function()
				return d
			end
		end,
	})
end

local function shown(f)
	return rawget(f, "shown") == true
end

local function step(level, q)
	return { id = "s" .. q, go(-136.5, -8900, true), go(-100, -8850), acc(q), level and danger(level) or nil }
end

describe("Danger line", function()
	it("warns in red when the creatures near the waypoints are 5 or more levels above the character", function()
		local ns = login({ step(10, A) })
		local W = ns.StepFrame.frame
		assert.is_true(shown(W.danger))
		assert.are.equal(ns.L.DANGER:format(10), W.danger.text)
		assert.are.same({ RED_FONT_COLOR:GetRGB() }, W.danger.textColor)
	end)

	it("only names the level in a step with a task: its waypoints lead to the task", function()
		local s = step(10, A)
		s[#s + 1] = { 2, A, 1, SRC, 0 } -- complete A.1
		local ns = login({ s })
		assert.are.equal(ns.L.DANGER_TASK:format(10), ns.StepFrame.frame.danger.text)
	end)

	it("counter cases: 4 levels above, no element, mini view, a step ahead", function()
		local ns = login({ step(9, A) })
		assert.is_false(shown(ns.StepFrame.frame.danger))
		ns = login({ step(nil, A) })
		assert.is_false(shown(ns.StepFrame.frame.danger))
		ns = login({ step(nil, A), step(20, B) })
		assert.is_false(shown(ns.StepFrame.frame.danger))
		ns = login({ step(10, A) })
		ns.UI.Set("mini", true)
		ns.StepFrame.Refresh(true)
		assert.are.equal(0, ns.StepFrame.frame.danger:GetAlpha())
	end)

	it("compiles from the route format", function()
		local ns = login({ step(10, A) })
		assert.are.equal(38, ns.Routes.VERB.DANGER)
		assert.are.equal(3, ns.StepText.SRC_AT[38])
	end)
end)
