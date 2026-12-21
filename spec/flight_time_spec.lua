-- SPDX-License-Identifier: GPL-3.0-or-later
-- Flight time in the flight step (Routes/FlightTime.lua, docs/ROUTE-RUNTIME.md §Flight time): the step text
-- names the seconds of the trip from the flight point at the step's place to the step's flight point. Before
-- the flight map opens the quickest way over the legs of the flight facts counts (a leg without seconds costs
-- the straight distance times secondsPerYard); with the map open the way the game flies; Frequent Flier makes
-- it 20 % faster. Without a way, without a flight point near the step's place or on another continent the text
-- stays as before. A route in format 2 and flight facts of our own with invented IDs.
local wow = require("spec.helpers.wow")
local S = require("spec.helpers.uisession")

local A = 900001
local SRC = 32
local MAP, MAP2 = 1429, 1411
local HOME, MID, NEAR = 9000, 9001, 9002

local PLAIN = "Fly to the next flight point"

local function fly(node)
	return { 33, node, SRC, 0 }
end
local function at(map, west, north)
	return { 5, map, west, north, 10, SRC, 0, 1 }
end
local function acc(q)
	return { 1, q, SRC, 0 }
end

-- steps: the flight step s1 at `place` (default: HOME's flight master) to NEAR, then s2.
-- opts: legs, place, frequent (rank of Frequent Flier), map ({ path = { slots } } of the open flight map).
local function login(opts)
	opts = opts or {}
	local place = opts.place or at(MAP, 2, 3)
	local steps = {
		{ id = "s1", place, fly(NEAR) },
		{ id = "s2", acc(A) },
	}
	local d = {
		format = 2,
		faction = "Horde",
		compose = { speed = { starts = { { key = "m1" } }, inserts = {}, core = {} } },
		modules = {
			m1 = { kind = "start", mode = "speed", levels = { 1, 60 }, label = "", version = 1, steps = steps },
		},
		quests = {},
		maps = { [MAP] = 0, [MAP2] = 1 },
		texts = {},
	}
	local ns = S.login({
		before = function(W)
			W.player.faction = { "Horde", "" }
			W.player.race = { "-", "-", 2 }
			W.player.class = { "-", "-", 1 }
			W.titles[A] = "Alpha"
			W.taxi.nodes = {
				{ nodeID = HOME, state = 0, slotIndex = 1 },
				{ nodeID = MID, state = 1, slotIndex = 2 },
				{ nodeID = NEAR, state = 1, slotIndex = 3 },
			}
			W.taxi.routes = opts.map and { [3] = opts.map } or nil
			_G.Constants = { LegacyConsts = { LEGACY_TREE_ADVENTURE_ID = 1188 } }
			_G.C_Traits = {
				GetConfigIDByTreeID = function(tree)
					return tree == 1188 and 77 or nil
				end,
				GetNodeInfo = function(config, node)
					return { currentRank = (config == 77 and node == 110300) and (opts.frequent or 0) or 0 }
				end,
			}
		end,
		loaded = function(n)
			n.RouteData.Horde = function()
				return d
			end
			n.FlightFacts = {
				secondsPerYard = 0.05,
				nodes = { [HOME] = { 0, 0, 0 }, [MID] = { 0, 1000, 0 }, [NEAR] = { 0, 2000, 0 } },
				legs = opts.legs or {},
			}
			n.FlightTime.Reset()
		end,
	})
	return ns, wow.world
end

local function text(ns)
	return ns.StepText.Step(ns.Route.Current())
end

describe("Flight time in the flight step", function()
	it("names the seconds of a direct leg", function()
		local ns = login({ legs = { ["9000>9002"] = 150 } })
		assert.are.equal("s1", ns.Route.Current().id)
		assert.are.equal(PLAIN .. " (flight time 3 min)", text(ns))
		assert.are.same({}, wow.errors)
	end)

	it("adds the legs of the quickest way with a stop", function()
		local ns = login({ legs = { ["9000>9001"] = 60, ["9001>9002"] = 70, ["9002>9000"] = 10 } })
		assert.are.equal(PLAIN .. " (flight time 2 min)", text(ns))
	end)

	it("counts a leg without seconds as straight distance times secondsPerYard", function()
		-- 1000 yards * 0.05 = 50 seconds, plus 250
		local ns = login({ legs = { ["9000>9001"] = 0, ["9001>9002"] = 250 } })
		assert.are.equal(PLAIN .. " (flight time 5 min)", text(ns))
	end)

	it("counter case: without a way the text stays as before", function()
		local ns = login({ legs = { ["9002>9000"] = 150 } })
		assert.are.equal(PLAIN, text(ns))
	end)

	it("counter case: a place too far from a flight point or on another continent has no start", function()
		local legs = { ["9000>9002"] = 150 }
		assert.are.equal(PLAIN, text((login({ legs = legs, place = at(MAP, 31, 0) }))))
		assert.are.equal(PLAIN, text((login({ legs = legs, place = at(MAP2, 2, 3) }))))
		assert.are.equal(PLAIN .. " (flight time 3 min)", text((login({ legs = legs, place = at(MAP, 29, 0) }))))
	end)

	it("is 20 % faster with Frequent Flier", function()
		local ns = login({ legs = { ["9000>9002"] = 150 }, frequent = 1 })
		assert.are.equal(PLAIN .. " (flight time 2 min)", text(ns)) -- 125 seconds
	end)

	it("takes the way the open flight map shows", function()
		local ns, W = login({
			legs = { ["9000>9001"] = 60, ["9001>9002"] = 70, ["9000>9002"] = 20 },
			map = { 1, 2, 3 },
		})
		assert.are.equal(PLAIN .. " (flight time under 1 min)", text(ns))
		wow.fire("TAXIMAP_OPENED", 1)
		assert.are.equal(PLAIN .. " (flight time 2 min)", text(ns))
		assert.is_true((W.taxi.reads or 0) >= 1)
		assert.are.same({}, wow.errors)
	end)

	it("counter case: a map way that does not end at the step's flight point changes nothing", function()
		local ns = login({
			legs = { ["9000>9001"] = 60, ["9001>9002"] = 70, ["9000>9002"] = 20 },
			map = { 1, 2 },
		})
		wow.fire("TAXIMAP_OPENED", 1)
		assert.are.equal(PLAIN .. " (flight time under 1 min)", text(ns))
	end)
end)
