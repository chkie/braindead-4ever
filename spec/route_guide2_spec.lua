-- SPDX-License-Identifier: GPL-3.0-or-later
-- Routes/Guide.lua (module "route") with data in format 2: the login builds Routes/Runtime2.lua, game events
-- lead the route, progress survives /reload, the world reads the client (areas, hearthstone, money, spells,
-- gear, cooldowns, auras, skills, reputation, flight points), arrival is checked on a timer outside a fight,
-- and the functions of format 1 give nothing. Invented IDs from 900001.
local wow = require("spec.helpers.wow")

local A, B, C = 900001, 900002, 900003
local SRC = 32

local function acc(q)
	return { 1, q, SRC, 0 }
end
local function comp(q)
	return { 2, q, SRC, 0 }
end
local function tin(q)
	return { 3, q, SRC, 0 }
end

-- One module m1 (levels 1 to 60) of the given steps; Orc (2) Warrior (1) start there.
local function data(steps)
	return {
		format = 2,
		faction = "Horde",
		compose = { speed = { starts = { { key = "m1" } }, inserts = {}, core = {} } },
		modules = {
			m1 = { kind = "start", mode = "speed", levels = { 1, 60 }, label = "", version = 1, steps = steps },
		},
		quests = {},
		maps = { [1411] = 1 },
		texts = {},
	}
end

local client -- what the mocked client functions return, per session

-- Client functions the route reads for format 2 that the shared helper does not have.
local function mock()
	local W = wow.world
	_G.UnitPosition = function()
		local p = client.pos
		if p then
			return p[2], p[1], 0, p[3] -- north, west, height, instance
		end
	end
	_G.C_SpellBook = {
		IsSpellKnown = function(id)
			return client.spells[id] == true
		end,
	}
	_G.C_Map.GetAreaInfo = function(id)
		return client.areas[id]
	end
	_G.GetSubZoneText = function()
		return client.sub or ""
	end
	_G.GetMinimapZoneText = function()
		return client.sub or ""
	end
	_G.GetRealZoneText = function()
		return client.zone or ""
	end
	_G.GetZoneText = function()
		return client.zone or ""
	end
	_G.GetBindLocation = function()
		return client.bind or ""
	end
	_G.GetInventoryItemID = function(_, slot)
		return client.gear[slot] and client.gear[slot].id
	end
	_G.GetInventoryItemQuality = function(_, slot)
		return client.gear[slot] and client.gear[slot].q
	end
	_G.GetMoney = function()
		return client.money
	end
	_G.C_Container = {
		GetContainerNumSlots = function(bag)
			return client.bags and client.bags[bag] and #client.bags[bag] or 0
		end,
		GetContainerItemInfo = function(bag, slot)
			return client.bags and client.bags[bag] and client.bags[bag][slot]
		end,
		GetItemCooldown = function(id)
			local c = client.itemcd[id]
			if c then
				return c[1], c[2], 1
			end
			return 0, 0, 1
		end,
	}
	_G.C_Item = _G.C_Item or {}
	_G.C_Item.GetItemInfo = function(id)
		local price = client.prices and client.prices[id]
		if price == nil then
			return nil
		end
		return "item", "link", 1, 1, 1, "type", "sub", 20, "", 1, price
	end
	_G.C_Spell = {
		GetSpellCooldown = function(id)
			return client.spellcd[id] or { startTime = 0, duration = 0, isEnabled = true, isOnGCD = false }
		end,
	}
	_G.C_UnitAuras = {
		GetPlayerAuraBySpellID = function(id)
			return client.auras[id]
		end,
	}
	_G.C_SkillInfo = {
		GetSkillLineInfoByID = function(id)
			return client.skills[id] and { skillID = id, rank = client.skills[id] }
		end,
	}
	_G.C_Reputation = {
		GetFactionDataByID = function(id)
			return client.reps[id] and { factionID = id, reaction = client.reps[id] }
		end,
	}
	_G.C_TaxiMap.GetTaxiNodesForMap = function(map)
		return client.taxi[map] or {}
	end
	_G.C_QuestLog.IsQuestTrivial = function(q)
		return client.trivial[q] == true
	end
	W.mapInfo[1411] = { mapID = 1411, name = "Durotar", mapType = 3, parentMapID = 1414 }
	W.mapInfo[1414] = { mapID = 1414, name = "Kalimdor", mapType = 2, parentMapID = 947 }
	W.mapInfo[947] = { mapID = 947, name = "Azeroth", mapType = 1 }
