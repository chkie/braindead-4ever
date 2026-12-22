-- SPDX-License-Identifier: GPL-3.0-or-later
-- Legacy points (UI/Legacy.lua, docs/ROUTE-RUNTIME.md §Legacy points): while points are free the step window
-- names the legacy talent to buy next, in this order: from 6 points Talented, before it Well Rested until
-- Talented can be bought; from 14 points Wanderlust to 4, Guidebook 3 and Frequent Flier; Wanderlust 5; Faster
-- Than Death. The first talent of the order that is not reached yet and that the client says can be bought.
-- A stand-in client with the three trees: a node of the adventure tree behind the gate of 5 or 10 spent points
-- can be bought from then on, Talented also needs `wrNeed` ranks of Well Rested, Frequent Flier one rank of
-- Guidebook. Spell IDs and names are invented.
local wow = require("spec.helpers.wow")
local S = require("spec.helpers.uisession")

local A = 900001
local SRC = 32
local PROF, ADV, PROG = 1187, 1188, 1189
local CONFIG = { [PROF] = 71, [ADV] = 72, [PROG] = 73 }
local NAMES = {
	[110296] = "Wanderlust",
	[110301] = "Well Rested",
	[110298] = "Talented",
	[110304] = "Guidebook",
	[110300] = "Frequent Flier",
	[110303] = "Field Medic",
	[110315] = "Faster Than Death",
	[110320] = "Haggle",
}
local NODES = {
	[PROF] = { [110320] = { max = 1, gate = 5 } },
	[ADV] = {
		[110296] = { max = 5, gate = 0 },
		[110301] = { max = 5, gate = 0 },
		[110298] = { max = 1, gate = 5, edge = 110301 },
		[110304] = { max = 3, gate = 5 },
		[110303] = { max = 2, gate = 5 },
		[110300] = { max = 1, gate = 10, edge = 110304 },
	},
	[PROG] = { [110315] = { max = 2, gate = 0 } },
}

-- t = { free, ranks = { [node] = n }, wrNeed, noName, noConfig, never }
local function Traits(t)
	t.ranks = t.ranks or {}
	local function treeOf(node)
		for tree, nodes in pairs(NODES) do
			if nodes[node] then
				return tree
			end
		end
	end
	local function spentIn(tree)
		local n = 0
		for node in pairs(NODES[tree]) do
			n = n + (t.ranks[node] or 0)
		end
		return n
	end
	local function canBuy(tree, node)
		local d = NODES[tree][node]
		local rank = t.ranks[node] or 0
		if t.never or rank >= d.max or spentIn(tree) < d.gate then
			return false
		end
		if d.edge then
			local need = d.edge == 110301 and (t.wrNeed or 1) or 1
			return (t.ranks[d.edge] or 0) >= need
		end
		return true
	end
	t.buy = function(node)
		t.ranks[node] = (t.ranks[node] or 0) + 1
		t.free = t.free - 1
	end
	_G.Constants = {
		LegacyConsts = {
			LEGACY_POINTS_TRAIT_CURRENCY_ID = 4225,
			LEGACY_TREE_PROFESSIONS_ID = PROF,
			LEGACY_TREE_ADVENTURE_ID = ADV,
			LEGACY_TREE_PROGRESSION_ID = PROG,
		},
	}
	_G.C_Traits = {
		GetConfigIDByTreeID = function(tree)
			return not t.noConfig and CONFIG[tree] or nil
		end,
		GetTreeNodes = function(tree)
			local list = {}
			for node in pairs(NODES[tree] or {}) do
				list[#list + 1] = node
			end
			return list
		end,
		GetNodeInfo = function(config, node)
			local tree = treeOf(node)
			if not tree or CONFIG[tree] ~= config then
				return nil
			end
			local rank = t.ranks[node] or 0
			return {
				ID = node,
				currentRank = rank,
				ranksPurchased = rank,
				maxRanks = NODES[tree][node].max,
				canPurchaseRank = canBuy(tree, node), -- like the client, without the currency
				entryIDs = { node * 10 },
			}
		end,
		GetTreeCurrencyInfo = function(config, tree)
			if config ~= CONFIG[tree] then
				return {}
			end
			return { { traitCurrencyID = 4225, quantity = t.free, maxQuantity = 16, spent = 0 } }
		end,
		GetEntryInfo = function(_, entry)
			return { definitionID = entry + 1, maxRanks = 1, isAvailable = true }
		end,
		GetDefinitionInfo = function(def)
			return { spellID = def }
		end,
	}
	_G.C_Spell = {
		GetSpellName = function(spell)
			return not t.noName and NAMES[(spell - 1) / 10] or nil
		end,
	}
	return t
end

local function login(t)
	local ns = S.login({
		before = function(W)
			W.player.faction = { "Horde", "" }
			W.player.race = { "-", "-", 2 }
			W.player.class = { "-", "-", 1 }
			W.titles[A] = "Alpha"
			Traits(t)
		end,
		loaded = function(n)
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
				maps = {},
				texts = {},
			}
			n.RouteData.Horde = function()
				return d
			end
		end,
	})
	return ns
