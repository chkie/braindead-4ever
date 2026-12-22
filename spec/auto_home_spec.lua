-- SPDX-License-Identifier: GPL-3.0-or-later
-- Automation of the hearthstone (UI/Auto.lua, switch `autoHome`, off by default): at the innkeeper (`target`)
-- of the open hearthstone step the addon chooses the one gossip line with Blizzard's innkeeper symbol, after the
-- quest lines of the quest automation, and confirms CONFIRM_BINDER as Blizzard's dialog does when the dialog
-- names the step's area. Another innkeeper, another area, a hearthstone already set, a step further ahead, two
-- such lines, Shift, a fight or the switch off leave the dialog as it is. A route in format 2 of our own with
-- invented quest IDs; area 380 and innkeeper 3934 as in h-v1-s12-1413 s29.
local wow = require("spec.helpers.wow")
local S = require("spec.helpers.uisession")

local A, B = 900001, 900002
local SRC = 32
local MAP = 1429
local INNKEEPER, OTHER = 3934, 3935
local AREA, AREA_NAME = 380, "The Crossroads"
local BINDER_ICON, VENDOR_ICON = 132052, 132060

local function acc(q)
	return { 1, q, SRC, 0 }
end
local function sethome(area)
	return { 8, SRC, 0, area = area }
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