end

-- A session of an Orc Warrior on the given steps. opts: steps, level, char (saved per character), keep
-- (client state of the session before), log and done (quest log and quests handed in at the login).
local function login(opts)
	wow.reset({ char = opts.char })
	local P = wow.world.player
	P.faction = { "Horde", "" }
	P.race = { "-", "-", 2 }
	P.class = { "-", "-", 1 }
	P.level = opts.level or 5
	P.xp, P.xpMax = 0, 400
	P.map = 1411
	wow.world.questLog = opts.log or wow.world.questLog
	for q in pairs(opts.done or {}) do
		wow.world.completed[q] = true
	end
	client = opts.keep
		or {
			spells = {},
			areas = {},
			gear = {},
			itemcd = {},
			spellcd = {},
			auras = {},
			skills = {},
			reps = {},
			taxi = {},
			trivial = {},
		}
	mock()
	local ns = wow.loadFiles(wow.addonFiles())
	local d = data(opts.steps)
	ns.RouteData.Horde = function()
		return d
	end
	wow.fire("ADDON_LOADED", "Braindead4Ever")
	wow.fire("PLAYER_LOGIN")
	wow.fire("PLAYER_ENTERING_WORLD", true, false)
	return ns
end

local function deepcopy(t)
	if type(t) ~= "table" then
		return t
	end
	local c = {}
	for k, v in pairs(t) do
		c[deepcopy(k)] = deepcopy(v)
	end
	return c
end

local function reload(opts)
	wow.fire("PLAYER_LOGOUT")
	return login({
		steps = opts.steps,
		char = deepcopy(_G.BraindeadForeverCharDB),
		keep = client,
		log = deepcopy(wow.world.questLog),
		done = deepcopy(wow.world.completed),
	})
end

