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
-- time). A trip costs the sum of its legs, or its measured seconds when the whole trip was measured
-- (docs/ROUTE-FORMAT.md §Service NPCs and flights). Before the flight
-- map opens: the quickest way over the legs of the flight facts (Routes/Data_Flights.lua, seconds measured or
-- model value) from the flight point the step starts at (Route.FlightOrigin). With the map open: the way the
-- game flies, read like Blizzard_FlightMap does (GetNumRoutes, TaxiGetNodeSlot); it depends on the flight
-- points the character knows. A leg without seconds costs the straight distance times secondsPerYard. With the
-- legacy talent Frequent Flier the flight mount is 20 % faster (spell 1225490, effect 2). During a flight the
-- step window counts down to the landing: no event names the chosen flight point, a secure post-hook on
-- TakeTaxiNode does (as Collector/Collect.lua); the flight runs from PLAYER_CONTROL_LOST with UnitOnTaxi to
-- PLAYER_CONTROL_GAINED.
local _, ns = ...
local M, U = ns.Modules, ns.Util
local Num = U.Num

local FT = {
	FREQUENT_FLIER_NODE = 110300, -- node of the adventure tree (LegacyConsts.LEGACY_TREE_ADVENTURE_ID)
	FREQUENT_FLIER_SPEED = 1.2,
	MAX_LEGS = 12, -- legs of one trip read from the map at most (chosen value)
	TAXI_DELAY = 1, -- UnitOnTaxi after PLAYER_CONTROL_LOST (as Collector/Collect.lua)
	CHOICE_AGE = 10, -- seconds from the choice on the map to the take-off at most (chosen value)
}
ns.FlightTime = FT

local ways = {} -- "from>to" -> seconds of the quickest way over the facts, false without one
local fromMap = {} -- destination node -> { from = node, seconds } of the last map the player opened
local chosen -- { name, seconds, at } of the flight point chosen last (TakeTaxiNode)
local flying -- the chosen flight while the character is on it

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

-- Seconds of a trip given as its flight points { from, stop, ..., to }: the measured seconds of this whole
-- trip when the facts have them (trips), else the sum of its legs, or nil when a leg has no value.
function FT.Trip(path)
	local trips = Facts().trips
	if trips and #path >= 3 then
		local s = trips[table.concat(path, ">")]
		if s and s > 0 then
			return s
		end
	end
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

-- The open flight map: slot -> node, the node the character stands at, reachable node -> slot, slot -> name.
local function ReadMap()
	local FP = Enum and Enum.FlightPathState
	local mapID = Num(GetTaxiMapID())
	local slots, here, reach, names = {}, nil, {}, {}
	if not (FP and mapID) then
		return slots, here, reach, names
	end
	for _, n in ipairs(C_TaxiMap.GetAllTaxiNodes(mapID) or {}) do
		local node, slot = Num(n.nodeID), Num(n.slotIndex)
		if node and slot then
			slots[slot] = node
			names[slot] = type(n.name) == "string" and n.name or nil
			if Num(n.state) == FP.Current then
				here = node
			elseif Num(n.state) == FP.Reachable then
				reach[node] = slot
			end
		end
	end
	return slots, here, reach, names
end

-- Seconds of the way the game flies to `slot` (Blizzard_FlightMap: GetNumRoutes, TaxiGetNodeSlot), or nil.
local function MapSeconds(slot, slots, here, node)
	local legs = Num(GetNumRoutes(slot))
	if not (legs and legs >= 1 and legs <= FT.MAX_LEGS) then
		return nil
	end
	local path = { slots[Num(TaxiGetNodeSlot(slot, 1, true))] }
	for leg = 1, legs do
		path[#path + 1] = slots[Num(TaxiGetNodeSlot(slot, leg, false))]
	end
	return #path == legs + 1 and path[1] == here and path[#path] == node and FT.Trip(path) or nil
end

-- The open flight map: per flight point of the route the way the game flies there and its seconds.
function FT.MapOpened()
	local slots, here, reach = ReadMap()
	if not here then
		return
	end
	local changed = false
	for _, node in ipairs(ns.Route and ns.Route.Flights() or {}) do
		local slot = reach[node]
		local s = slot and MapSeconds(slot, slots, here, node)
		if s then
			fromMap[node] = { from = here, seconds = s }
			changed = true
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

-- TakeTaxiNode(slot): the flight point chosen on the map, its name and the seconds of the way there.
function FT.Chosen(slot)
	local s = Num(slot)
	local slots, here, _, names = ReadMap()
	local node = s and slots[s]
	if not (node and here and node ~= here) then
		chosen = nil
		return
	end
	local secs = MapSeconds(s, slots, here, node)
	chosen = { name = names[s], seconds = secs and secs * FT.Factor() or nil, at = GetTime() }
end

-- The flight the character is on: { name, left } (left in seconds, at least 0, nil without a value), or nil.
function FT.Flying()
	if not (flying and M.IsActive("flighttime")) then
		return nil
	end
	local left = flying.seconds and math.max(0, flying.seconds - (GetTime() - flying.at))
	return { name = flying.name, left = left }
end

local function Refresh()
	if ns.StepFrame and ns.StepFrame.Refresh then
		ns.StepFrame.Refresh(true)
	end
end

local hooked = false
local function Hook()
	if hooked or not (hooksecurefunc and M.Optional("TakeTaxiNode") and M.Optional("GetNumRoutes")) then
		return
	end
	hooksecurefunc("TakeTaxiNode", ns.Guard.Wrap("flighttime", FT.Chosen))
	hooked = true
end

function FT.Reset()
	ways, fromMap, chosen, flying = {}, {}, nil, nil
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
			"TakeTaxiNode",
			"UnitOnTaxi",
		},
		events = { "TAXIMAP_OPENED", "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED" },
	},
	init = Hook,
	events = {
		PLAYER_CONTROL_LOST = function()
			if not M.Optional("UnitOnTaxi") then
				return
			end
			C_Timer.After(
				FT.TAXI_DELAY,
				ns.Guard.Wrap("flighttime", function()
					local c = chosen
					if UnitOnTaxi("player") and c and GetTime() - c.at <= FT.CHOICE_AGE + FT.TAXI_DELAY then
						flying, chosen = c, nil
						Refresh()
					end
				end)
			)
		end,
		PLAYER_CONTROL_GAINED = function()
			if flying then
				flying = nil
				Refresh()
			end
		end,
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