end

-- Buys what the line names until it names nothing; the names in order.
local function run(ns, t)
	local out = {}
	for _ = 1, 20 do
		local n = ns.Legacy.Next()
		if not n then
			break
		end
		out[#out + 1] = n.name
		for node, name in pairs(NAMES) do
			if name == n.name then
				t.buy(node)
			end
		end
		ns.Legacy.Reset()
	end
	return out
end

local function rep(name, n)
	local out = {}
	for i = 1, n do
		out[i] = name
	end
	return out
end

local function cat(...)
	local out = {}
	for _, list in ipairs({ ... }) do
		for _, v in ipairs(list) do
			out[#out + 1] = v
		end
	end
	return out
end

local function shown(f)
	return rawget(f, "shown") == true
end

describe("Legacy points", function()
	it("with 3 points: Wanderlust only", function()
		local t = { free = 3 }
		local ns = login(t)
		assert.is_true(ns.Modules.IsActive("legacy"))
		assert.are.same(rep("Wanderlust", 3), run(ns, t))
		assert.are.same({}, wow.errors)
	end)

	it("with 8 points: Well Rested until Talented can be bought, Talented, then Wanderlust", function()
		local t = { free = 8 }
		local ns = login(t)
		assert.are.same(cat(rep("Well Rested", 5), { "Talented" }, rep("Wanderlust", 2)), run(ns, t))
	end)

	it("with 14 points: Guidebook and Frequent Flier after the fourth rank of Wanderlust", function()
		local t = { free = 14 }
		local ns = login(t)
		assert.are.same(
			cat(rep("Well Rested", 5), { "Talented" }, rep("Wanderlust", 4), rep("Guidebook", 3), { "Frequent Flier" }),
			run(ns, t)
		)
	end)

	it("with 16 points: the fifth rank of Wanderlust, then Faster Than Death", function()
		local t = { free = 16 }
		local ns = login(t)
		local got = run(ns, t)
		assert.are.same({ "Wanderlust", "Faster Than Death" }, { got[15], got[16] })
		assert.are.equal(16, #got)
	end)

	it("counts spent points of every tree: Well Rested only as far as Talented needs it", function()
		-- 4 ranks of Wanderlust and Haggle bought, 2 free: N = 7
		local t = { free = 2, ranks = { [110296] = 4 } }
		local ns = login(t)
		assert.are.same({ "Well Rested", "Talented" }, run(ns, t))
		-- one point more: after Talented no further Well Rested
		t = { free = 3, ranks = { [110296] = 4 } }
		ns = login(t)
		assert.are.same({ "Well Rested", "Talented", "Wanderlust" }, run(ns, t))
		-- the same with a Haggle rank elsewhere: N reaches 6 only with it
		t = { free = 1, ranks = { [110296] = 4, [110320] = 1 } }
		ns = login(t)
		assert.are.same({ "Well Rested" }, run(ns, t))
	end)

	it("counter case: below 14 points no Guidebook, even when it can be bought", function()
		local t = { free = 13 }
		local ns = login(t)
		local got = run(ns, t)
		for _, name in ipairs(got) do
			assert.are_not.equal("Guidebook", name)
		end
		assert.are.same(
			cat(rep("Well Rested", 5), { "Talented" }, rep("Wanderlust", 5), rep("Faster Than Death", 2)),
			got
		)
	end)

	it("shows the line in the step window and follows the client's events", function()
		local t = { free = 2 }
		local ns = login(t)
		local W = ns.StepFrame.frame
		assert.are.equal(ns.L.LEGACY_NEXT:format("Wanderlust", 2), W.legacy.text)
		assert.is_true(shown(W.legacy))
		t.buy(110296)
		t.buy(110296)
		wow.fire("TRAIT_TREE_CURRENCY_INFO_UPDATED", ADV)
		assert.is_false(shown(W.legacy))
		t.free = 1
		wow.fire("TRAIT_CONFIG_UPDATED", 72)
		assert.are.equal(ns.L.LEGACY_NEXT:format("Wanderlust", 1), W.legacy.text)
		assert.are.same({}, wow.errors)
	end)

	it(
		"counter case: no line without free points, without a config, without a name or when nothing can be bought",
		function()
			for _, t in ipairs({
				{ free = 0 },
				{ free = 3, noConfig = true },
				{ free = 3, noName = true },
				{ free = 3, never = true },
			}) do
				local ns = login(t)
				assert.is_nil(ns.Legacy.Next())
				assert.is_false(shown(ns.StepFrame.frame.legacy))
				assert.are.same({}, wow.errors)
			end
		end
	)

	it("counter case: without the legacy functions the window has no line", function()
		local ns = S.login({
			before = function()
				_G.C_Traits = nil
			end,
		})
		assert.is_nil(ns.Legacy.Next())
		assert.is_false(shown(ns.StepFrame.frame.legacy))
		assert.are.same({}, wow.errors)
	end)
end)