-- An Orc Warrior on the given steps, talking to the innkeeper `npc` (default INNKEEPER), whose gossip shows the
-- hearthstone line and the merchant line. opts: autoHome (default true), auto (quest automation), npc, options,
-- offers, before(world).
local function login(steps, opts)
	opts = opts or {}
	local d = data(steps)
	local ui = { auto = opts.auto == true }
	if opts.autoHome ~= false then
		ui.autoHome = true
	end
	local ns = S.login({
		saved = { ui = ui },
		before = function(W)
			W.player.faction = { "Horde", "" }
			W.player.race = { "-", "-", 2 }
			W.player.class = { "-", "-", 1 }
			W.titles[A], W.titles[B] = "Alpha", "Bravo"
			W.npc =
				{ guid = ("Creature-0-1465-0-2105-%d-0000ABC123"):format(opts.npc or INNKEEPER), name = "Innkeeper" }
			W.offers = opts.offers or {}
			local H = {
				options = opts.options or {
					{ gossipOptionID = 1, name = "Home", icon = BINDER_ICON, orderIndex = 0 },
					{ gossipOptionID = 2, name = "Goods", icon = VENDOR_ICON, orderIndex = 1 },
				},
				chosen = {},
				confirmed = {},
				bind = "Razor Hill",
			}
			W.home = H
			C_GossipInfo.GetOptions = function()
				return H.options
			end
			C_GossipInfo.SelectOptionByIndex = function(i)
				H.chosen[#H.chosen + 1] = i
			end
			_G.GetFileIDFromPath = function(path)
				return path == "Interface\\GossipFrame\\BinderGossipIcon" and BINDER_ICON or 0
			end
			C_Map.GetAreaInfo = function(area)
				return area == AREA and AREA_NAME or nil
			end
			_G.GetBindLocation = function()
				return H.bind
			end
			Enum.PlayerInteractionType = { Binder = 20 }
			_G.C_PlayerInteractionManager = {
				ConfirmationInteraction = function(t)
					H.confirmed[#H.confirmed + 1] = "confirm:" .. tostring(t)
				end,
				ClearInteraction = function(t)
					H.confirmed[#H.confirmed + 1] = "clear:" .. tostring(t)
				end,
			}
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

local HOME_STEPS = { step("s29", nil, sethome(AREA), target(INNKEEPER)), step("s30", nil, acc(B)) }

describe("Automation: the hearthstone of the route", function()
	after_each(function()
		-- the test world does not know these functions: no other spec may see them
		_G.GetFileIDFromPath, _G.GetBindLocation, _G.C_PlayerInteractionManager = nil, nil, nil
	end)

	it("chooses the hearthstone line at the step's innkeeper and confirms the step's area", function()
		local ns, W = login(HOME_STEPS)
		assert.are.equal("s29", ns.Route.Current().id)
		wow.fire("GOSSIP_SHOW")
		assert.are.same({ 0 }, W.home.chosen)
		wow.fire("GOSSIP_CLOSED")
		wow.fire("CONFIRM_BINDER", AREA_NAME)
		assert.are.same({ "confirm:20", "clear:20" }, W.home.confirmed)
		assert.are.same({}, wow.errors)
	end)

	it("takes the quest of the quest automation at the same NPC first", function()
		local _, W = login(HOME_STEPS, { auto = true, offers = { B } })
		wow.fire("GOSSIP_SHOW")
		assert.are.same({}, W.home.chosen)
		assert.are.same({ "C_GossipInfo.SelectAvailableQuest", B }, W.dialog.calls[1])
		W.offers = {}
		wow.fire("GOSSIP_SHOW")
		assert.are.same({ 0 }, W.home.chosen)
	end)

	it("counter case: another innkeeper, two such lines or no such line choose nothing", function()
		local _, W = login(HOME_STEPS, { npc = OTHER })
		wow.fire("GOSSIP_SHOW")
		assert.are.same({}, W.home.chosen)
		local _, W2 = login(HOME_STEPS, {
			options = {
				{ gossipOptionID = 1, name = "Home", icon = BINDER_ICON, orderIndex = 0 },
				{ gossipOptionID = 3, name = "Home too", icon = BINDER_ICON, orderIndex = 1 },
			},
		})
		wow.fire("GOSSIP_SHOW")
		assert.are.same({}, W2.home.chosen)
		local _, W3 = login(
			HOME_STEPS,
			{ options = { { gossipOptionID = 2, name = "Goods", icon = VENDOR_ICON, orderIndex = 0 } } }
		)
		wow.fire("GOSSIP_SHOW")
		assert.are.same({}, W3.home.chosen)
	end)

	it("counter case: another area in the dialog is never confirmed", function()
		local _, W = login(HOME_STEPS)
		wow.fire("CONFIRM_BINDER", "Razor Hill")
		assert.are.same({}, W.home.confirmed)
	end)

	it("counter case: a hearthstone already set and a step further ahead do nothing", function()
		local _, W = login(HOME_STEPS, {
			before = function(w)
				w.home.bind = AREA_NAME
			end,
		})
		wow.fire("GOSSIP_SHOW")
		wow.fire("CONFIRM_BINDER", AREA_NAME)
		assert.are.same({}, W.home.chosen)
		assert.are.same({}, W.home.confirmed)
		local _, W2 = login({ step("s1", nil, acc(A)), step("s29", nil, sethome(AREA), target(INNKEEPER)) })
		wow.fire("GOSSIP_SHOW")
		wow.fire("CONFIRM_BINDER", AREA_NAME)
		assert.are.same({}, W2.home.chosen)
		assert.are.same({}, W2.home.confirmed)
	end)

	it("counter case: Shift, a fight and the switch off do nothing", function()
		local _, W = login(HOME_STEPS)
		W.shift = true
		wow.fire("GOSSIP_SHOW")
		wow.fire("CONFIRM_BINDER", AREA_NAME)
		W.shift = false
		assert.are.same({}, W.home.chosen)
		assert.are.same({}, W.home.confirmed)
		local _, W2 = login(HOME_STEPS)
		W2.combat = true
		wow.fire("GOSSIP_SHOW")
		wow.fire("CONFIRM_BINDER", AREA_NAME)
		assert.are.same({}, W2.home.chosen)
		assert.are.same({}, W2.home.confirmed)
		local _, W3 = login(HOME_STEPS, { autoHome = false })
		wow.fire("GOSSIP_SHOW")
		wow.fire("CONFIRM_BINDER", AREA_NAME)
		assert.are.same({}, W3.home.chosen)
		assert.are.same({}, W3.home.confirmed)
	end)
end)
