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
-- game flies, read like Blizzard_FlightMap does (GetNumRoutes, TaxiGetNodeSlot); it depends on the flight
-- points the character knows. A leg without seconds costs the straight distance times secondsPerYard. With the
-- legacy talent Frequent Flier the flight mount is 20 % faster (spell 1225490, effect 2).
local _, ns = ...
local M, U = ns.Modules, ns.Util
local Num = U.Num

local FT = {
	FREQUENT_FLIER_NODE = 110300, -- node of the adventure tree (LegacyConsts.LEGACY_TREE_ADVENTURE_ID)
	FREQUENT_FLIER_SPEED = 1.2,
	MAX_LEGS = 12, -- legs of one trip read from the map at most (chosen value)
}
ns.FlightTime = FT

local ways = {} -- "from>to" -> seconds of the quickest way over the facts, false without one
local fromMap = {} -- destination node -> { from = node, seconds } of the last map the player opened

local function Facts()
	return ns.FlightFacts or {}
end

-- Seconds of the leg a>b: the facts' value, else the straight distance times secondsPerYard when both points
-- have a position on the same continent; nil otherwise.
function FT.Leg(a, b)
	local f = Facts()
	local s = f.legs and f.legs[a .. ">" .. b]
	if s and s > 0 then
		return s
	end
	local pa, pb = f.nodes and f.nodes[a], f.nodes and f.nodes[b]
	if f.secondsPerYard and pa and pb and pa[2] and pb[2] and pa[1] == pb[1] then
		local dx, dy = pa[2] - pb[2], pa[3] - pb[3]
		return math.sqrt(dx * dx + dy * dy) * f.secondsPerYard
	end
	return nil
end

-- Seconds of a trip given as its flight points { from, stop, ..., to }, or nil when a leg has no value.
function FT.Trip(path)
	local sum = 0
	for i = 2, #path do
		local s = FT.Leg(path[i - 1], path[i])
		if not s then
			return nil
		end
		sum = sum + s
	end
	return sum
end

-- Seconds of the quickest way from `from` to `to` over the legs of the facts (Dijkstra), or nil.
function FT.Way(from, to)
	local key = from .. ">" .. to
	if ways[key] ~= nil then
		return ways[key] or nil
	end
	local out = {}
	for leg in pairs(Facts().legs or {}) do
		local a, b = leg:match("^(%d+)>(%d+)$")
		a, b = tonumber(a), tonumber(b)
		if a and b then
			out[a] = out[a] or {}
			out[a][#out[a] + 1] = b
		end
	end
	local dist, done = { [from] = 0 }, {}
	while true do
		local n, d = nil, nil
		for node, v in pairs(dist) do
			if not done[node] and (not d or v < d or (v == d and node < n)) then
				n, d = node, v
			end
		end
		if not n or n == to then
			break
		end
		done[n] = true
		for _, m in ipairs(out[n] or {}) do
			local s = FT.Leg(n, m)
			if s and not done[m] and (not dist[m] or d + s < dist[m]) then
				dist[m] = d + s
			end
		end
	end
	local result = from ~= to and dist[to] or nil
	ways[key] = result or false
	return result
end

-- 1, or less with Frequent Flier learned in the legacy tree (the way Collector/Collect.lua reads the tree).
function FT.Factor()
	local LC = type(Constants) == "table" and Constants.LegacyConsts
	local T = C_Traits
	if not (LC and LC.LEGACY_TREE_ADVENTURE_ID and T and T.GetConfigIDByTreeID and T.GetNodeInfo) then
		return 1
	end
	local config = Num(T.GetConfigIDByTreeID(LC.LEGACY_TREE_ADVENTURE_ID))
	local info = config and T.GetNodeInfo(config, FT.FREQUENT_FLIER_NODE)
	local rank = type(info) == "table" and Num(info.currentRank) or 0
	return rank > 0 and 1 / FT.FREQUENT_FLIER_SPEED or 1
end

-- The open flight map: per flight point of the route the way the game flies there and its seconds.
function FT.MapOpened()
	local FP = Enum and Enum.FlightPathState
	local mapID = Num(GetTaxiMapID())
	if not (FP and mapID) then
		return
	end
	local slots, here, reach = {}, nil, {}
	for _, n in ipairs(C_TaxiMap.GetAllTaxiNodes(mapID) or {}) do
		local node, slot = Num(n.nodeID), Num(n.slotIndex)
		if node and slot then
			slots[slot] = node
			if Num(n.state) == FP.Current then
				here = node
			elseif Num(n.state) == FP.Reachable then
				reach[node] = slot
			end
		end
	end
	if not here then
		return
	end
	local changed = false
	for _, node in ipairs(ns.Route and ns.Route.Flights() or {}) do
		local slot = reach[node]
		local legs = slot and Num(GetNumRoutes(slot))
		if legs and legs >= 1 and legs <= FT.MAX_LEGS then
			local path = { slots[Num(TaxiGetNodeSlot(slot, 1, true))] }
			for leg = 1, legs do
				path[#path + 1] = slots[Num(TaxiGetNodeSlot(slot, leg, false))]
			end
			local s = #path == legs + 1 and path[1] == here and path[#path] == node and FT.Trip(path)
			if s then
				fromMap[node] = { from = here, seconds = s }
				changed = true
			end
		end
	end
	if changed and ns.StepFrame and ns.StepFrame.Refresh then
		ns.StepFrame.Refresh(true)
	end
end

-- Seconds of the flight to `node` the step `key` flies, Frequent Flier included, or nil.
function FT.Seconds(key, node)
	if not (M.IsActive("flighttime") and node) then
		return nil
	end
	local from = ns.Route and ns.Route.FlightOrigin(key)
	local seen = fromMap[node]
	local s
	if seen and (not from or seen.from == from) then
		s = seen.seconds
	elseif from then
		s = FT.Way(from, node)
	end
	return s and s * FT.Factor() or nil
end

function FT.Reset()
	ways, fromMap = {}, {}
end

M.Define("flighttime", {
	requires = { funcs = {}, events = {} },
	optional = {
		funcs = {
			"GetTaxiMapID",
			"C_TaxiMap.GetAllTaxiNodes",
			"GetNumRoutes",
			"TaxiGetNodeSlot",
			"C_Traits.GetConfigIDByTreeID",
			"C_Traits.GetNodeInfo",
		},
		events = { "TAXIMAP_OPENED" },
	},
	events = {
		TAXIMAP_OPENED = function()
			if
				M.Optional("GetTaxiMapID")
				and M.Optional("C_TaxiMap.GetAllTaxiNodes")
				and M.Optional("GetNumRoutes")
				and M.Optional("TaxiGetNodeSlot")
			then
				FT.MapOpened()
			end
		end,
	},
})
