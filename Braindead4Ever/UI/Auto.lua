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
-- CONFIRM_BINDER confirms as Blizzard's dialog does (C_PlayerInteractionManager.ConfirmationInteraction and
-- ClearInteraction, GameDialogDefs.lua, Forever 1.60.1), only when the dialog names the step's area; Blizzard's
-- dialog then hides itself.
-- None of these calls needs a key press or is protected (brain chapter 11 §3.3, chapter 06 §5, §6 and §9).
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

-- The open hearthstone step, or nil (switch off, paused, fight, loading screen, none).
local function Home()
	if UI.Get("autoHome") ~= true or paused or loading or InCombatLockdown() then
		return nil
	end
	return ns.Route and ns.Route.Services().home or nil
end

-- Hearthstone: the one gossip line with the innkeeper symbol, at the step's innkeeper only.
local function HomeLine()
	local home = Home()
	local npcs = home and home.npcs
	if not (home and npcs) then
		return
	end
	local id = NpcID()
	local icon = id and npcs[id] and BinderIcon()
	if not icon or not M.Optional("C_GossipInfo.GetOptions") or not M.Optional("C_GossipInfo.SelectOptionByIndex") then
		return
	end
	local found
	for _, info in ipairs(C_GossipInfo.GetOptions() or {}) do
		if U.Num(info.icon) == icon then
			if found then
				return -- two such lines: the player chooses
			end
			found = info
		end
	end
	local index = found and U.Num(found.orderIndex)
	if index and Try("home", home.area) then
		C_GossipInfo.SelectOptionByIndex(index) -- as Blizzard's gossip button (GossipFrameShared.lua)
	end
end

function A.Gossip()
	Touch("gossip")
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

-- CONFIRM_BINDER: confirm only the hearthstone of the open step, in its area.
function A.ConfirmBinder(areaName)
	if UI.Get("autoHome") ~= true or loading or IsShiftKeyDown() or InCombatLockdown() then
		return
	end
	local home = ns.Route and ns.Route.Services().home
	local name = U.Str(areaName)
	if home and home.name and name == home.name and Try("bind", home.area) then
		local binder = Enum.PlayerInteractionType.Binder
		C_PlayerInteractionManager.ConfirmationInteraction(binder)
		C_PlayerInteractionManager.ClearInteraction(binder)
	end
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

function A.Merchant()
	merchant.open, merchant.act, merchant.repaired = true, false, false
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
		},
	},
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
		CONFIRM_BINDER = function(_, _, areaName)
			if
				Enum.PlayerInteractionType
				and M.Optional("C_PlayerInteractionManager.ConfirmationInteraction")
				and M.Optional("C_PlayerInteractionManager.ClearInteraction")
			then
				A.ConfirmBinder(areaName)
			end
		end,
		ADDON_ACTION_BLOCKED = Blocked,
		ADDON_ACTION_FORBIDDEN = Blocked,
	},
})
