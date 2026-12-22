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

-- UI/Nav.lua: positions, distance and direction for the arrow, the step window and the map pins.
-- Brain chapter 07 §2 and pattern C: UnitPosition gives north, west in yards (nil in instances);
-- GetPlayerFacing is radians, 0 = north, counterclockwise. A route "goto" holds world coordinates:
-- wx on the west axis, wy on the north axis (docs/ROUTE-FORMAT.md). The angle formula is the one of
-- HereBeDragons GetWorldVector. Nothing here allocates per frame except the map projection, which only
-- runs when pins are refreshed.
local _, ns = ...
local R = ns.Routes
local V = R.VERB

local Nav = { continents = {} }
Nav.RADIUS = 10 -- yards, as the route runtime counts a goto without a radius
ns.Nav = Nav

local PI2, atan2, abs, sqrt = math.pi * 2, math.atan2, math.abs, math.sqrt

-- Continent (instance ID) of a uiMapID, cached; nil if the client cannot place the map.
function Nav.Continent(map)
	local c = Nav.continents[map]
	if c == nil then
		local cont = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(0.5, 0.5))
		c = ns.Util.Num(cont) or false
		Nav.continents[map] = c
	end
	return c or nil
end

-- A round trip at a quest giver who walks a path: the step names the NPC (target or scan), takes or hands
-- in a quest and has nothing to kill, collect, use or complete. The arrow then walks the path back and forth
-- as the NPC does, instead of in a circle.
local ERRAND = { [V.KILL] = true, [V.COLLECT] = true, [V.USE] = true, [V.COMPLETE] = true }

local function Patrol(step)
	local npc, quest = false, false
	for _, el in ipairs(step) do
		local v = el[1]
		if ERRAND[v] then
			return false
		end
		npc = npc or v == V.TARGET or v == V.SCAN
		quest = quest or v == V.ACCEPT or v == V.TURNIN
	end
	return npc and quest
end