local function accept(q)
	local W = wow.world
	W.questLog[#W.questLog + 1] = { questID = q, objectives = {} }
	wow.fire("QUEST_ACCEPTED", q)
	wow.advance(0.2)
end

local function cur(ns)
	local c = ns.Route.Current()
	return c and c.id
end

describe("Route module with data in format 2", function()
	it("builds the runtime of format 2, quest events lead it, progress survives /reload", function()
		local opts =
			{ steps = { { id = "s1", acc(A) }, { id = "s2", comp(A) }, { id = "s3", tin(A) }, { id = "s4", acc(B) } } }
		local ns = login(opts)
		assert.are.equal("on", ns.Modules.state.route)
		assert.are.equal(2, ns.Route.Format())
		assert.are.equal("s1", cur(ns))
		accept(A)
		assert.are.equal("s2", cur(ns))
		ns.Route.Check() -- the player checks the objective step off
		assert.are.equal("s3", cur(ns))
		ns = reload(opts)
		assert.are.equal("s3", cur(ns))
		assert.are.equal(2, _G.BraindeadForeverCharDB.route.speed.v)
		assert.are.same({}, wow.errors)
	end)

	it("a saved state of format 1 starts at the entry (counterpart: one of format 2 keeps its step)", function()
		local steps = { { id = "s1", acc(A) }, { id = "s2", acc(B) }, { id = "s3", acc(C) } }
		local ns = login({
			steps = steps,
			char = { route = { mode = "speed", speed = { v = 1, race = 2, class = 1, anchor = "m1/s3" } } },
		})
		assert.are.equal("s1", cur(ns))
		ns = login({
			steps = steps,
			char = { route = { mode = "speed", speed = { v = 2, race = 2, class = 1, anchor = "m1/s3" } } },
		})
		assert.are.equal("s3", cur(ns))
	end)

	it("the world reads every condition from the client, and a condition the client cannot tell holds", function()
		local ns = login({ steps = { { id = "s1", acc(A) } } })
		local rt = ns.Route.Runtime()
		local s = rt.steps[1]
		local function cond(c)
			return rt:Cond(s, c)
		end
		client.areas[5001] = "Klingenhügel"
		client.sub, client.zone = "Anderswo", "Durotar"
		assert.is_false(cond({ 7, 5001 }))
		client.sub = "Klingenhügel"
		assert.is_true(cond({ 7, 5001 }))
		client.bind = "Orgrimmar"
		assert.is_false(cond({ 13, 5001 }))
		client.bind = "Klingenhügel"
		assert.is_true(cond({ 13, 5001 }))
		client.money = 50
		assert.is_false(cond({ 10, 4, 100 }))
		client.money = 150
		assert.is_true(cond({ 10, 4, 100 }))
		-- worth: money plus the sell value of the grey items in the bags (what the merchant step sells); water the
		-- character keeps, an item without value and the gear worn do not count (plausibility check 26.12.2026, B1)
		client.money = 4
		client.bags = {
			[0] = {
				{ itemID = 159, stackCount = 6, quality = 1 },
				{ itemID = 6948, stackCount = 1, quality = 1, hasNoValue = true },
				{ itemID = 7073, stackCount = 2, quality = 0 },
			},
		}
		client.prices = { [159] = 1, [6948] = 50, [7073] = 2, [2652] = 5 }
		client.gear[5] = { id = 2652, q = 1 }
		assert.is_false(cond({ 24, 4, 10 })) -- 4 + 2 * 2: the six waters would make it 14
		client.money = 6
		assert.is_true(cond({ 24, 4, 10 }))
		client.prices[7073] = nil
		assert.is_true(cond({ 24, 1, 10 })) -- a sell price the client does not know yet: the condition holds
		client.prices[7073], client.bags[0][3].quality = 2, nil
		assert.is_true(cond({ 24, 1, 10 })) -- nor the quality
		client.gear[5], client.bags, client.prices, client.money = nil, nil, nil, 150
		assert.is_false(cond({ 21, 6603 }))
		client.spells[6603] = true
		assert.is_true(cond({ 21, 6603 }))
		assert.is_true(cond({ 9, 16, 3, 1, 2 })) -- empty main hand counts as quality 0
		assert.is_false(cond({ 9, 16, 1, 5, 100 })) -- and as dps 0
		client.gear[16] = { id = 25, q = 3 }
		assert.is_false(cond({ 9, 16, 3, 1, 2 }))
		client.gear[16].q = 1
		assert.is_true(cond({ 9, 16, 3, 1, 2 }))
		assert.is_true(cond({ 9, 16, 1, 5, 100 })) -- dps: the client cannot tell, the condition holds
		assert.is_false(cond({ 11, 1, 6948, 5, 0 }))
		client.itemcd[6948] = { GetTime() - 10, 60 }
		assert.is_true(cond({ 11, 1, 6948, 5, 0 }))
		client.spellcd[777] = { startTime = GetTime(), duration = 1.5, isEnabled = true, isOnGCD = true }
		assert.is_false(cond({ 11, 2, 777, 5, 0 })) -- the global cooldown does not count
		client.spellcd[777] = { startTime = GetTime(), duration = 30, isEnabled = true, isOnGCD = false }
		assert.is_true(cond({ 11, 2, 777, 5, 0 }))
		assert.is_false(cond({ 12, 4242 }))
		client.auras[4242] = { spellId = 4242 }
		assert.is_true(cond({ 12, 4242 }))
		assert.is_false(cond({ 14, 762, 4, 75 }))
		client.skills[762] = 75
		assert.is_true(cond({ 14, 762, 4, 75 }))
		client.reps[76] = 4
		assert.is_false(cond({ 15, 76, 4, 5 }))
		client.reps[76] = 5
		assert.is_true(cond({ 15, 76, 4, 5 }))
		client.taxi[1414] = { { nodeID = 10, isUndiscovered = true } }
		assert.is_false(cond({ 23, 10 }))
		client.taxi[1414] = { { nodeID = 10, isUndiscovered = false } }
		assert.is_false(cond({ 23, 10 })) -- asked once per zone: the next zone change asks again
		wow.fire("ZONE_CHANGED_NEW_AREA")
		assert.is_true(cond({ 23, 10 }))
		_G.GetMoney = nil
		ns = login({ steps = { { id = "s1", acc(A) } }, keep = client })
		_G.GetMoney = nil
		assert.is_true(ns.Route.Runtime():Cond(ns.Route.Runtime().steps[1], { 10, 4, 100 }))
	end)

	it("parts read the client: objective, spell learned, item equipped", function()
		local ns = login({ steps = { { id = "s1", acc(A) } } })
		local rt = ns.Route.Runtime()
		local s = rt.steps[1]
		wow.world.questLog[1] = { questID = A, objectives = { { finished = false }, { finished = true } } }
		assert.is_false(rt:Done(s, { 2, A, SRC, 0, obj = 1 }))
		assert.is_true(rt:Done(s, { 2, A, SRC, 0, obj = 2 }))
		assert.is_false(rt:Done(s, { 13, 6603, SRC, 0 }))
		client.spells[6603] = true
		assert.is_true(rt:Done(s, { 13, 6603, SRC, 0 }))
		assert.is_false(rt:Done(s, { 20, 25, 16, SRC, 0 }))
		client.gear[16] = { id = 25, q = 1 }
		assert.is_true(rt:Done(s, { 20, 25, 16, SRC, 0 }))
	end)

	it("arrival at a goal is checked on a timer outside a fight", function()
		local ns = login({ steps = { { id = "s1", { 5, 1411, 100, 200, 10, SRC, 0 } }, { id = "s2", acc(B) } } })
		client.pos = { 500, 500, 1 }
		wow.advance(1.1)
		assert.are.equal("s1", cur(ns))
		client.pos = { 102, 201, 1 }
		wow.world.combat = true
		wow.advance(3)
		assert.are.equal("s1", cur(ns)) -- counterpart: not in a fight
		wow.world.combat = false
		wow.advance(1.1)
		assert.are.equal("s2", cur(ns))
	end)

	it("landing ends the flight of the step", function()
		local ns = login({ steps = { { id = "s1", { 33, 23, SRC, 0 } }, { id = "s2", acc(B) } } })
		assert.are.equal("s1", cur(ns))
		wow.world.onTaxi = true
		wow.fire("PLAYER_CONTROL_LOST")
		wow.advance(1.5)
		wow.world.onTaxi = false
		wow.fire("PLAYER_CONTROL_GAINED")
		assert.are.equal("s2", cur(ns))
	end)

	it("the dungeon question is answered through the route module", function()
		local steps = { { id = "s1", when = { { 16, 5002 } }, acc(A) }, { id = "s2", acc(B) } }
		local ns = login({ steps = steps })
		local c = ns.Route.Current()
		assert.are.equal("dungeon", c.question and c.question.kind)
		assert.is_true(ns.Route.AnswerDungeon(true))
		assert.are.equal("s1", cur(ns))
		assert.is_nil(ns.Route.Current().question)
		ns = login({ steps = steps })
		assert.is_true(ns.Route.AnswerDungeon(false))
		assert.are.equal("s2", cur(ns))
	end)

	it("the automation takes the quests of the current part; functions of format 1 give nothing", function()
		local steps = { { id = "s1", acc(A) }, { id = "s2", acc(B) }, { id = "s3", tin(B) }, { id = "s4", tin(C) } }
		local ns = login({ steps = steps })
		local R = ns.Route
		local dq = R.DialogQuests()
		assert.is_true(dq.accept[A])
		assert.is_true(dq.accept[B])
		assert.is_nil(dq.turnin[B]) -- B is not in the log: its turn-in falls away
		assert.is_true(dq.turnin[C]) -- the route never accepts C: its turn-in stays (case 7)
		assert.is_true(R.Quests()[C])
		assert.are.same({}, R.Earlier())
		assert.is_nil(R.ChainState(A))
		assert.is_nil(R.Pending())
		assert.is_nil(R.Offer())
		assert.is_false(R.Offers("c", 1, { [A] = true }))
		wow.fire("QUEST_REMOVED", A, false)
		wow.advance(1.5)
		assert.are.same({}, wow.errors)
	end)
end)
