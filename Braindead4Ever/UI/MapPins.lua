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

-- UI/MapPins.lua: module "mappins" (design v2, view 2 "Karte"): the second channel next to the arrow.
-- World map: Blizzard's own symbols only (owner reading 7): Waypoint-MapPin-Tracked for the current
-- goal, QuestNormal for quest givers and QuestTurnin for turn-ins of the current and the next steps,
-- Class, Innkeeper and FlightMaster (the minimap tracking symbols) for trainer, hearthstone and flight
-- point steps; hover only, clicks go through to the map.
-- Format 2: the arrow's next waypoint as the goal pin, the extra pins of the current step and its companions
-- (pin) as Blizzard's untracked waypoint, their paths (line) as gold lines over the map.
-- Minimap: Waypoint-MapPin-Minimap-Tracked for the goal, off by default ("Standard" scope). With map pins on,
-- the waypoints still ahead of the current step as gold dots (Blizzard's levelup-dot-gold), the next one larger,
-- joined by a dashed gold line from the player; the line is cut at the round edge, dots outside are hidden and
-- the next one floats on the edge.
-- Pins without an XML template: own pool in WorldMapFrame.pinPools like HereBeDragons-Pins (brain
-- chapter 07 §4, pattern E). Blizzard's user waypoint is only set with "use Blizzard navigation", so
-- the player's own waypoint stays untouched otherwise; setting it waits for the end of a fight
-- (protection of SetSuperTrackedUserWaypoint in Forever unconfirmed, chapter 07 §3).
local ADDON, ns = ...
local UI, T, C, Nav, R = ns.UI, ns.Theme, ns.Connect, ns.Nav, ns.Routes
local M, Guard = ns.Modules, ns.Guard
local V = R.VERB

local P = {
	TEMPLATE = ADDON .. "PinTemplate",
	SIZE = { pin = 30, mark = 22, giver = 28, turnin = 22, trainer = 22, innkeeper = 22, flightmaster = 22 },
	LINE = 0.003, -- thickness of a path in parts of the canvas width (scales with the terrain)
	LINE_ALPHA = 0.8,
	MINI_SIZE = 20,
	MINI_EVERY = 0.1,
	WAY_DOT = 8, -- size of a waypoint dot on the minimap
	WAY_NEXT = 14, -- the next waypoint
	WAY_EDGE = 0.9, -- round edge in parts of the minimap radius (HereBeDragons-Pins)
	WAY_DASH = 5, -- pixels of a dash of the line, then a gap
	WAY_GAP = 4,
	WAY_LINE = 2,
	WAY_ALPHA = 0.85,
}
ns.MapPins = P

local points = {} -- world points: { map, wx, wy, kind, title }
local lines = {} -- paths of the current step and its companions (format 2 line): { { map, x, y, ... } }
-- Trainer, innkeeper and flight master of a hint step (A35): Blizzard's tracking symbols.
local SERVICE = { [V.TRAIN] = "trainer", [V.SETHOME] = "innkeeper", [V.FP] = "flightmaster" }
local provider
local mini -- minimap pin frame
local way -- frame over the minimap with the waypoints of the current step
local wayList, wayKey, wayFrom = {}, nil, nil -- waypoints still ahead, for the step key and the point reached

-- Points ----------------------------------------------------------------------------------------------

-- Goal of a step for its symbols: the next waypoint of the current step (what the arrow shows), the goal
-- of a step ahead.
local function Goto(info, current)
	if current then
		return Nav.Target(info)
	end
	return Nav.Goal(info)
end

-- Extra map pins (format 2 pin) and paths (line) of a step.
local function Extras(info, title)
	for _, el in ipairs(info.step or {}) do
		if el[1] == V.PIN then
			local t
			if el.pct then
				t = Nav.FromMap(el[2], el[3] / 100, el[4] / 100)
			else
				t = { map = el[2], wx = el[3], wy = el[4] }
			end
			if t then
				points[#points + 1] = { map = t.map, wx = t.wx, wy = t.wy, kind = "mark", title = title }
			end
		elseif el[1] == V.LINE and type(el[3]) == "table" then
			lines[#lines + 1] = { map = el[2], xy = el[3] }
		end
	end
end

local function Add(t, kind, title)
	if t then
		points[#points + 1] = { map = t.map, wx = t.wx, wy = t.wy, kind = kind, title = title }
	end
end

-- Current goal, givers, turn-ins and service NPCs of the current and the next steps.
function P.Collect()
	for i = #points, 1, -1 do
		points[i] = nil
	end
	for i = #lines, 1, -1 do
		lines[i] = nil
	end
	local cur = C.Current()
	if not cur then
		return points
	end
	for _, info in ipairs({ cur, unpack(cur.companions or {}) }) do
		Extras(info, (ns.StepText.Step(info, false)))
	end
	-- rule F9: while a goal step brought back beside the current step is open, the goal pin is that step's (the
	-- arrow leads there); the current step keeps its own symbol
	local lead = cur.lead and Goto(cur.lead, true)
	if lead then
		Add(lead, "pin", (ns.StepText.Step(cur.lead, false)))
	end
	local list = { cur }
	for _, n in ipairs(C.Upcoming(UI.Get("ahead") or 3)) do
		list[#list + 1] = n
	end
	for i, info in ipairs(list) do
		local t = Goto(info, i == 1)
		if t then
			local title = (ns.StepText.Step(info, false))
			if i == 1 and not lead then
				Add(t, "pin", title)
			end
			for _, el in ipairs(info.step or {}) do
				if el[1] == V.ACCEPT then
					Add(t, "giver", title)
					break
				elseif el[1] == V.TURNIN then
					Add(t, "turnin", title)
					break
				elseif SERVICE[el[1]] then
					Add(t, SERVICE[el[1]], title)
					break
				end
			end
		end
	end
	return points
end

function P.Points()
	return points
end

function P.Lines()
	return lines
end

-- World map provider -----------------------------------------------------------------------------------

local function PinMixin()
	local Pin = CreateFromMixins(MapCanvasPinMixin)
	function Pin:OnLoad()
		self.Icon = self:CreateTexture(nil, "ARTWORK")
		self.Icon:SetAllPoints()
		self:UseFrameLevelType("PIN_FRAME_LEVEL_AREA_POI")
	end
	function Pin:OnAcquired(x, y, kind, title)
		self.kind, self.title = kind, title
		local size = P.SIZE[kind] or 24
		self:SetSize(size, size)
		T.SetAtlas(self.Icon, kind)
		self:SetPosition(x, y)
	end
	-- The map wires OnEnter/OnLeave itself to these mixin methods (brain chapter 07 §4).
	function Pin:OnMouseEnter()
		if self.title and self.title ~= "" then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(self.title, T.RGB(HIGHLIGHT_FONT_COLOR))
			GameTooltip:Show()
		end
	end
	function Pin:OnMouseLeave()
		GameTooltip:Hide()
	end
	Pin.SetPassThroughButtons = function() end -- HereBeDragons workaround against a combat error
	return Pin
end

local function SetupMap()
	if provider or not WorldMapFrame then
		return false
	end
	local Pin = PinMixin()
	-- Pool as in HereBeDragons-Pins (brain chapter 07 pattern E): own pool under an own name, so
	-- AcquirePin does not look for an XML template of that name.
	local pool = CreateUnsecuredRegionPoolInstance and CreateUnsecuredRegionPoolInstance(P.TEMPLATE)
		or CreateFramePool("FRAME")
	pool.parent = WorldMapFrame:GetCanvas()
	pool.createFunc = function()
		local f = CreateFrame("Frame", nil, WorldMapFrame:GetCanvas())
		-- The map wires OnEnter/OnLeave to OnMouseEnter/OnMouseLeave only for a new pin that already takes
		-- mouse motion (MapCanvasMixin:AcquirePin, Blizzard_MapCanvas.lua forever); clicks go through.
		f:SetMouseMotionEnabled(true)
		f:SetMouseClickEnabled(false)
		return Mixin(f, Pin)
	end
	pool.resetFunc = function(_, pin)
		pin:Hide()
		pin:ClearAllPoints()
		pin.pinTemplate, pin.owningMap = nil, nil
	end
	pool.creationFunc, pool.resetterFunc = pool.createFunc, pool.resetFunc -- names before 11.x
	WorldMapFrame.pinPools[P.TEMPLATE] = pool

	provider = CreateFromMixins(MapCanvasDataProviderMixin)
	function provider:RemoveAllData()
		self:GetMap():RemoveAllPinsByTemplate(P.TEMPLATE)
	end
	function provider:RefreshAllData()
		Guard.Call("mappins", P.Draw, self:GetMap())
	end
	WorldMapFrame:AddDataProvider(provider)
	P.provider = provider
	return true
end

-- Paths (format 2 line) as Blizzard's line objects on one frame over the canvas; a point on another map
-- goes through world coordinates. Gold like the area ring.
local lineFrame, linePool = nil, {}
function P.DrawLines(map, shown)
	local used = 0
	if shown and #lines > 0 then
		local canvas = map:GetCanvas()
		if not lineFrame then
			lineFrame = CreateFrame("Frame", nil, canvas)
			lineFrame:SetAllPoints(canvas)
		end
		local w, h = canvas:GetWidth() or 0, canvas:GetHeight() or 0
		for _, ln in ipairs(lines) do
			local prev
			for k = 1, #ln.xy - 1, 2 do
				local x, y = ln.xy[k] / 100, ln.xy[k + 1] / 100
				if ln.map ~= shown then
					local t = Nav.FromMap(ln.map, x, y)
					x, y = nil, nil
					if t then
						x, y = Nav.MapXY(t, shown)
					end
				end
				if x and prev then
					used = used + 1
					local l = linePool[used] or lineFrame:CreateLine(nil, "OVERLAY")
					linePool[used] = l
					l:SetThickness(w * P.LINE)
					l:SetColorTexture(T.RGB(NORMAL_FONT_COLOR))
					l:SetAlpha(P.LINE_ALPHA)
					l:SetStartPoint("TOPLEFT", lineFrame, prev[1] * w, -prev[2] * h)
					l:SetEndPoint("TOPLEFT", lineFrame, x * w, -y * h)
					l:Show()
				end
				prev = x and { x, y } or nil
			end
		end
	end
	for i = used + 1, #linePool do
		linePool[i]:Hide()
	end
	return used
end

-- Draws every point that falls on the shown map.
function P.Draw(map)
	map:RemoveAllPinsByTemplate(P.TEMPLATE)
	if not UI.Get("pins") or UI.Paused() then
		P.DrawLines(map, nil)
		return
	end
	local shown = map:GetMapID()
	P.DrawLines(map, shown)
	if not shown then
		return
	end
	for _, p in ipairs(points) do
		local x, y = Nav.MapXY(p, shown)
		if x then
			map:AcquirePin(P.TEMPLATE, x, y, p.kind, p.title)
		end
	end
end

-- Minimap -----------------------------------------------------------------------------------------------

local function MiniShown()
	return UI.Get("pins") and UI.Get("minipins") and not UI.Paused() and points[1] ~= nil
end

local miniAcc = 0
local function MiniUpdate(_, elapsed)
	miniAcc = miniAcc + elapsed
	if miniAcc < P.MINI_EVERY then
		return
	end
	miniAcc = 0
	local goal = points[1]
	local pw, pn, inst = Nav.Player()
	local cont = goal and (goal.inst or Nav.Continent(goal.map))
	if not goal or not pw or cont ~= inst then
		mini.tex:SetAlpha(0)
		return
	end
	goal.inst = cont
	local radius = (C_Minimap and C_Minimap.GetViewRadius and C_Minimap.GetViewRadius()) or 233
	local dx, dy = (pw - goal.wx) / radius, (pn - goal.wy) / radius
	if UI.CVar("rotateMinimap") == "1" then
		local f = GetPlayerFacing() or 0
		local c, s = math.cos(f), math.sin(f)
		dx, dy = dx * c - dy * s, dx * s + dy * c
	end
	local d2 = dx * dx + dy * dy
	if d2 > 0.81 then -- float on the round edge
		local k = 0.9 / math.sqrt(d2)
		dx, dy = dx * k, dy * k
	end
	local w, h = Minimap:GetWidth() or 140, Minimap:GetHeight() or 140
	mini:ClearAllPoints()
	mini:SetPoint("CENTER", Minimap, "CENTER", dx * w / 2, -dy * h / 2)
	mini.tex:SetAlpha(1)
end

local function SetupMini()
	if mini or not Minimap then
		return
	end
	mini = CreateFrame("Frame", nil, Minimap)
	mini:SetSize(P.MINI_SIZE, P.MINI_SIZE)
	mini.tex = mini:CreateTexture(nil, "OVERLAY")
	mini.tex:SetAllPoints()
	T.SetAtlas(mini.tex, "minipin")
	mini:SetScript("OnUpdate", MiniUpdate)
	mini:Hide()
	P.mini = mini
end

-- Waypoints on the minimap ----------------------------------------------------------------------------

-- The waypoints still ahead of the current step: from the next one to the last (with the goal); a round trip
-- all of them, from the next one on; a patrol to its turn and back. Empty for a step without waypoints.
-- Returns the list, the step key and the progress it was made for (with the direction on a patrol).
function P.WayPoints()
	local cur = C.Current()
	cur = cur and cur.lead or cur -- rule F9: the goal step the arrow leads to
	local pts = cur and Nav.Points(cur)
	local out = {}
	if not (pts and pts.walk) then
		return out, cur and cur.key, nil
	end
	local n, from = #pts, Nav.progress[cur.key] or 1
	if pts.patrol then
		local back = Nav.dir[cur.key] == -1
		local a, b, step = from, back and 1 or n, back and -1 or 1
		for i = a, b, step do
			out[#out + 1] = pts[i]
		end
		for i = b - step, back and n or 1, -step do
			out[#out + 1] = pts[i]
		end
		return out, cur.key, back and -from or from
	elseif pts.loop then
		for i = 0, n - 1 do
			out[#out + 1] = pts[((from - 1 + i) % n) + 1]
		end
	else
		for i = from, n do
			out[#out + 1] = pts[i]
		end
	end
	return out, cur.key, from
end

-- A world point as minimap offset in parts of the radius (x right, y down), or nil on another continent.
local function Project(t, pw, pn, inst, radius, c, s)
	local cont = t.inst
	if cont == nil then
		cont = Nav.Continent(t.map) or false
		t.inst = cont
	end
	if not cont or cont ~= inst then
		return nil
	end
	local dx, dy = (pw - t.wx) / radius, (pn - t.wy) / radius
	if c then
		dx, dy = dx * c - dy * s, dx * s + dy * c
	end
	return dx, dy
end

-- The part of the segment a-b inside the circle of radius r around the centre, or nil.
function P.Clip(ax, ay, bx, by, r)
	local dx, dy = bx - ax, by - ay
	local a = dx * dx + dy * dy
	if a == 0 then
		return nil
	end
	local b = 2 * (ax * dx + ay * dy)
	local disc = b * b - 4 * a * (ax * ax + ay * ay - r * r)
	if disc <= 0 then
		return nil
	end
	local sq = math.sqrt(disc)
	local t0, t1 = math.max(0, (-b - sq) / (2 * a)), math.min(1, (-b + sq) / (2 * a))
	if t0 >= t1 then
		return nil
	end
	return ax + t0 * dx, ay + t0 * dy, ax + t1 * dx, ay + t1 * dy
end

local function Dot(i)
	local d = way.dots[i]
	if not d then
		d = way:CreateTexture(nil, "OVERLAY")
		T.SetAtlas(d, "waydot")
		way.dots[i] = d
	end
	return d
end

-- Dashes of the segment (pixels from the centre, y up); returns the dashes used so far.
local function Dashes(x0, y0, x1, y1, used)
	local len = math.sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2)
	local ux, uy = (x1 - x0) / len, (y1 - y0) / len
	local at = 0
	while at < len do
		local stop = math.min(at + P.WAY_DASH, len)
		used = used + 1
		local l = way.dashes[used]
		if not l then
			l = way:CreateLine(nil, "ARTWORK")
			l:SetThickness(P.WAY_LINE)
			l:SetColorTexture(T.RGB(NORMAL_FONT_COLOR))
			l:SetAlpha(P.WAY_ALPHA)
			way.dashes[used] = l
		end
		l:SetStartPoint("CENTER", way, x0 + ux * at, y0 + uy * at)
		l:SetEndPoint("CENTER", way, x0 + ux * stop, y0 + uy * stop)
		l:Show()
		at = stop + P.WAY_GAP
	end
	return used
end

-- Places dots and line for the player's position now.
function P.WayDraw()
	local cur = C.Current()
	cur = cur and cur.lead or cur -- rule F9: the goal step the arrow leads to
	local from = cur and (Nav.progress[cur.key] or 1)
	if cur and Nav.dir[cur.key] == -1 then
		from = -from
	end
	if cur and (cur.key ~= wayKey or from ~= wayFrom) then
		wayList, wayKey, wayFrom = P.WayPoints()
	end
	local dotsUsed, dashesUsed = 0, 0
	local pw, pn, inst = Nav.Player()
	if pw and #wayList > 0 then
		local radius = (C_Minimap and C_Minimap.GetViewRadius and C_Minimap.GetViewRadius()) or 233
		local c, s
		if UI.CVar("rotateMinimap") == "1" then
			local f = GetPlayerFacing() or 0
			c, s = math.cos(f), math.sin(f)
		end
		local hw, hh = (Minimap:GetWidth() or 140) / 2, (Minimap:GetHeight() or 140) / 2
		local edge2 = P.WAY_EDGE * P.WAY_EDGE
		local px, py = 0, 0 -- the line starts at the player
		for i, t in ipairs(wayList) do
			local x, y = Project(t, pw, pn, inst, radius, c, s)
			if not (x and y) then
				break
			end
			local a, b, e, f = P.Clip(px, py, x, y, P.WAY_EDGE)
			if a then
				dashesUsed = Dashes(a * hw, -b * hh, e * hw, -f * hh, dashesUsed)
			end
			local d2 = x * x + y * y
			if d2 <= edge2 or i == 1 then
				local dx, dy = x, y
				if d2 > edge2 then -- the next one floats on the round edge
					local k = P.WAY_EDGE / math.sqrt(d2)
					dx, dy = dx * k, dy * k
				end
				dotsUsed = dotsUsed + 1
				local d = Dot(dotsUsed)
				local size = i == 1 and P.WAY_NEXT or P.WAY_DOT
				d:SetSize(size, size)
				d:ClearAllPoints()
				d:SetPoint("CENTER", way, "CENTER", dx * hw, -dy * hh)
				d:Show()
			end
			px, py = x, y
		end
	end
	for i = dotsUsed + 1, #way.dots do
		way.dots[i]:Hide()
	end
	for i = dashesUsed + 1, #way.dashes do
		way.dashes[i]:Hide()
	end
	return dotsUsed, dashesUsed
end

local wayAcc = 0
local function WayUpdate(_, elapsed)
	wayAcc = wayAcc + elapsed
	if wayAcc < P.MINI_EVERY then
		return
	end
	wayAcc = 0
	P.WayDraw()
end

local function SetupWay()
	if way or not Minimap then
		return
	end
	way = CreateFrame("Frame", nil, Minimap)
	way:SetAllPoints(Minimap)
	way.dots, way.dashes = {}, {}
	way:SetScript("OnUpdate", WayUpdate)
	way:Hide()
	P.way = way
end

-- Blizzard navigation ----------------------------------------------------------------------------------

function P.BlizzardWaypoint()
	local goal = points[1]
	UI.OutOfCombat("waypoint", function()
		if not (UI.Get("blizzNav") and goal and not UI.Paused()) then
			if P.ownWaypoint and C_Map.ClearUserWaypoint then
				C_Map.ClearUserWaypoint()
			end
			P.ownWaypoint = nil
			return
		end
		if not (C_Map.CanSetUserWaypointOnMap and C_Map.CanSetUserWaypointOnMap(goal.map)) then
			return
		end
		local x, y = Nav.MapXY(goal, goal.map)
		if not x then
			return
		end
		local point = UiMapPoint.CreateFromCoordinates(goal.map, x, y)
		if C_Map.SetUserWaypoint(point) ~= false then
			P.ownWaypoint = true
			if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
				C_SuperTrack.SetSuperTrackedUserWaypoint(true)
			end
		end
	end)
end

-- Refresh -----------------------------------------------------------------------------------------------

function P.Refresh()
	if not M.IsActive("mappins") then
		return
	end
	Guard.Call("mappins", function()
		P.Collect()
		if provider then
			provider:RefreshAllData()
		end
		if mini then
			mini:SetShown(MiniShown())
		end
		if way then
			wayList, wayKey, wayFrom = P.WayPoints()
			way:SetShown(UI.Get("pins") and not UI.Paused() and #wayList > 0)
			if way:IsShown() then
				P.WayDraw()
			end
		end
		P.BlizzardWaypoint()
	end)
end

local function Init()
	SetupMap()
	SetupMini()
	SetupWay()
	for _, key in ipairs({ "pins", "minipins", "paused", "ahead", "blizzNav" }) do
		UI.OnChange(key, P, P.Refresh)
	end
end

M.Define("mappins", {
	requires = {
		funcs = { "C_Map.GetMapPosFromWorldPos", "C_Map.GetWorldPosFromMapPos", "CreateVector2D", "CreateFromMixins" },
	},
	optional = {
		funcs = {
			"CreateFramePool",
			"CreateUnsecuredRegionPoolInstance",
			"C_Minimap.GetViewRadius",
			"C_Map.CanSetUserWaypointOnMap",
			"C_Map.SetUserWaypoint",
			"C_Map.ClearUserWaypoint",
			"C_SuperTrack.SetSuperTrackedUserWaypoint",
			"UiMapPoint.CreateFromCoordinates",
		},
		events = { "ADDON_LOADED" },
	},
	init = Init,
	events = {
		ADDON_LOADED = function(_, _, name)
			if name == "Blizzard_WorldMap" and SetupMap() then
				P.Refresh()
			end
		end,
	},
})
