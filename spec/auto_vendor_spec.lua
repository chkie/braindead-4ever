-- SPDX-License-Identifier: GPL-3.0-or-later
-- Automation of the merchant (UI/Auto.lua, switch `autoVendor`, off by default): when the player opens the
-- merchant of a merchant step of the current part of the route, the addon sells Blizzard's junk and repairs;
-- without enough money it repairs once the money of the sale arrives. Another merchant, a merchant step further
-- ahead, Shift, a fight or the switch off leave the merchant as it is. A route in format 2 of our own with
-- invented IDs.
local wow = require("spec.helpers.wow")
local S = require("spec.helpers.uisession")

local A, B = 900001, 900002
local SRC = 32
local MAP = 1429
local SMITH, OTHER = 2848, 2849

local function acc(q)
	return { 1, q, SRC, 0 }
end
local function vendor(npc)
	return { 16, npc or 0, SRC, 0 }
end
local function target(npc)
	return { 24, npc, SRC, 0 }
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

local function guid(npc)
	return ("Creature-0-1465-0-2105-%d-0000ABC123"):format(npc)
end

-- An Orc Warrior on the given steps, talking to the merchant `npc` (default SMITH) with 3 junk items, a repair
-- bill of 500 copper and 1000 copper. opts: autoVendor (default true), npc, money, cost, before(world).
local function login(steps, opts)
	opts = opts or {}
	local d = data(steps)
	local ui = {}
	if opts.autoVendor ~= false then
		ui.autoVendor = true
	end
	local ns = S.login({
		saved = { ui = ui },
		before = function(W)
			W.player.faction = { "Horde", "" }
			W.player.race = { "-", "-", 2 }
			W.player.class = { "-", "-", 1 }
			W.titles[A], W.titles[B] = "Alpha", "Bravo"
			W.npc = { guid = guid(opts.npc or SMITH), name = "Smith" }
			local M = { junk = 3, money = opts.money or 1000, cost = opts.cost or 500, calls = {} }
			W.merchant = M
			_G.C_MerchantFrame = {
				IsSellAllJunkEnabled = function()
					return true
				end,
				GetNumJunkItems = function()
					return M.junk
				end,
				SellAllJunkItems = function()
					M.calls[#M.calls + 1] = "sell"
				end,
			}
			_G.CanMerchantRepair = function()
				return true
			end
			_G.GetRepairAllCost = function()
				return M.cost, M.cost > 0
			end
			_G.RepairAllItems = function(guild)
				M.calls[#M.calls + 1] = guild and "repair-guild" or "repair"
			end
			_G.GetMoney = function()
				return M.money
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

local function step(id, opts, ...)
	local s = { id = id, ... }
	for k, v in pairs(opts or {}) do
		s[k] = v
	end
	return s
end

local function open()
	wow.fire("MERCHANT_SHOW")
end

describe("Automation: the merchant of the route", function()
	after_each(function()
		-- the test world does not know these functions: no other spec may see them
		_G.C_MerchantFrame, _G.CanMerchantRepair, _G.GetRepairAllCost, _G.RepairAllItems, _G.GetMoney =
			nil, nil, nil, nil, nil
	end)

	it("sells the junk and repairs at the merchant of the current step", function()
		local ns, W = login({ step("s1", nil, vendor(), target(SMITH), acc(A)), step("s2", nil, acc(B)) })
		assert.are.equal("s1", ns.Route.Current().id)
		open()
		assert.are.same({ "sell", "repair" }, W.merchant.calls)
		assert.are.same({}, wow.errors)
	end)

	it("takes the NPC of the vendor element before the target, and any merchant without either", function()
		local _, W = login({ step("s1", nil, vendor(OTHER), target(SMITH), acc(A)), step("s2", nil, acc(B)) })
		open()
		assert.are.same({}, W.merchant.calls)
		local _, W2 = login({ step("s1", nil, vendor(), acc(A)), step("s2", nil, acc(B)) }, { npc = OTHER })
		open()
		assert.are.same({ "sell", "repair" }, W2.merchant.calls)
	end)

	it("repairs once the money of the sale arrives, once per visit", function()
		local _, W = login({ step("s1", nil, vendor(), target(SMITH), acc(A)) }, { money = 200 })
		open()
		assert.are.same({ "sell" }, W.merchant.calls)
		W.merchant.money = 600
		wow.fire("PLAYER_MONEY")
		assert.are.same({ "sell", "repair" }, W.merchant.calls)
		wow.fire("PLAYER_MONEY")
		assert.are.same({ "sell", "repair" }, W.merchant.calls)
		wow.fire("MERCHANT_CLOSED")
		W.merchant.money = 2000
		wow.fire("PLAYER_MONEY")
		assert.are.same({ "sell", "repair" }, W.merchant.calls)
	end)

	it("counter case: another merchant and a merchant step further ahead leave the merchant alone", function()
		local _, W = login({ step("s1", nil, vendor(), target(SMITH), acc(A)) }, { npc = OTHER })
		open()
		assert.are.same({}, W.merchant.calls)
		local ns2, W2 = login({ step("s1", nil, acc(A)), step("s2", nil, vendor(), target(SMITH), acc(B)) })
		assert.are.equal("s1", ns2.Route.Current().id)
		open()
		assert.are.same({}, W2.merchant.calls)
	end)

	it("counter case: Shift, a fight and the switch off leave the merchant alone", function()
		local steps = { step("s1", nil, vendor(), target(SMITH), acc(A)) }
		local _, W = login(steps)
		W.shift = true
		open()
		W.shift = false
		assert.are.same({}, W.merchant.calls)
		local _, W2 = login(steps)
		W2.combat = true
		open()
		assert.are.same({}, W2.merchant.calls)
		local _, W3 = login(steps, { autoVendor = false })
		open()
		assert.are.same({}, W3.merchant.calls)
	end)

	it("acts when the merchant step becomes current or a fight ends while the merchant is open", function()
		-- report of 23.12.2026: the decision ran only when the window opened
		local ns, W = login({ step("s1", nil, acc(A)), step("s2", nil, vendor(), target(SMITH), acc(B)) })
		open()
		assert.are.same({}, W.merchant.calls)
		assert.is_true(ns.Route.Skip(ns.Route.Current().key))
		assert.are.same({ "sell", "repair" }, W.merchant.calls)
		S.combat(true)
		S.combat(false)
		assert.are.same({ "sell", "repair" }, W.merchant.calls) -- acted once in this visit
		local _, W2 = login({ step("s1", nil, vendor(), target(SMITH), acc(A)) })
		S.combat(true)
		open()
		assert.are.same({}, W2.merchant.calls)
		S.combat(false)
		assert.are.same({ "sell", "repair" }, W2.merchant.calls)
		assert.are.same({}, wow.blocked)
		-- counter case: a closed merchant is not looked at again
		local ns3, W3 = login({ step("s1", nil, acc(A)), step("s2", nil, vendor(), target(SMITH), acc(B)) })
		open()
		wow.fire("MERCHANT_CLOSED")
		ns3.Route.Skip(ns3.Route.Current().key)
		assert.are.same({}, W3.merchant.calls)
	end)

	it("is off by default", function()
		local ns = S.login({})
		assert.is_false(ns.UI.Get("autoVendor"))
		assert.is_false(ns.UI.Get("autoHome"))
	end)
end)
