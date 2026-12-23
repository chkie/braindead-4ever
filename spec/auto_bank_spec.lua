-- SPDX-License-Identifier: GPL-3.0-or-later
-- Automation of the bank (UI/Auto.lua, switch `autoBank`, off by default): when the player opens the bank while a
-- bank step is current, the addon moves exactly the step's items, from the bags into the character bank or back,
-- one stack per tick, and says in one chat line what moved. Without room for all stacks it moves none and says so;
-- each item once per visit. Items the step does not name, the wrong side, a bank step further ahead, Shift, a fight,
-- the switch off or a closed bank stay as they are. A route in format 2 of our own; the item IDs are the pages of
-- h-v1-09-1435 s68.
local wow = require("spec.helpers.wow")
local S = require("spec.helpers.uisession")

local A, B = 900001, 900002
local SRC = 32
local MAP = 1429
local PAGE1, PAGE2, OTHER = 2725, 2728, 4306
local TAB = 6 -- Enum.BagIndex.CharacterBankTab_1

local function acc(q)
	return { 1, q, SRC, 0 }
end
local function bankEl(what, items)
	return { 19, what, items, SRC, 0 }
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

-- containers: { [bag] = { size = n, [slot] = itemID } }; UseContainerItem moves a stack to the first free slot of
-- the other side, like the server.
local function login(steps, opts)
	opts = opts or {}
	local d = data(steps)
	local ui = {}
	if opts.autoBank ~= false then
		ui.autoBank = true
	end
	local ns = S.login({
		saved = { ui = ui },
		before = function(W)
			W.player.faction = { "Horde", "" }
			W.player.race = { "-", "-", 2 }
			W.player.class = { "-", "-", 1 }
			W.titles[A], W.titles[B] = "Alpha", "Bravo"
			W.items[PAGE1], W.items[PAGE2], W.items[OTHER] = "Page One", "Page Two", "Other"
			local C = opts.containers
				or {
					[0] = { size = 4, [1] = PAGE1, [2] = PAGE2, [3] = OTHER },
					[1] = { size = 0 },
					[2] = { size = 0 },
					[3] = { size = 0 },
					[4] = { size = 0 },
					[TAB] = { size = 4 },
				}
			for _, bag in ipairs({ 0, 1, 2, 3, 4, TAB }) do
				C[bag] = C[bag] or { size = 0 }
			end
			local K = { c = C, uses = {} }
			W.bank = K
			local function free(bag)
				local n = 0
				for slot = 1, C[bag].size do
					if not C[bag][slot] then
						n = n + 1
					end
				end
				return n
			end
			local function place(bags, item)
				for _, bag in ipairs(bags) do
					for slot = 1, C[bag].size do
						if not C[bag][slot] then
							C[bag][slot] = item
							return true
						end
					end
				end
			end
			_G.C_Bank = {
				FetchPurchasedBankTabData = function(bankType)
					return bankType == 0 and { { ID = TAB, bankType = 0, name = "Tab" } } or {}
				end,
			}
			_G.C_Container = {
				GetContainerNumSlots = function(bag)
					return C[bag] and C[bag].size or 0
				end,
				GetContainerItemInfo = function(bag, slot)
					local item = C[bag] and C[bag][slot]
					return item and { itemID = item, stackCount = 1 } or nil
				end,
				GetContainerNumFreeSlots = function(bag)
					return C[bag] and free(bag) or 0, 0
				end,
				UseContainerItem = function(bag, slot, _, bankType)
					K.uses[#K.uses + 1] = { bag, slot, bankType }
					local item = C[bag][slot]
					local to = bag == TAB and { 0, 1, 2, 3, 4 } or { TAB }
					if item and place(to, item) then
						C[bag][slot] = nil
					end
				end,
			}
			Enum.BankType = { Character = 0, Guild = 1, Account = 2 }
			wow.knownEvents.BAG_UPDATE_DELAYED = true -- ContainerDocumentation, Forever
			C_Item.GetItemCount = function(item)
				local n = 0
				for _, bag in ipairs({ 0, 1, 2, 3, 4 }) do
					for slot = 1, C[bag].size do
						if C[bag][slot] == item then
							n = n + 1
						end
					end
				end
				return n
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

local function visit()
	wow.fire("BANKFRAME_OPENED")
	wow.advance(2)
	wow.fire("BAG_UPDATE_DELAYED") -- the client's answer to the moves
	wow.advance(1)
end

local function holds(W, bag)
	local out = {}
	for slot = 1, W.bank.c[bag].size do
		out[#out + 1] = W.bank.c[bag][slot] or 0
	end
	return out
end

local PUT = { step("s68", nil, bankEl(2, { PAGE1, PAGE2 })), step("s69", nil, acc(B)) }

describe("Automation: the bank step of the route", function()
	after_each(function()
		-- the test world does not know these functions: no other spec may see them
		_G.C_Bank, _G.C_Container = nil, nil
	end)

	it("stores exactly the step's items and says so in one line", function()
		local ns, W = login(PUT)
		assert.are.equal("s68", ns.Route.Current().id)
		visit()
		assert.are.same({ PAGE1, PAGE2, 0, 0 }, holds(W, TAB))
		assert.are.same({ 0, 0, OTHER, 0 }, holds(W, 0))
		assert.are.same({ { 0, 1, 0 }, { 0, 2, 0 } }, W.bank.uses) -- into the character bank
		assert.matches("stored in the bank: Page One, Page Two", wow.output(), 1, true)
		assert.are.equal("s69", ns.Route.Current().id)
		assert.are.same({}, wow.errors)
	end)

	it("takes the step's items from the bank and names what is not there", function()
		local _, W = login({ step("s87", nil, bankEl(1, { PAGE1, PAGE2 })), step("s88", nil, acc(B)) }, {
			containers = { [0] = { size = 4, [1] = OTHER }, [TAB] = { size = 4, [2] = PAGE1, [3] = OTHER } },
		})
		visit()
		assert.are.same({ OTHER, PAGE1, 0, 0 }, holds(W, 0))
		assert.are.same({ 0, 0, OTHER, 0 }, holds(W, TAB)) -- the other item stays in the bank
		assert.matches("taken from the bank: Page One", wow.output(), 1, true)
		assert.matches("not in the bank: Page Two", wow.output(), 1, true)
	end)

	it("stores only from the bags and takes only from the bank", function()
		local _, W = login({ step("s68", nil, bankEl(2, { PAGE1 })), step("s69", nil, acc(B)) }, {
			containers = { [0] = { size = 4, [1] = PAGE1 }, [TAB] = { size = 4, [1] = PAGE1 } },
		})
		visit()
		assert.are.same({ { 0, 1, 0 } }, W.bank.uses)
		local _, W2 = login({ step("s87", nil, bankEl(1, { PAGE1, PAGE2 })), step("s88", nil, acc(B)) }, {
			containers = { [0] = { size = 4, [1] = PAGE1 }, [TAB] = { size = 4, [1] = PAGE2 } },
		})
		visit()
		assert.are.same({ { TAB, 1 } }, W2.bank.uses)
	end)

	it("counter case: without room for all stacks it moves none", function()
		local _, W = login(PUT, {
			containers = { [0] = { size = 4, [1] = PAGE1, [2] = PAGE2 }, [TAB] = { size = 1 } },
		})
		visit()
		assert.are.same({}, W.bank.uses)
		assert.matches("nothing moved: Page One, Page Two", wow.output(), 1, true)
	end)

	it("an item without room stays open in the visit, moves once there is room and is named once", function()
		-- A5 (report of 23.12.2026): only moved items and items surely not there count as handled
		local _, W = login({ step("s68", nil, bankEl(2, { PAGE1 })), step("s69", nil, acc(B)) }, {
			containers = { [0] = { size = 4, [1] = PAGE1 }, [TAB] = { size = 1, [1] = OTHER } },
		})
		visit()
		assert.are.same({}, W.bank.uses)
		wow.fire("BAG_UPDATE_DELAYED") -- the player sorts the bank, still no room
		wow.advance(1)
		local _, named = wow.output():gsub("nothing moved: Page One", "")
		assert.are.equal(1, named)
		W.bank.c[TAB][1] = nil -- room now
		wow.fire("BAG_UPDATE_DELAYED")
		wow.advance(1)
		assert.are.same({ { 0, 1, 0 } }, W.bank.uses)
		wow.fire("BAG_UPDATE_DELAYED")
		wow.advance(1)
		assert.are.same({ { 0, 1, 0 } }, W.bank.uses) -- moved once in this visit
	end)

	it("marks nothing while the client has not loaded the bank (no tab, no slot)", function()
		-- A5 (report of 23.12.2026): an empty tab list or a bank of 0 slots made every item count as handled
		local function unloaded(w)
			local api = _G.C_Bank
			local fetch = api.FetchPurchasedBankTabData
			w.bank.loaded = false
			api.FetchPurchasedBankTabData = function(t)
				return w.bank.loaded and fetch(t) or {}
			end
		end
		local _, W = login(PUT, { before = unloaded })
		visit()
		assert.are.same({}, W.bank.uses)
		assert.is_nil(wow.output():find("nothing moved", 1, true))
		W.bank.loaded = true -- the bank data arrives with the client's bag update
		wow.fire("BAG_UPDATE_DELAYED")
		wow.advance(2)
		assert.are.same({ { 0, 1, 0 }, { 0, 2, 0 } }, W.bank.uses)
		local _, W2 = login({ step("s87", nil, bankEl(1, { PAGE1 })), step("s88", nil, acc(B)) }, {
			containers = { [0] = { size = 4 }, [TAB] = { size = 0 } },
		})
		visit()
		assert.is_nil(wow.output():find("not in the bank", 1, true)) -- not loaded is not missing
		W2.bank.c[TAB] = { size = 4, [1] = PAGE1 }
		wow.fire("BAG_UPDATE_DELAYED")
		wow.advance(2)
		assert.are.same({ { TAB, 1 } }, W2.bank.uses)
	end)

	it("plans again when a fight ends or the bank step becomes current while the bank is open", function()
		local _, W = login(PUT)
		S.combat(true)
		visit()
		assert.are.same({}, W.bank.uses)
		S.combat(false)
		wow.advance(1)
		assert.are.same({ { 0, 1, 0 }, { 0, 2, 0 } }, W.bank.uses)
		local ns2, W2 = login({ step("s1", nil, acc(A)), PUT[1], PUT[2] })
		wow.fire("BANKFRAME_OPENED")
		wow.advance(1)
		assert.are.same({}, W2.bank.uses)
		assert.is_true(ns2.Route.Skip(ns2.Route.Current().key))
		wow.advance(1)
		assert.are.same({ { 0, 1, 0 }, { 0, 2, 0 } }, W2.bank.uses)
	end)

	it("counter case: a bank step further ahead, Shift, a fight and the switch off move nothing", function()
		local _, W = login({ step("s1", nil, acc(A)), step("s68", nil, bankEl(2, { PAGE1, PAGE2 })) })
		visit()
		assert.are.same({}, W.bank.uses)
		local _, W2 = login(PUT)
		W2.shift = true
		visit()
		W2.shift = false
		assert.are.same({}, W2.bank.uses)
		local _, W3 = login(PUT)
		W3.combat = true
		visit()
		assert.are.same({}, W3.bank.uses)
		local _, W4 = login(PUT, { autoBank = false })
		visit()
		assert.are.same({}, W4.bank.uses)
	end)

	it("goes on to the next bank step in the same visit (store, then take)", function()
		local ns, W = login({
			step("s1", nil, bankEl(2, { PAGE1 })),
			step("s2", nil, bankEl(1, { OTHER })),
			step("s3", nil, acc(B)),
		}, { containers = { [0] = { size = 4, [1] = PAGE1 }, [TAB] = { size = 4, [1] = OTHER } } })
		visit()
		assert.are.same({ { 0, 1, 0 }, { TAB, 1 } }, W.bank.uses)
		wow.fire("BAG_UPDATE_DELAYED") -- after the second move
		wow.advance(1)
		assert.are.equal("s3", ns.Route.Current().id)
		assert.are.same({ { 0, 1, 0 }, { TAB, 1 } }, W.bank.uses) -- nothing more
	end)

	it("stops when the bank closes during the moves", function()
		local _, W = login(PUT)
		wow.fire("BANKFRAME_OPENED")
		wow.advance(0.35) -- the first move only
		wow.fire("BANKFRAME_CLOSED")
		wow.advance(2)
		assert.are.same({ { 0, 1, 0 } }, W.bank.uses)
		assert.matches("stored in the bank: Page One", wow.output(), 1, true)
	end)
end)
