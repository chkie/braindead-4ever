-- SPDX-License-Identifier: GPL-3.0-or-later
-- Waypoints on the minimap (UI/MapPins.lua, docs/ROUTE-RUNTIME.md §Format 2, window): with map pins on, the
-- waypoints still ahead of the current step show as gold dots, the next one larger, joined by a dashed line
-- from the player that is cut at the round edge; dots outside the edge are hidden, the next one floats on it; a
-- reached point goes; a round trip shows all its points from the next one on; the rotating minimap turns them.
-- Counter cases: no waypoints, map pins off, guidance paused, another continent. Invented IDs from 900001; the
-- player stands at -136.5 west, -8933.5 north (spec/helpers/ui.lua); the minimap is 140 wide for 200 yards.
local S = require("spec.helpers.uisession")

local A = 900001
local SRC = 32
local MAP = 1429
local P1, P2, GOAL = { -136.5, -8900 }, { -100, -8900 }, { -100, -8850 }

local function go(west, north, r, via)
	return { 5, MAP, west, north, r, SRC, 0, via = via or nil }
end
local function acc(q)
	return { 1, q, SRC, 0 }
end

local function login(steps, opts)
	opts = opts or {}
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
			if opts.before then
				opts.before(W)
			end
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

-- Shown dots as { x, y, size }, rounded.
local function dots(ns)
	local out = {}
	for _, d in ipairs(ns.MapPins.way.dots) do
		if shown(d) then
			local _, _, _, x, y = d:GetPoint(1)
			out[#out + 1] = { math.floor(x + 0.5), math.floor(y + 0.5), (d:GetWidth()) }
		end
	end
	return out
end

local WALK = { { id = "s1", go(P1[1], P1[2], 10, true), go(P2[1], P2[2], 10, true), go(GOAL[1], GOAL[2], 10), acc(A) } }

describe("Waypoints on the minimap", function()
	it("shows the waypoints ahead as dots, the next one larger, with a dashed line", function()
		local ns = login(WALK)
		local way = ns.MapPins.way
		assert.is_true(shown(way))
		local nd, nl = ns.MapPins.WayDraw()
		assert.are.equal(3, nd)
		assert.is_true(nl > 3) -- dashes, not one line per segment
		-- P1 33.5 yards north: up; P2 also 36.5 yards west: left; GOAL further north
		assert.are.same({ { 0, 12, 14 }, { -13, 12, 8 }, { -13, 29, 8 } }, dots(ns))
		assert.are.equal("levelup-dot-gold", way.dots[1].atlas)
		for i = 1, nl do
			local l = way.dashes[i]
			assert.is_true(shown(l))
			local sx, sy = l.start[3], l.start[4]
			assert.is_true(sx * sx + sy * sy <= 63.01 ^ 2) -- inside the round edge (0.9 of 70)
		end
	end)

	it("drops a reached waypoint", function()
		local ns = login(WALK)
		S.place(P1[1], P1[2])
		ns.StepFrame.Tick(0.6) -- the window's OnUpdate passes the waypoint
		ns.MapPins.WayDraw()
		local d = dots(ns)
		assert.are.equal(2, #d)
		assert.are.equal(14, d[1][3]) -- P2 is the next one now
	end)

	it("hides dots beyond the edge and lets the next one float on it; the line ends at the edge", function()
		local ns = login({
			{ id = "s1", go(-136.5, -8000, 10, true), go(-136.5, -7900, 10, true), go(-136.5, -7800, 10), acc(A) },
		})
		local nd, nl = ns.MapPins.WayDraw()
		assert.are.equal(1, nd)
		assert.are.same({ { 0, 63, 14 } }, dots(ns))
		local far = 0
		for i = 1, nl do
			far = math.max(far, ns.MapPins.way.dashes[i].stop[4])
		end
		assert.is_true(far <= 63.01 and far > 55)
	end)

	it("shows all points of a round trip from the next one on", function()
		local ns = login({
			{
				id = "s1",
				loop = true,
				go(P1[1], P1[2], 0),
				go(P2[1], P2[2], 10, true),
				go(GOAL[1], GOAL[2], 10, true),
				acc(A),
			},
		})
		S.place(P2[1], P2[2])
		ns.StepFrame.Tick(0.6)
		ns.MapPins.WayDraw()
		local d = dots(ns)
		assert.are.equal(2, #d)
		assert.are.equal(14, d[1][3])
		assert.are.same({ 0, 18 }, { d[1][1], d[1][2] }) -- GOAL first, 50 yards north of P2
	end)

	it("turns with the rotating minimap", function()
		local ns = login(WALK, {
			before = function(W)
				W.cvars.rotateMinimap = "1"
				W.player.facing = math.pi / 2 -- facing west: north lies to the right
			end,
		})
		ns.MapPins.WayDraw()
		assert.are.same({ 12, 0, 14 }, dots(ns)[1])
	end)

	it("cuts a segment at the circle", function()
		local ns = login(WALK)
		local a, b, c, d = ns.MapPins.Clip(0, 0, 2, 0, 0.9)
		assert.are.same({ 0, 0, 0.9, 0 }, { a, b, c, d })
		assert.is_nil(ns.MapPins.Clip(1, 1, 2, 1, 0.9)) -- entirely outside
	end)

	it("counter cases: no waypoints, map pins off, paused, another continent", function()
		local ns = login({ { id = "s1", go(GOAL[1], GOAL[2], 10), acc(A) } })
		assert.is_false(shown(ns.MapPins.way))
		ns = login(WALK)
		ns.UI.Set("pins", false)
		assert.is_false(shown(ns.MapPins.way))
		ns = login(WALK)
		ns.UI.SetPaused(true)
		assert.is_false(shown(ns.MapPins.way))
		ns = login(WALK)
		S.place(P1[1], P1[2], 1)
		assert.are.equal(0, (ns.MapPins.WayDraw()))
	end)
end)
