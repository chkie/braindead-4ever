-- SPDX-License-Identifier: GPL-3.0-or-later
-- Automation of the flight (UI/Auto.lua, switch `autoFly`, off by default): when the player opens the flight
-- map and the flight is the current step of the route, or a companion beside it, the addon takes the flight to
-- that step's flight point if the map shows it as reachable. A flight further ahead, an unreachable or missing
-- flight point, Shift, a fight, the switch off or a map closed again leave the map as it is. A route in format 2
-- of our own with invented IDs; the flight points 9001 and 9002 are not in the flight facts.
local wow = require("spec.helpers.wow")
local S = require("spec.helpers.uisession")

local A, B = 900001, 900002
local SRC = 32
local MAP = 1429
local HOME, NEAR, FAR = 9000, 9001, 9002

local function acc(q)
	return { 1, q, SRC, 0 }
end
local function fly(node)
	return { 33, node, SRC, 0 }
end

local function data(steps)
	return {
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
end

-- An Orc Warrior on the given steps at a flight master whose map shows HOME (current), NEAR (reachable) and FAR
-- (unreachable). opts: autoFly (default true), before(world).
local function login(steps, opts)
	opts = opts or {}
	local d = data(steps)
	local ui = {}
	if opts.autoFly ~= false then
		ui.autoFly = true
	end
	local ns = S.login({
		saved = { ui = ui },
		before = function(W)
			W.player.faction = { "Horde", "" }
			W.player.race = { "-", "-", 2 }
			W.player.class = { "-", "-", 1 }
			W.titles[A], W.titles[B] = "Alpha", "Bravo"
			W.taxi.nodes = {
				{ nodeID = HOME, state = 0, slotIndex = 1 },
				{ nodeID = NEAR, state = 1, slotIndex = 2 },
				{ nodeID = FAR, state = 2, slotIndex = 3 },
			}
			W.taxi.takes = {}
			_G.TakeTaxiNode = function(slot)
				W.taxi.taken = slot
				W.taxi.takes[#W.taxi.takes + 1] = slot
			end
			if opts.before then
				opts.before(W)
			end
		end,
		loaded = function(n)
			n.RouteData.Horde = function()
				return d
			end
		end,
	})
	return ns, wow.world
end

local function openMap(after)
	wow.fire("TAXIMAP_OPENED", 1)
	if after then
		after()
	end
	wow.advance(0.3)
end

local function step(id, opts, ...)
	local s = { id = id, ... }
	for k, v in pairs(opts or {}) do
		s[k] = v
	end
	return s
end

describe("Automation: the flight of the route", function()
	it("takes the flight when its step becomes current or a fight ends while the map is open", function()
		-- report of 23.12.2026: the decision ran only when the map opened
		local ns, W = login({ step("s1", nil, acc(A)), step("s2", nil, fly(NEAR)) })
		openMap()
		assert.are.same({}, W.taxi.takes)
		assert.is_true(ns.Route.Skip(ns.Route.Current().key))
		assert.are.same({ 2 }, W.taxi.takes)
		local _, W2 = login({ step("s1", nil, fly(NEAR)), step("s2", nil, acc(A)) })
		S.combat(true)
		openMap()
		assert.are.same({}, W2.taxi.takes)
		S.combat(false)
		assert.are.same({ 2 }, W2.taxi.takes)
		S.combat(true)
		S.combat(false)
		assert.are.same({ 2 }, W2.taxi.takes) -- Try: once
		-- counter case: a closed map is not looked at again
		local ns3, W3 = login({ step("s1", nil, acc(A)), step("s2", nil, fly(NEAR)) })
		openMap()
		wow.fire("TAXIMAP_CLOSED")
		ns3.Route.Skip(ns3.Route.Current().key)
		assert.are.same({}, W3.taxi.takes)
	end)

	it("takes the flight of the current step once the flight map is open", function()
		local ns, W = login({ step("s1", nil, fly(NEAR)), step("s2", nil, acc(A)) })
		assert.are.equal("s1", ns.Route.Current().id)
		openMap()
		assert.are.same({ 2 }, W.taxi.takes)
		assert.are.same({}, wow.errors)
	end)

	it("takes it also with an open companion before it (h-v1-27-1448 s6 and s8)", function()
		local ns, W = login({
			step("s6", { opt = true, till = "s9" }, acc(A)),
			step("s8", nil, fly(NEAR)),
			step("s9", nil, acc(B)),
		})
		assert.are.equal("s8", ns.Route.Current().id)
		openMap()
		assert.are.same({ 2 }, W.taxi.takes)
	end)

	it("takes the flight of a companion beside the current step (s32 beside s35)", function()
		local _, W = login({ step("s32", { till = "s35" }, fly(NEAR)), step("s35", nil, acc(A)) })
		openMap()
		assert.are.same({ 2 }, W.taxi.takes)
	end)

	it("counter case: a flight further ahead leaves the map open", function()
		local ns, W = login({ step("s1", nil, acc(A)), step("s2", nil, fly(NEAR)) })
		assert.are.equal("s1", ns.Route.Current().id)
		openMap()
		assert.are.same({}, W.taxi.takes)
	end)

	it("counter case: an unreachable or missing flight point leaves the map open", function()
		local _, W = login({ step("s1", nil, fly(FAR)), step("s2", nil, acc(A)) })
		openMap()
		assert.are.same({}, W.taxi.takes)
		local _, W2 = login({ step("s1", nil, fly(9999)), step("s2", nil, acc(A)) })
		openMap()
		assert.are.same({}, W2.taxi.takes)
	end)

	it("counter case: Shift, a fight, the switch off or a map closed again stop it", function()
		local steps = { step("s1", nil, fly(NEAR)), step("s2", nil, acc(A)) }
		local _, W = login(steps)
		W.shift = true
		openMap()
		assert.are.same({}, W.taxi.takes, "Shift when the map opens")
		_, W = login(steps)
		openMap(function()
			W.shift = true
		end)
		assert.are.same({}, W.taxi.takes, "Shift before the flight")
		_, W = login(steps)
		W.combat = true
		openMap()
		assert.are.same({}, W.taxi.takes, "in a fight")
		_, W = login(steps, { autoFly = false })
		openMap()
		assert.are.same({}, W.taxi.takes, "switch off")
		_, W = login(steps)
		openMap(function()
			wow.fire("TAXIMAP_CLOSED")
		end)
		assert.are.same({}, W.taxi.takes, "map closed again")
	end)

	it("tries each flight point at most once within ten seconds", function()
		local _, W = login({ step("s1", nil, fly(NEAR)), step("s2", nil, acc(A)) })
		openMap()
		wow.fire("TAXIMAP_CLOSED")
		openMap()
		assert.are.same({ 2 }, W.taxi.takes)
		wow.fire("TAXIMAP_CLOSED")
		wow.advance(10)
		openMap()
		assert.are.same({ 2, 2 }, W.taxi.takes)
	end)

	it("is off by default", function()
		local ns = S.login()
		assert.is_false(ns.UI.Get("autoFly"))
	end)
end)
