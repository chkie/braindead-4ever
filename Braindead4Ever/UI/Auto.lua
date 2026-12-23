--[[
Braindead 4ever
Copyright (C) 2026 Braindead 4ever contributors (see Git history)

This program is free software: you can redistribute it and/or modify it under the
terms of the GNU General Public License as published by the Free Software
Foundation, either version 3 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY
WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A
PARTICULAR PURPOSE. See the GNU General Public License for more details.

Additional permission under GNU GPL version 3 section 7

If you modify this Program, or any covered work, by linking or combining it with
the Ace3 libraries (or a modified version of that library), containing parts
covered by the terms of the Ace3 license, the licensors of this Program grant you
additional permission to convey the resulting work. Corresponding Source for a
non-source form of such a combination shall include the source code for the parts
of the Ace3 libraries used as well as that of the covered work.
]]
-- SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Braindead4Ever-Ace3-Exception

-- UI/Auto.lua: module "auto", the optional automation (requirement A74, plan "Optionale Automatik").
-- Each part has its own switch, off by default (UI.DEFAULTS): quests on the main settings page, the flight,
-- the merchant and the hearthstone on the page "Automation".
-- Quests (`auto`): it acts only in dialogs the player opened himself and only on the quests the current part
-- of the route takes or hands in
-- (Route.DialogQuests: the current step and the next three open ones, without skipped quests):
--   * accept a route quest (AcceptQuest; AcknowledgeAutoAcceptQuest for a quest the server already put
--     into the log), never a quest of an item or an area (Blizzard turns those into a pop-up itself) and
--     never a PvP quest (Blizzard asks first),
--   * go on to the reward page of a route quest that can be handed in (CompleteQuest),
--   * hand it in (GetQuestReward) only with no reward choice or exactly one, never with several and never
--     when the quest costs money (Blizzard asks first),
--   * in gossip and greeting lists choose only the line of such a quest, never another gossip option.
-- Never in a fight, never during a loading screen; Shift held at any step pauses the rest of the dialog.
-- Flight (`autoFly`): when the player opens the flight map and the current step or one of
-- its companions is a flight (Route.Flights), it takes the flight to that step's flight point if the map shows
-- it as reachable; otherwise the map stays open. TakeTaxiNode with the slot of C_TaxiMap.GetAllTaxiNodes, as
-- Blizzard's flight point pins do (Blizzard_FlightMap/FM_FlightPathDataProvider.lua, Forever 1.60.1).
-- Merchant (`autoVendor`): when the player opens a merchant of a merchant step of the current part
-- (Route.Services: also the step just done by arriving at it), it sells Blizzard's junk
-- (C_MerchantFrame.SellAllJunkItems, the call behind Blizzard's "sell all junk" button, Mainline/MerchantFrame.lua)
-- and repairs (RepairAllItems as Blizzard's repair button, never from the guild bank); without enough money it
-- tries the repair once more on the next PLAYER_MONEY of the same visit. Buying stays with the player.
-- Hearthstone (`autoHome`): at the innkeeper (`target` NPC) of the open hearthstone step, after the quest lines,
-- it chooses the gossip line with Blizzard's innkeeper symbol (Interface\GossipFrame\BinderGossipIcon, the name
-- Blizzard's classic gossip frame builds from the option type, FrameXML/GossipFrame.lua 1.13.7) and on
-- CONFIRM_BINDER confirms as Blizzard's dialog does (C_PlayerInteractionManager.ConfirmationInteraction,
-- GameDialogDefs.lua, Forever 1.60.1), only when the dialog names the step's area. BIND_CHECK seconds later it
-- reads GetBindLocation: only a hearthstone set to that area ends the innkeeper interaction (ClearInteraction, as
-- Blizzard's dialog does after its accept). Ending it at once left nothing to click when the game did not take the
-- confirmation, because Blizzard's dialog hides itself once the interaction is gone (owner 23.12.2026: the window
-- closed, the hearthstone was not set); now the dialog stays for the player.
-- Bank (`autoBank`): when the player opens the bank while a bank step is current (Route.Services), it moves
-- exactly the step's items, from the bags into the character bank or from the character bank into the bags, one
-- stack every BANK_TICK seconds with C_Container.UseContainerItem as Blizzard's right click does
-- (Mainline/ContainerFrame.lua, Mainline/BankFrameTemplates.lua, Forever 1.60.1). It counts the free slots first:
-- without room for all stacks of the element it moves none and says so. Each item once per visit; one chat line
-- says what moved and one what did not.
-- While a dialog, a merchant without action, the flight map or the bank is still open, the end of a fight and a
-- step change run the decision for it again (A.Recheck); Try and the marks of the visit keep it from acting twice.
-- None of these calls needs a key press or is protected (brain chapter 11 §3.3, chapter 06 §5, §6 and §9); for
-- the bank the owner saw items move without a key press in Forever (20.12.2026), the game test confirms it.
-- The addon never closes, declines or hides a dialog: when the server ignores a call, the dialog stays as
-- it was and the player goes on with mouse or gamepad (requirement A40). Each call runs at most once per
-- quest within RETRY seconds, so repeated dialog events cannot loop. A blocked action right after an own
-- call turns the module off.
local ADDON, ns = ...
local L, UI = ns.L, ns.UI
local M, U = ns.Modules, ns.Util

local A = {
	RETRY = 10, -- seconds before the same call for the same quest may run again (chosen value)
	QUIET = 10, -- seconds without a dialog event that end a dialog (chosen value)
	FLY_DELAY = 0.2, -- seconds after TAXIMAP_OPENED (chosen value): the route has taken the map's events by then
	BINDER_ICON = "Interface\\GossipFrame\\BinderGossipIcon",
	BIND_CHECK = 1, -- seconds after the own confirmation before the bind location is read (chosen value)
	BANK_DELAY = 0.3, -- seconds after BANKFRAME_OPENED before the first move (chosen value)
	BANK_TICK = 0.2, -- seconds between two moves, so the server locks and frees each stack (chosen value)
	BAGS = { 0, 1, 2, 3, 4 }, -- Enum.BagIndex Backpack to Bag_4 (BagIndexConstants, Forever)
}
ns.Auto = A

local tried = {} -- "<call>:<questID>" -> GetTime() of the last own call
local open = { gossip = false, quest = false }
local paused = false -- Shift was held in this dialog
local last -- GetTime() of the last dialog event
local loading = false -- between LOADING_SCREEN_ENABLED and LOADING_SCREEN_DISABLED
local lastCall = -math.huge
local taxiOpen = false -- between TAXIMAP_OPENED and TAXIMAP_CLOSED
local taxiSeq = 0 -- counts map openings, so a delayed check of an earlier opening does nothing
local merchant = { open = false, act = false, repaired = false } -- the open merchant visit
local binderIcon -- fileID of Blizzard's innkeeper symbol, false when the client cannot tell
-- the open bank visit: seq counts openings, done holds the items handled in this visit (moved or surely not on the
-- side they leave), told the items already named for lack of room
local bank = { open = false, seq = 0, done = {}, told = {}, queue = {}, moved = {}, room = {}, missing = {} }
-- last reason the hearthstone automation stopped or acted, per stage (gossip line, confirmation), for /bd4 status
A.homeWhy = {}

local function EndDialog()
	open.gossip, open.quest, paused, last = false, false, false, nil
	local now = GetTime()
	for key, at in pairs(tried) do
		if now - at >= A.RETRY then
			tried[key] = nil
		end
	end
end

-- A dialog event: the dialog starts or goes on.
local function Touch(kind)
	local now = GetTime()
	if last and now - last > A.QUIET then
		EndDialog()
	end
	last = now
	open[kind] = true
	if IsShiftKeyDown() then
		paused = true
	end
end

-- The quests the automation may act on now, or nil (switch off, paused, fight, loading screen, no route).
local function Wanted()
	if UI.Get("auto") ~= true or paused or loading or InCombatLockdown() then
		return nil
	end
	return ns.Route and ns.Route.DialogQuests() or nil
end

local function Try(call, q)
	local key = call .. ":" .. q
	local now = GetTime()
	if tried[key] and now - tried[key] < A.RETRY then
		return false
	end
	tried[key] = now
	lastCall = now
	return true
end

local function NoCost()
	return (U.Num(GetQuestMoneyToGet()) or 0) <= 0
end

local function DialogQuest()
	local q = U.Num(GetQuestID())
	return q and q > 0 and q or nil
end

-- NPC ID of the dialog partner, nil when the client hides it.
local function NpcID()
	local kind, id = U.Ref("npc")
	return kind == "c" and id or nil
end

local function BinderIcon()
	if binderIcon == nil then
		binderIcon = M.Optional("GetFileIDFromPath") and U.Num(GetFileIDFromPath(A.BINDER_ICON)) or false
	end
	return binderIcon
end

-- Notes why the hearthstone stage (gossip, confirm) stopped or that it acted; returns nil for the callers.
local function HomeWhy(stage, why)
	A.homeWhy[stage] = why
end

-- The open hearthstone step, or nil and why (switch off, Shift in the dialog, fight, loading screen, none).
local function Home()
	if UI.Get("autoHome") ~= true then
		return nil, "off"
	elseif InCombatLockdown() then
		return nil, "combat"
	elseif paused then
		return nil, "pause"
	elseif loading then
		return nil, "loading"
	end
	local home = ns.Route and ns.Route.Services().home
	if not home then
		return nil, "route"
	end
	return home
end

-- Hearthstone: the one gossip line with the innkeeper symbol, at the step's innkeeper only. The symbol is the
-- one Blizzard's gossip button shows: overrideIconID before icon (GossipFrameShared.lua, Forever 1.60.1).
local function HomeLine()
	local home, why = Home()
	if not home then
		return HomeWhy("gossip", why)
	end
	local npcs = home.npcs
	if not npcs then
		return HomeWhy("gossip", "route")
	end
	local id = NpcID()
	if not (id and npcs[id]) then
		return HomeWhy("gossip", "npc")
	end
	local icon = BinderIcon()
	if not icon or not M.Optional("C_GossipInfo.GetOptions") or not M.Optional("C_GossipInfo.SelectOptionByIndex") then
		return HomeWhy("gossip", "icon")
	end
	local found
	for _, info in ipairs(C_GossipInfo.GetOptions() or {}) do
		if (U.Num(info.overrideIconID) or U.Num(info.icon)) == icon then
			if found then
				return HomeWhy("gossip", "icon") -- two such lines: the player chooses
			end
			found = info
		end
	end
	local index = found and U.Num(found.orderIndex)
	if not index then
		return HomeWhy("gossip", "icon")
	end
	if not Try("home", home.area) then
		return HomeWhy("gossip", "retry")
	end
	HomeWhy("gossip", "done")
	C_GossipInfo.SelectOptionByIndex(index) -- as Blizzard's gossip button (GossipFrameShared.lua)
end

-- The decision for an open gossip: a route quest first, then the hearthstone line.
local function GossipDecide()
	local want = Wanted()
	if want then
		for _, info in ipairs(C_GossipInfo.GetActiveQuests() or {}) do
			local q = U.Num(info.questID)
			if q and info.isComplete == true and want.turnin[q] and Try("active", q) then
				C_GossipInfo.SelectActiveQuest(q) -- Blizzard passes the questID too (GossipFrameShared.lua)
				return
			end
		end
		for _, info in ipairs(C_GossipInfo.GetAvailableQuests() or {}) do
			local q = U.Num(info.questID)
			if q and want.accept[q] and Try("available", q) then
				C_GossipInfo.SelectAvailableQuest(q)
				return
			end
		end
	end
	HomeLine()
end

function A.Gossip()
	Touch("gossip")
	GossipDecide()
end

-- CONFIRM_BINDER: confirm only the hearthstone of the open step, in its area.
function A.ConfirmBinder(areaName)
	if UI.Get("autoHome") ~= true then
		return HomeWhy("confirm", "off")
	elseif InCombatLockdown() then
		return HomeWhy("confirm", "combat")
	elseif IsShiftKeyDown() then
		return HomeWhy("confirm", "pause")
	elseif loading then
		return HomeWhy("confirm", "loading")
	end
	local home = ns.Route and ns.Route.Services().home
	if not (home and home.name) then
		return HomeWhy("confirm", "route")
	end
	if U.Str(areaName) ~= home.name then
		return HomeWhy("confirm", "area")
	end
	if not Try("bind", home.area) then
		return HomeWhy("confirm", "retry")
	end
	local binder, name = Enum.PlayerInteractionType.Binder, home.name
	HomeWhy("confirm", "wait")
	C_PlayerInteractionManager.ConfirmationInteraction(binder)
	C_Timer.After(A.BIND_CHECK, function()
		if M.Optional("GetBindLocation") and U.Str(GetBindLocation()) == name then
			HomeWhy("confirm", "done")
			C_PlayerInteractionManager.ClearInteraction(binder)
		else
			HomeWhy("confirm", "ignored") -- Blizzard's dialog stays open for the player
		end
	end)
end

-- One line for /bd4 status: the last reason of each hearthstone stage.
function A.Status()
	local function why(stage)
		local key = A.homeWhy[stage]
		return key and L["HOME_WHY_" .. key:upper()] or L.HOME_WHY_NONE
	end
	return L.STATUS_HOME:format(why("gossip"), why("confirm"))
end

-- Merchant ------------------------------------------------------------------------------------------------

-- Whether the open merchant belongs to a merchant step of the current part of the route.
local function VendorWanted()
	if UI.Get("autoVendor") ~= true or loading or IsShiftKeyDown() or InCombatLockdown() then
		return false
	end
	local v = ns.Route and ns.Route.Services().vendor
	if not v then
		return false
	end
	if v.any then
		return true
	end
	local id = NpcID()
	return id ~= nil and v.npcs[id] == true
end

local function Repair()
	if merchant.repaired or CanMerchantRepair() ~= true then
		return
	end
	local cost, canRepair = GetRepairAllCost()
	cost = U.Num(cost) or 0
	if canRepair and cost > 0 and cost <= (U.Num(GetMoney()) or 0) then
		merchant.repaired = true
		lastCall = GetTime()
		RepairAllItems() -- as Blizzard's repair button; the guild bank variant passes true
	end
end

local function MerchantDecide()
	if not VendorWanted() then
		return
	end
	merchant.act = true
	local MF = C_MerchantFrame
	if MF.IsSellAllJunkEnabled() == true and (U.Num(MF.GetNumJunkItems()) or 0) > 0 then
		lastCall = GetTime()
		MF.SellAllJunkItems()
	end
	Repair()
end

function A.Merchant()
	merchant.open, merchant.act, merchant.repaired = true, false, false
	MerchantDecide()
end

-- The money of the sale arrived: repair now if it was too little before.
function A.Money()
	if
		merchant.open
		and merchant.act
		and UI.Get("autoVendor") == true
		and not IsShiftKeyDown()
		and not InCombatLockdown()
	then
		Repair()
	end
end

-- NPC without gossip and more than one quest: two separate lists, by index (Mainline/QuestFrame.lua).
function A.Greeting()
	Touch("quest")
	local want = Wanted()
	if not want then
		return
	end
	for i = 1, U.Num(GetNumActiveQuests()) or 0 do
		local _, isComplete = GetActiveTitle(i)
		local q = U.Num(GetActiveQuestID(i))
		if q and isComplete == true and want.turnin[q] and Try("active", q) then
			-- Blizzard passes the index (Mainline/QuestFrame.lua); the pinned annotation lacks the argument
			---@diagnostic disable-next-line: redundant-parameter
			SelectActiveQuest(i)
			return
		end
	end
	for i = 1, U.Num(GetNumAvailableQuests()) or 0 do
		local q = U.Num((select(5, GetAvailableQuestInfo(i))))
		if q and want.accept[q] and Try("available", q) then
			---@diagnostic disable-next-line: redundant-parameter
			SelectAvailableQuest(i)
			return
		end
	end
end

function A.Detail(startItem)
	Touch("quest")
	local want = Wanted()
	local q = DialogQuest()
	if not (want and q) then
		return
	end
	-- From an item or an area Blizzard makes a pop-up and closes the dialog itself (QuestFrame.lua).
	local auto = QuestGetAutoAccept() == true
	if (U.Num(startItem) or 0) ~= 0 or (auto and QuestIsFromAreaTrigger() == true) then
		return
	end
	if auto then
		-- The server put the quest into the log already; the dialog only asks to acknowledge it.
		if (want.accept[q] or ns.Route.Quests()[q]) and Try("acknowledge", q) then
			AcknowledgeAutoAcceptQuest()
		end
		return
	end
	if QuestFlagsPVP() == true then
		return -- Blizzard asks before a PvP quest
	end
	if want.accept[q] and Try("accept", q) then
		AcceptQuest()
	end
end

function A.Progress()
	Touch("quest")
	local want = Wanted()
	local q = DialogQuest()
	if want and q and want.turnin[q] and IsQuestCompletable() == true and NoCost() and Try("complete", q) then
		CompleteQuest() -- only goes on to the reward page
	end
end

function A.Reward()
	Touch("quest")
	local want = Wanted()
	local q = DialogQuest()
	if not (want and q and want.turnin[q]) then
		return
	end
	local n = U.Num(GetNumQuestChoices()) or 0
	if n > 1 or not NoCost() then
		return -- several rewards: the player chooses
	end
	if Try("reward", q) then
		GetQuestReward(n == 1 and 1 or 0) -- the same choice Blizzard's button passes
	end
end

-- Flight: the slot of the first flight point of Route.Flights that the open map shows as reachable.
local function FlightSlot()
	local FP = Enum and Enum.FlightPathState
	local mapID = U.Num(GetTaxiMapID())
	if not (FP and mapID) then
		return nil
	end
	local nodes = C_TaxiMap.GetAllTaxiNodes(mapID) or {}
	for _, node in ipairs(ns.Route and ns.Route.Flights() or {}) do
		for _, n in ipairs(nodes) do
			if U.Num(n.nodeID) == node and U.Num(n.state) == FP.Reachable and U.Num(n.slotIndex) then
				return n.slotIndex, node
			end
		end
	end
end

function A.Fly()
	if not taxiOpen or UI.Get("autoFly") ~= true or loading or IsShiftKeyDown() or InCombatLockdown() then
		return
	end
	local slot, node = FlightSlot()
	if slot and Try("fly", node) then
		TakeTaxiNode(slot)
	end
end

function A.TaxiOpened()
	taxiOpen = true
	taxiSeq = taxiSeq + 1
	local seq = taxiSeq
	if UI.Get("autoFly") ~= true or IsShiftKeyDown() then
		return
	end
	C_Timer.After(
		A.FLY_DELAY,
		ns.Guard.Wrap("auto", function()
			if seq == taxiSeq then
				A.Fly()
			end
		end)
	)
end

-- Bank -----------------------------------------------------------------------------------------------------

local function BankBags()
	local out = {}
	for _, tab in ipairs(C_Bank.FetchPurchasedBankTabData(Enum.BankType.Character) or {}) do
		local id = U.Num(tab.ID)
		if id then
			out[#out + 1] = id
		end
	end
	return out
end

-- { { bag, slot, itemID }, ... } of the wanted items in the containers, and the set of items found.
local function Stacks(bags, want)
	local out, found = {}, {}
	for _, bag in ipairs(bags) do
		for slot = 1, U.Num(C_Container.GetContainerNumSlots(bag)) or 0 do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			local item = info and U.Num(info.itemID)
			if item and want[item] then
				out[#out + 1] = { bag, slot, item }
				found[item] = true
			end
		end
	end
	return out, found
end

-- Free slots for any item (bag family 0) in the containers.
local function Free(bags)
	local n = 0
	for _, bag in ipairs(bags) do
		local free, family = C_Container.GetContainerNumFreeSlots(bag)
		if (U.Num(family) or 0) == 0 then
			n = n + (U.Num(free) or 0)
		end
	end
	return n
end

local function Names(set)
	local list = {}
	for item in pairs(set) do
		list[#list + 1] = item
	end
	table.sort(list)
	for i, item in ipairs(list) do
		list[i] = ns.StepText.Item(item)
	end
	return table.concat(list, ", ")
end

-- One line for what moved, one for what did not; once per plan.
local function BankReport()
	if bank.reported then
		return
	end
	bank.reported = true
	if next(bank.moved) then
		print((bank.what == 1 and L.MSG_BANK_TAKE or L.MSG_BANK_PUT):format(L.TITLE, Names(bank.moved)))
	end
	if next(bank.room) then
		print(L.MSG_BANK_ROOM:format(L.TITLE, Names(bank.room)))
	end
	if next(bank.missing) then
		print(L.MSG_BANK_MISSING:format(L.TITLE, Names(bank.missing)))
	end
end

local function BankAllowed()
	return bank.open and UI.Get("autoBank") == true and not loading and not IsShiftKeyDown() and not InCombatLockdown()
end

function A.BankStep()
	if not BankAllowed() then
		bank.queue = {}
		BankReport()
		return
	end
	local s = table.remove(bank.queue, 1)
	if s then
		local info = C_Container.GetContainerItemInfo(s[1], s[2])
		if info and U.Num(info.itemID) == s[3] then
			lastCall = GetTime()
			if bank.what == 2 then
				C_Container.UseContainerItem(s[1], s[2], nil, Enum.BankType.Character)
			else
				C_Container.UseContainerItem(s[1], s[2])
			end
			bank.moved[s[3]], bank.done[s[3]] = true, true
		end
	end
	if #bank.queue == 0 then
		BankReport()
		return
	end
	local seq = bank.seq
	C_Timer.After(
		A.BANK_TICK,
		ns.Guard.Wrap("auto", function()
			if seq == bank.seq then
				A.BankStep()
			end
		end)
	)
end

-- The bank is open: plan the moves of the current bank step, then make them one by one.
function A.BankPlan()
	if not BankAllowed() then
		return
	end
	local b = ns.Route and ns.Route.Services().bank
	if not b then
		return
	end
	local want, any = {}, false
	for _, item in ipairs(b.items) do
		if not bank.done[item] then
			want[item], any = true, true
		end
	end
	if not any then
		return
	end
	local banks = BankBags()
	local slots = 0
	for _, bag in ipairs(banks) do
		slots = slots + (U.Num(C_Container.GetContainerNumSlots(bag)) or 0)
	end
	if slots == 0 then
		return -- no tab or no slot: the client has not loaded the bank yet; nothing is marked, a bag update plans again
	end
	local from, to = A.BAGS, banks
	if b.what == 1 then
		from, to = banks, A.BAGS
	end
	local stacks, found = Stacks(from, want)
	bank.what, bank.queue, bank.moved, bank.room, bank.missing, bank.reported = b.what, {}, {}, {}, {}, false
	local _, inBags = Stacks(A.BAGS, want)
	for item in pairs(want) do
		if not found[item] then
			bank.done[item] = true -- not on the side it leaves (both sides are loaded): nothing to move
			if b.what == 1 and not inBags[item] then
				bank.missing[item] = true -- neither in the bank nor in the bags
			end
		end
	end
	if #stacks > Free(to) then
		-- not enough room for all: none of them moves; they stay open for the next bag update, named once a visit
		for item in pairs(found) do
			if not bank.told[item] then
				bank.room[item], bank.told[item] = true, true
			end
		end
		BankReport()
		return
	end
	bank.queue = stacks
	A.BankStep()
end

function A.BankOpened()
	bank.open, bank.seq, bank.done, bank.told = true, bank.seq + 1, {}, {}
	if UI.Get("autoBank") ~= true or IsShiftKeyDown() then
		return
	end
	local seq = bank.seq
	C_Timer.After(
		A.BANK_DELAY,
		ns.Guard.Wrap("auto", function()
			if seq == bank.seq then
				A.BankPlan()
			end
		end)
	)
end

-- Bags changed while the bank is open and nothing is moving: the route may have gone on to another bank step.
function A.BagsChanged()
	if not bank.open or #bank.queue > 0 or UI.Get("autoBank") ~= true then
		return
	end
	local seq = bank.seq
	C_Timer.After(
		A.BANK_DELAY,
		ns.Guard.Wrap("auto", function()
			if seq == bank.seq and #bank.queue == 0 then
				A.BankPlan()
			end
		end)
	)
end

function A.BankClosed()
	if bank.open and #bank.queue > 0 then
		bank.queue = {}
		BankReport()
	end
	bank.open, bank.seq = false, bank.seq + 1
end

local BANK_FUNCS = {
	"C_Bank.FetchPurchasedBankTabData",
	"C_Container.GetContainerNumSlots",
	"C_Container.GetContainerItemInfo",
	"C_Container.GetContainerNumFreeSlots",
	"C_Container.UseContainerItem",
}
local function BankReady()
	if not (Enum.BankType and Enum.BankType.Character) then
		return false
	end
	for _, f in ipairs(BANK_FUNCS) do
		if not M.Optional(f) then
			return false
		end
	end
	return true
end

local MERCHANT_FUNCS = {
	"C_MerchantFrame.IsSellAllJunkEnabled",
	"C_MerchantFrame.GetNumJunkItems",
	"C_MerchantFrame.SellAllJunkItems",
	"CanMerchantRepair",
	"GetRepairAllCost",
	"RepairAllItems",
	"GetMoney",
}
local function MerchantReady()
	for _, f in ipairs(MERCHANT_FUNCS) do
		if not M.Optional(f) then
			return false
		end
	end
	return true
end

-- The windows still open get their decision again (end of a fight, step change); Try and the marks of the visit
-- keep each call to once.
function A.Recheck()
	if open.gossip and not open.quest then -- a quest dialog on top: the gossip list is not on screen
		GossipDecide()
	end
	if merchant.open and not merchant.act and MerchantReady() then
		MerchantDecide()
	end
	if taxiOpen then
		A.Fly()
	end
	if bank.open and #bank.queue == 0 and BankReady() then
		A.BankPlan()
	end
end

local function Blocked(_, _, addon, func)
	if addon == ADDON and GetTime() - lastCall < 1 then
		M.Disable("auto", L.WHY_BLOCKED:format(tostring(func)))
	end
end

M.Define("auto", {
	requires = {
		funcs = {
			"AcceptQuest",
			"AcknowledgeAutoAcceptQuest",
			"QuestGetAutoAccept",
			"QuestIsFromAreaTrigger",
			"QuestFlagsPVP",
			"CompleteQuest",
			"IsQuestCompletable",
			"GetQuestReward",
			"GetNumQuestChoices",
			"GetQuestMoneyToGet",
			"GetQuestID",
			"C_GossipInfo.GetActiveQuests",
			"C_GossipInfo.GetAvailableQuests",
			"C_GossipInfo.SelectActiveQuest",
			"C_GossipInfo.SelectAvailableQuest",
			"GetNumActiveQuests",
			"GetActiveTitle",
			"GetActiveQuestID",
			"GetNumAvailableQuests",
			"GetAvailableQuestInfo",
			"SelectActiveQuest",
			"SelectAvailableQuest",
			"IsShiftKeyDown",
			"InCombatLockdown",
		},
		events = {
			"GOSSIP_SHOW",
			"GOSSIP_CLOSED",
			"QUEST_GREETING",
			"QUEST_DETAIL",
			"QUEST_PROGRESS",
			"QUEST_COMPLETE",
			"QUEST_FINISHED",
			"LOADING_SCREEN_ENABLED",
			"LOADING_SCREEN_DISABLED",
		},
	},
	optional = {
		funcs = {
			"GetTaxiMapID",
			"C_TaxiMap.GetAllTaxiNodes",
			"TakeTaxiNode",
			"C_MerchantFrame.IsSellAllJunkEnabled",
			"C_MerchantFrame.GetNumJunkItems",
			"C_MerchantFrame.SellAllJunkItems",
			"CanMerchantRepair",
			"GetRepairAllCost",
			"RepairAllItems",
			"GetMoney",
			"GetFileIDFromPath",
			"C_GossipInfo.GetOptions",
			"C_GossipInfo.SelectOptionByIndex",
			"C_PlayerInteractionManager.ConfirmationInteraction",
			"C_PlayerInteractionManager.ClearInteraction",
			"C_Bank.FetchPurchasedBankTabData",
			"C_Container.GetContainerNumSlots",
			"C_Container.GetContainerItemInfo",
			"C_Container.GetContainerNumFreeSlots",
			"C_Container.UseContainerItem",
		},
		events = {
			"ADDON_ACTION_BLOCKED",
			"ADDON_ACTION_FORBIDDEN",
			"TAXIMAP_OPENED",
			"TAXIMAP_CLOSED",
			"MERCHANT_SHOW",
			"MERCHANT_CLOSED",
			"PLAYER_MONEY",
			"CONFIRM_BINDER",
			"BANKFRAME_OPENED",
			"BANKFRAME_CLOSED",
			"BAG_UPDATE_DELAYED",
			"PLAYER_REGEN_ENABLED",
		},
	},
	init = function()
		ns.Connect.Register("StepChanged", A, ns.Guard.Wrap("auto", A.Recheck))
	end,
	status = function()
		return A.Status()
	end,
	events = {
		GOSSIP_SHOW = function()
			A.Gossip()
		end,
		QUEST_GREETING = function()
			A.Greeting()
		end,
		QUEST_DETAIL = function(_, _, startItem)
			A.Detail(startItem)
		end,
		QUEST_PROGRESS = function()
			A.Progress()
		end,
		QUEST_COMPLETE = function()
			A.Reward()
		end,
		GOSSIP_CLOSED = function(_, _, continuing)
			open.gossip = false
			if continuing ~= true and not open.quest then
				EndDialog()
			end
		end,
		QUEST_FINISHED = function()
			open.quest = false
			if not open.gossip then
				EndDialog()
			end
		end,
		LOADING_SCREEN_ENABLED = function()
			loading = true
			EndDialog()
		end,
		LOADING_SCREEN_DISABLED = function()
			loading = false
		end,
		TAXIMAP_OPENED = function()
			if
				M.Optional("TakeTaxiNode")
				and M.Optional("GetTaxiMapID")
				and M.Optional("C_TaxiMap.GetAllTaxiNodes")
			then
				A.TaxiOpened()
			end
		end,
		TAXIMAP_CLOSED = function()
			taxiOpen = false
		end,
		MERCHANT_SHOW = function()
			if MerchantReady() then
				A.Merchant()
			end
		end,
		MERCHANT_CLOSED = function()
			merchant.open, merchant.act = false, false
		end,
		PLAYER_MONEY = function()
			if MerchantReady() then
				A.Money()
			end
		end,
		BANKFRAME_OPENED = function()
			if BankReady() then
				A.BankOpened()
			end
		end,
		BANKFRAME_CLOSED = function()
			A.BankClosed()
		end,
		BAG_UPDATE_DELAYED = function()
			if BankReady() then
				A.BagsChanged()
			end
		end,
		CONFIRM_BINDER = function(_, _, areaName)
			if
				Enum.PlayerInteractionType
				and M.Optional("C_PlayerInteractionManager.ConfirmationInteraction")
				and M.Optional("C_PlayerInteractionManager.ClearInteraction")
			then
				A.ConfirmBinder(areaName)
			end
		end,
		PLAYER_REGEN_ENABLED = function()
			A.Recheck()
		end,
		ADDON_ACTION_BLOCKED = Blocked,
		ADDON_ACTION_FORBIDDEN = Blocked,
	},
})
