-- SPDX-License-Identifier: GPL-3.0-or-later
-- Patrol (UI/Nav.lua, docs/ROUTE-RUNTIME.md §Format 2, window): a round trip at a quest giver who walks a
-- path (target or scan NPC, accept or turn-in, nothing to kill, collect, use or complete) walks back and forth;
-- the arrow turns at the last waypoint and again at the first, a shortcut on the way back counts, a path that
-- already ends on one of its points turns at its far end, and the minimap shows the way to the turn and back. Counter cases: a round trip with a kill, without a target NPC, and a
-- plain path without loop stay as they were. Invented IDs from 900001; the player stands at -136.5 west,
-- -8933.5 north (spec/helpers/ui.lua).
local S = require("spec.helpers.uisession")

local A = 900001
local NPC = 900101
local SRC = 32
local MAP = 1429
local P1, P2, P3 = { -136.5, -8900 }, { -100, -8900 }, { -100, -8850 }

local function go(t, via)
	return { 5, MAP, t[1], t[2], 10, SRC, 0, via = via or nil }
end
local function acc(q)
	return { 1, q, SRC, 0 }
end
local function npc(code)
	return { code or 24, NPC, SRC, 0 }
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
		before = function(W)
			W.player.faction = { "Horde", "" }
			W.player.race = { "-", "-", 2 }
			W.player.class = { "-", "-", 1 }
			W.titles[A] = "Alpha"
		end,
		loaded = function(ns)
			ns.RouteData.Horde = function()
				return d
			end
		end,
	})
end

local function patrol(...)
	local s = { id = "s1", loop = true, go(P1, true), go(P2, true), go(P3, true), acc(A) }
	for _, el in ipairs({ ... }) do
		s[#s + 1] = el
	end
	return s
end

local function target(ns)
	local t = ns.StepFrame.View().target
	return t and { t.wx, t.wy }
end

local function walk(ns, p)
	S.place(p[1], p[2])
	ns.StepFrame.Tick(0.6) -- the window's OnUpdate
	return target(ns)
end

local function coords(list)
	local out = {}
	for i, t in ipairs(list) do
		out[i] = { t.wx, t.wy }
	end
	return out
end

describe("Patrol", function()
	it("turns at the last waypoint and again at the first", function()
		local ns = login({ patrol(npc()) })
		assert.are.same(P1, target(ns))
		assert.are.same(P2, walk(ns, P1))
		assert.are.same(P3, walk(ns, P2))
		assert.are.same(P2, walk(ns, P3)) -- the turn
		assert.are.same(P1, walk(ns, P2))
		assert.are.same(P2, walk(ns, P1)) -- forward again
		assert.are.same(P3, walk(ns, P2))
	end)

	it("knows the quest giver by scan as well; a path ending on one of its points turns at its far end", function()
		local P4 = { -100, -8800 }
		local s = patrol(npc(26))
		table.insert(s, 4, go(P4, true))
		table.insert(s, 5, go(P2, true)) -- P1 P2 P3 P4 P2: back to P2 at the end
		local ns = login({ s })
		walk(ns, P1)
		walk(ns, P2)
		walk(ns, P3)
		assert.are.same(P3, walk(ns, P4)) -- the turn at P4, without the way to P2 and back
		assert.are.same(4, #ns.Nav.Points(ns.Connect.Current()))
	end)

	it("counts a shortcut on the way back", function()
		local P4 = { -100, -8800 }
		local s = patrol(npc())
		table.insert(s, 4, go(P4, true))
		local ns = login({ s })
		walk(ns, P1)
		walk(ns, P2)
		walk(ns, P3)
		assert.are.same(P3, walk(ns, P4)) -- the turn
		assert.are.same(P2, walk(ns, P1)) -- P3 and P2 skipped: at the first point, forward again
	end)

	it("shows the way to the turn and back on the minimap", function()
		local ns = login({ patrol(npc()) })
		assert.are.same({ P1, P2, P3, P2, P1 }, coords((ns.MapPins.WayPoints())))
		walk(ns, P1)
		walk(ns, P2)
		walk(ns, P3)
		local list, _, from = ns.MapPins.WayPoints()
		assert.are.same({ P2, P1, P2, P3 }, coords(list))
		assert.are.equal(-2, from) -- the way back keys the cached list apart from the way out
	end)

	it("counter cases: a round trip with a kill or without a target NPC stays a circle", function()
		for _, extra in ipairs({ { npc(), npc(25) }, {} }) do
			local ns = login({ patrol(unpack(extra)) })
			walk(ns, P1)
			walk(ns, P2)
			assert.are.same(P1, walk(ns, P3))
			assert.is_false(ns.Nav.Points(ns.Connect.Current()).patrol)
		end
	end)

	it("counter case: a path without loop ends at its last waypoint", function()
		local ns = login({ { id = "s1", go(P1, true), go(P2, true), go(P3, true), npc(), acc(A) } })
		walk(ns, P1)
		walk(ns, P2)
		assert.is_nil(walk(ns, P3))
	end)
end)
