-- SPDX-License-Identifier: GPL-3.0-or-later
-- Flight countdown (Routes/FlightTime.lua, UI/StepFrame.lua, docs/ROUTE-RUNTIME.md §Flight time): the flight point
-- chosen on the map (post-hook on TakeTaxiNode) and the seconds of the way the game flies there; from the take-off
-- (PLAYER_CONTROL_LOST, UnitOnTaxi) the step window shows where to and the time left, also in the mini view, until
-- the landing (PLAYER_CONTROL_GAINED). Frequent Flier makes it 20 % faster; without seconds only where to; at 0
-- "landing any moment". Counter cases: a choice without take-off, a take-off without a choice, a choice older than
-- 10 seconds, a measured trip over other flight points. Invented IDs; the flight facts are our own.
local wow = require("spec.helpers.wow")
local S = require("spec.helpers.uisession")

local A = 900001
local SRC = 32
local MAP = 1429
local HOME, MID, FAR = 9000, 9001, 9002

local function login(opts)
	opts = opts or {}
	local d = {
		format = 2,
		faction = "Horde",
		compose = { speed = { starts = { { key = "m1" } }, inserts = {}, core = {} } },
		modules = {
			m1 = {
				kind = "start",
				mode = "speed",
				levels = { 1, 60 },
				label = "",
				version = 1,
				steps = { { id = "s1", { 1, A, SRC, 0 } } },
			},
		},
		quests = {},
		maps = { [MAP] = 0 },
		texts = {},
	}
	local ns = S.login({
		before = function(W)
			W.player.faction = { "Horde", "" }
			W.player.race = { "-", "-", 2 }
			W.player.class = { "-", "-", 1 }
			W.titles[A] = "Alpha"
			W.taxi.nodes = {
				{ nodeID = HOME, state = 0, slotIndex = 1, name = "Home Post" },
				{ nodeID = MID, state = 1, slotIndex = 2, name = "Mid Post" },
				{ nodeID = FAR, state = 1, slotIndex = 3, name = not opts.noName and "Sun Rock" or nil },
			}
			W.taxi.routes = { [3] = { 1, 2, 3 } }
			_G.Constants = { LegacyConsts = { LEGACY_TREE_ADVENTURE_ID = 1188 } }
			_G.C_Traits = {
				GetConfigIDByTreeID = function()
					return 77
				end,
				GetNodeInfo = function(_, node)
					return { currentRank = node == 110300 and (opts.frequent or 0) or 0 }
				end,
			}
		end,
		loaded = function(n)
			n.RouteData.Horde = function()
				return d
			end
			n.FlightFacts = {
				nodes = { [HOME] = { 0, 0, 0 }, [MID] = { 1, 0, 0 }, [FAR] = { 1, 9, 9 } },
				legs = opts.legs or { ["9000>9001"] = 60, ["9001>9002"] = 70 },
				trips = opts.trips,
			}
			n.FlightTime.Reset()
		end,
	})
	return ns, wow.world
end

local function line(ns)
	local f = ns.StepFrame.frame.flight
	return rawget(f, "shown") == true and f.text or nil
end

-- Choose FAR on the map, take off after `wait` seconds.
local function takeOff(W, wait)
	TakeTaxiNode(3)
	wow.advance(wait or 0)
	W.onTaxi = true
	wow.fire("PLAYER_CONTROL_LOST")
	wow.advance(1)
end

local function tick(ns, seconds)
	wow.advance(seconds)
	ns.StepFrame.Tick(0.6)
end

describe("Flight countdown", function()
	it("counts down from the take-off to the landing", function()
		local ns, W = login()
		assert.is_nil(line(ns))
		takeOff(W)
		assert.are.equal("Flight to Sun Rock: 2:09 left", line(ns)) -- 130 seconds, 1 gone
		tick(ns, 60)
		assert.are.equal("Flight to Sun Rock: 1:09 left", line(ns))
		W.onTaxi = false
		wow.fire("PLAYER_CONTROL_GAINED")
		assert.is_nil(line(ns))
		assert.are.same({}, wow.errors)
	end)

	it("is 20 % faster with Frequent Flier and says landing any moment at 0", function()
		local ns, W = login({ frequent = 1 })
		takeOff(W)
		assert.are.equal("Flight to Sun Rock: 1:48 left", line(ns)) -- 130 / 1.2 = 108.3 seconds, 1 gone
		tick(ns, 120)
		assert.are.equal("Flight to Sun Rock: landing any moment", line(ns))
	end)

	it("starts from the measured seconds of the whole trip when the facts have them", function()
		local ns, W = login({ trips = { ["9000>9001>9002"] = 151 } })
		takeOff(W)
		assert.are.equal("Flight to Sun Rock: 2:30 left", line(ns)) -- measured 151, not the sum 130
		-- a measured trip over other flight points does not count: the sum of the legs stays
		ns, W = login({ trips = { ["9000>9003>9002"] = 151 } })
		takeOff(W)
		assert.are.equal("Flight to Sun Rock: 2:09 left", line(ns))
		-- Frequent Flier makes the measured trip 20 % faster as well
		ns, W = login({ trips = { ["9000>9001>9002"] = 151 }, frequent = 1 })
		takeOff(W)
		assert.are.equal("Flight to Sun Rock: 2:05 left", line(ns)) -- 151 / 1.2 = 125.8, 1 gone
	end)

	it("shows only where to without seconds, and stays in the mini view", function()
		local ns, W = login({ legs = { ["9000>9001"] = 60 } })
		takeOff(W)
		assert.are.equal("Flight to Sun Rock", line(ns))
		ns.UI.Set("mini", true)
		ns.StepFrame.Refresh(true)
		assert.are.equal("Flight to Sun Rock", line(ns))
		assert.are_not.equal(0, ns.StepFrame.frame.flight:GetAlpha() or 1)
	end)

	it("names no flight point when the map gives no name", function()
		local ns, W = login({ noName = true })
		takeOff(W)
		assert.are.equal("In flight: 2:09 left", line(ns))
	end)

	it(
		"counter cases: a choice without take-off (also with control lost on the ground), a take-off without a choice, a choice older than 10 seconds",
		function()
			local ns = login()
			TakeTaxiNode(3)
			wow.advance(5)
			assert.is_nil(line(ns))
			wow.fire("PLAYER_CONTROL_LOST") -- control lost on the ground (a stun): no flight
			wow.advance(1)
			assert.is_nil(line(ns))
			local W
			ns, W = login()
			W.onTaxi = true
			wow.fire("PLAYER_CONTROL_LOST")
			wow.advance(1)
			assert.is_nil(line(ns))
			ns, W = login()
			takeOff(W, 11)
			assert.is_nil(line(ns))
		end
	)
end)