-- The goto points of a step that apply to the character, in order, as world targets { map, wx, wy,
-- radius, key, via }. A point in map percent (format 2, pct) goes through the client and is left out
-- while the client cannot place it. loop: the waypoints form a round trip; only they count then.
-- patrol: the round trip goes back and forth (Patrol above).
function Nav.Points(info)
	local step = info and info.step
	local pts = {}
	if not step then
		return pts
	end
	local _, _, race = UnitRace("player")
	local _, _, class = UnitClass("player")
	local via = false
	for _, el in ipairs(step) do
		if el[1] == V.GOTO and (not (el.r or el.c) or R.Applies(el, race, class)) then
			local t
			if el.pct then
				t = Nav.FromMap(el[2], el[3] / 100, el[4] / 100)
			else
				t = { map = el[2], wx = el[3], wy = el[4] }
			end
			if t then
				t.radius, t.key, t.via = el[5], info.key, el.via == true
				pts[#pts + 1] = t
				via = via or t.via
			end
		end
	end
	if info.loop and via then
		local ring = {}
		for _, t in ipairs(pts) do
			if t.via then
				ring[#ring + 1] = t
			end
		end
		pts = ring
	end
	pts.walk = via -- waypoints to pass one after the other
	pts.loop = info.loop == true and via
	pts.patrol = pts.loop and Patrol(step)
	-- A path that already ends on one of its points walks back by itself: the patrol turns there instead.
	local last = pts.patrol and #pts > 2 and pts[#pts]
	if last then
		for i = 1, #pts - 1 do
			local t = pts[i]
			if t.map == last.map and t.wx == last.wx and t.wy == last.wy then
				pts[#pts] = nil
				break
			end
		end
	end
	return pts
end

-- Waypoint reached per step key (session only): the arrow goes on to the next point.
Nav.progress = {}

-- Direction per step key on a patrol (session only): -1 on the way back, else forward.
Nav.dir = {}

-- The step's target: without waypoints its last goto (format 1 and plain steps); with waypoints the
-- next one not yet passed, then the goal; nil after the last waypoint of a step without a goal (the
-- step goes on with a zone change). nil without a goto.
function Nav.Target(info)
	local pts = Nav.Points(info)
	if #pts == 0 then
		return nil
	end
	if not pts.walk then
		return pts[#pts]
	end
	return pts[Nav.progress[info.key] or 1]
end

-- The step's goal: its last goto that is not a waypoint, else its last waypoint. For map symbols of
-- the steps ahead.
function Nav.Goal(info)
	local pts = Nav.Points(info)
	for i = #pts, 1, -1 do
		if not pts[i].via then
			return pts[i]
		end
	end
	return pts[#pts]
end

local function Within(t, pw, pn, inst)
	local cont = t.inst
	if cont == nil then
		cont = Nav.Continent(t.map) or false
		t.inst = cont
	end
	if not cont or cont ~= inst then
		return false
	end
	local dx, dy, r = t.wx - pw, t.wy - pn, t.radius or Nav.RADIUS
	return dx * dx + dy * dy <= r * r
end

-- Passes the waypoints the character stands at: the latest one within its radius from the current
-- point on counts, so a shortcut skips the points before it. A round trip starts again at its first
-- point; a patrol turns at its last point and walks back to its first, then forward again. True when
-- the target changed.
function Nav.Follow(info)
	local pts = info and Nav.Points(info)
	if not (pts and pts.walk) then
		return false
	end
	local pw, pn, inst = Nav.Player()
	if not pw then
		return false
	end
	local key, n = info.key, #pts
	local cur = Nav.progress[key] or 1
	if pts.patrol and Nav.dir[key] == -1 then
		for j = 1, math.min(cur, n) do
			if pts[j].via and Within(pts[j], pw, pn, inst) then
				local nxt = j - 1
				if nxt < 1 then
					nxt, Nav.dir[key] = math.min(2, n), nil
				end
				Nav.progress[key] = nxt
				return true
			end
		end
		return false
	end
	for j = n, cur, -1 do
		if pts[j].via and Within(pts[j], pw, pn, inst) then
			local nxt = j + 1
			if nxt > n and pts.patrol then
				nxt, Nav.dir[key] = math.max(n - 1, 1), -1
			elseif nxt > n and pts.loop then
				nxt = 1
			end
			Nav.progress[key] = nxt
			return true
		end
	end
	return false
end

-- A map position (0..1) as a world target { map, wx, wy, inst }, or nil when the client cannot place it.
function Nav.FromMap(map, x, y)
	local cont, world = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(x, y))
	if not (cont and world) then
		return nil
	end
	local north, west = world:GetXY()
	return { map = map, wx = west, wy = north, inst = ns.Util.Num(cont) }
end

-- Player world position: west, north, instance ID; nil in instances.
function Nav.Player()
	local north, west, _, inst = UnitPosition("player")
	if not north or not west then
		return nil
	end
	return west, north, inst
end

-- World angle from delta west/north, same convention as GetPlayerFacing (HereBeDragons).
function Nav.WorldAngle(dx, dy)
	local a = atan2(-dx, dy)
	if a > 0 then
		return PI2 - a
	end
	return -a
end

-- Distance (yards) and world angle to a target, or nil and the reason: "instance" (no position) or
-- "continent" (target on another continent or in another instance).
function Nav.Vector(t)
	local pw, pn, inst = Nav.Player()
	if not pw then
		return nil, "instance"
	end
	local cont = t.inst
	if cont == nil then
		cont = Nav.Continent(t.map) or false
		t.inst = cont
	end
	if not cont or cont ~= inst then
		return nil, "continent"
	end
	local dx, dy = t.wx - pw, t.wy - pn
	return sqrt(dx * dx + dy * dy), Nav.WorldAngle(dx, dy)
end

-- Rotation of the arrow texture and the deviation from the course in degrees (0..180).
function Nav.Relative(angle)
	local facing = GetPlayerFacing()
	if not facing or ns.Util.IsSecret(facing) then
		return nil
	end
	local rel = angle - facing
	local dev = abs(((rel + math.pi) % PI2) - math.pi)
	return rel, math.deg(dev)
end

-- Position of a target on a shown map (0..1), or nil when it does not fall on it.
function Nav.MapXY(t, map)
	local cont = t.inst
	if cont == nil then
		cont = Nav.Continent(t.map) or false
		t.inst = cont
	end
	if not cont then
		return nil
	end
	local _, pos = C_Map.GetMapPosFromWorldPos(cont, CreateVector2D(t.wy, t.wx), map)
	if not pos then
		return nil
	end
	local x, y = pos:GetXY()
	if not x or x < 0 or x > 1 or y < 0 or y > 1 then
		return nil
	end
	return x, y
end
