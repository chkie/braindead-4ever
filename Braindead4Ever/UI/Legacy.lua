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

-- Routes/FlightTime.lua: module "flighttime", the flight time of a flight step (docs/ROUTE-RUNTIME.md §Flight
-- time). A trip costs the sum of its legs (docs/ROUTE-FORMAT.md §Service NPCs and flights). Before the flight
-- map opens: the quickest way over the legs of the flight facts (Routes/Data_Flights.lua, seconds measured or
-- model value) from the flight point the step starts at (Route.FlightOrigin). With the map open: the way the

-- UI/Legacy.lua: module "legacy", the line in the step window that names the legacy talent to buy next
-- (docs/ROUTE-RUNTIME.md §Legacy points). The points and the trees are read the way
-- Blizzard_LegacySystemUtil.lua reads them (C_Traits.GetConfigIDByTreeID, GetTreeCurrencyInfo); a rank can be
-- bought when the node says so and a point is free, as Blizzard's talent buttons check it
-- (TalentButtonSpendMixin:CanPurchaseRank, TalentFrameBaseMixin:CanAfford); the name comes from the client
-- like TalentUtil.GetTalentName (definition's override name, else the spell name).
-- The order (N = all points of the character, spent and free; every rank costs one point):
--   N from 6: Talented, before it Well Rested until Talented can be bought;
--   N from 14: Wanderlust to rank 4, Guidebook 3, Frequent Flier, then Wanderlust 5; below: Wanderlust 5;
--   then Faster Than Death.
-- The line names the first talent of this order that is not reached yet and can be bought now; nothing when no
-- point is free. The addon never buys and never opens Blizzard's legacy window.
local _, ns = ...
local M, U = ns.Modules, ns.Util
local Num, Str = U.Num, U.Str

local LG = {
	WANDERLUST = 110296, -- adventure tree, 5 ranks
	WELL_RESTED = 110301, -- adventure tree, 5 ranks, opens Talented
	TALENTED = 110298, -- adventure tree (LegacyConsts.LEGACY_TREE_ADVENTURE_TALENTED_NODE_ID)
	GUIDEBOOK = 110304, -- adventure tree, 3 ranks, opens Frequent Flier
	FREQUENT_FLIER = 110300, -- adventure tree
	FASTER_THAN_DEATH = 110315, -- progression tree, 2 ranks
	TALENTED_FROM = 6, -- points from which Talented comes first
	FLIER_FROM = 14, -- points from which Frequent Flier is in the order
}
ns.Legacy = LG

local cache -- false: no line; table: the line; nil: not computed since the last change

local function Consts()
	local LC = type(Constants) == "table" and Constants.LegacyConsts
	if
		type(LC) == "table"
		and LC.LEGACY_TREE_ADVENTURE_ID
		and LC.LEGACY_TREE_PROGRESSION_ID
		and LC.LEGACY_TREE_PROFESSIONS_ID
		and LC.LEGACY_POINTS_TRAIT_CURRENCY_ID
	then
		return LC
	end
end

local function Api()
	local T = C_Traits
	if
		T
		and T.GetConfigIDByTreeID
		and T.GetTreeNodes
		and T.GetNodeInfo
		and T.GetTreeCurrencyInfo
		and T.GetEntryInfo
		and T.GetDefinitionInfo
	then
		return T
	end
end

-- Free points, spent points of all three trees and the config of each tree; nil without the legacy system.
function LG.Points()
	local LC, T = Consts(), Api()
	if not (LC and T) then
		return nil
	end
	local spent, configs = 0, {}
	for _, tree in ipairs({ LC.LEGACY_TREE_PROFESSIONS_ID, LC.LEGACY_TREE_ADVENTURE_ID, LC.LEGACY_TREE_PROGRESSION_ID }) do
		local config = Num(T.GetConfigIDByTreeID(tree))
		if config then
			configs[tree] = config
			for _, node in ipairs(T.GetTreeNodes(tree) or {}) do
				local info = T.GetNodeInfo(config, node)
				spent = spent + (type(info) == "table" and Num(info.ranksPurchased) or 0)
			end
		end
	end
	local adventure = LC.LEGACY_TREE_ADVENTURE_ID
	if not configs[adventure] then
		return nil
	end
	local free = 0
	for _, c in ipairs(T.GetTreeCurrencyInfo(configs[adventure], adventure, false) or {}) do
		if type(c) == "table" and Num(c.traitCurrencyID) == LC.LEGACY_POINTS_TRAIT_CURRENCY_ID then
			free = Num(c.quantity) or 0
		end
	end
	return free, spent, configs
end

-- The order for n points: { tree, node, rank, without } in order; without = a node that ends the entry once
-- it has a rank (Well Rested counts only on the way to Talented).
function LG.Plan(n)
	local LC = Consts()
	if not LC then
		return {}
	end
	local A, P = LC.LEGACY_TREE_ADVENTURE_ID, LC.LEGACY_TREE_PROGRESSION_ID
	local plan = {}
	local function Add(tree, node, rank, without)
		plan[#plan + 1] = { tree = tree, node = node, rank = rank, without = without }
	end
	if n >= LG.TALENTED_FROM then
		Add(A, LG.TALENTED, 1)
		Add(A, LG.WELL_RESTED, 5, LG.TALENTED)
	end
	if n >= LG.FLIER_FROM then
		Add(A, LG.WANDERLUST, 4)
		Add(A, LG.GUIDEBOOK, 3)
		Add(A, LG.FREQUENT_FLIER, 1)
	end
	Add(A, LG.WANDERLUST, 5)
	Add(P, LG.FASTER_THAN_DEATH, 2)
	return plan
end

-- The client's name of a node (the entry to buy next, else the active one, else the first).
function LG.Name(config, info)
	local T = Api()
	local entry = (type(info.nextEntry) == "table" and Num(info.nextEntry.entryID))
		or (type(info.activeEntry) == "table" and Num(info.activeEntry.entryID))
		or (type(info.entryIDs) == "table" and Num(info.entryIDs[1]))
	local e = T and entry and T.GetEntryInfo(config, entry)
	local def = type(e) == "table" and Num(e.definitionID) and T.GetDefinitionInfo(e.definitionID)
	if type(def) ~= "table" then
		return nil
	end
	local name = Str(def.overrideName)
	if not name and Num(def.spellID) and C_Spell and C_Spell.GetSpellName then
		name = Str(C_Spell.GetSpellName(def.spellID))
	end
	return name
end

-- { name, free } of the talent to buy next, or nil.
function LG.Next()
	if cache ~= nil then
		return cache or nil
	end
	local free, spent, configs = LG.Points()
	if not free then
		return nil -- not ready (login) or no legacy system: asked again next time
	end
	configs = configs or {}
	---@type table|false
	local result = false
	if free >= 1 then
		local T, infos = Api(), {}
		local function Info(tree, node)
			local key = tree .. ":" .. node
			if infos[key] == nil then
				local config = configs[tree]
				local i = config and T.GetNodeInfo(config, node)
				infos[key] = type(i) == "table" and i or false
			end
			return infos[key] or nil
		end
		local function Rank(i)
			return i and Num(i.currentRank) or 0
		end
		for _, e in ipairs(LG.Plan(free + spent)) do
			local i = Info(e.tree, e.node)
			local goal = math.min(e.rank, i and Num(i.maxRanks) or e.rank)
			local over = e.without and Rank(Info(e.tree, e.without)) > 0
			if i and not over and Rank(i) < goal and i.canPurchaseRank == true then
				local name = LG.Name(configs[e.tree], i)
				result = name and { name = name, free = free } or false
				break
			end
		end
	end
	cache = result
	return result or nil
end

function LG.Reset()
	cache = nil
end

local function Changed()
	LG.Reset()
	if ns.StepFrame and ns.StepFrame.Refresh then
		ns.StepFrame.Refresh(true)
	end
end

M.Define("legacy", {
	requires = { funcs = {}, events = {} },
	optional = {
		funcs = {
			"C_Traits.GetConfigIDByTreeID",
			"C_Traits.GetTreeNodes",
			"C_Traits.GetNodeInfo",
			"C_Traits.GetTreeCurrencyInfo",
			"C_Traits.GetEntryInfo",
			"C_Traits.GetDefinitionInfo",
			"C_Spell.GetSpellName",
		},
		events = {
			"TRAIT_TREE_CURRENCY_INFO_UPDATED",
			"TRAIT_CONFIG_UPDATED",
			"TRAIT_NODE_CHANGED",
			"PLAYER_ENTERING_WORLD",
		},
	},
	events = {
		TRAIT_TREE_CURRENCY_INFO_UPDATED = Changed,
		TRAIT_CONFIG_UPDATED = Changed,
		TRAIT_NODE_CHANGED = Changed,
		PLAYER_ENTERING_WORLD = LG.Reset,
	},
})
