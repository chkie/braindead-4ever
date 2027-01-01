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

-- UI/StepText.lua: the words of the step window, built from step info (docs/ROUTE-RUNTIME.md) and the
-- client. Quest, item and zone names come from the client in the player's language (concept §2.10) and
-- are never stored; NPC names come from UI/NpcNames.lua (M4), also only in the client's language.
-- Steps in the infinitive (plan §Sprache Nr. 4). Pure text, no frames.
local _, ns = ...
local L, U, R = ns.L, ns.Util, ns.Routes
local V = R.VERB
local Num, Str = U.Num, U.Str

local ST = {
	EARLIER_SHOWN = 5, -- names in the list "skipped earlier" of the XP tooltip (chosen value)
}
ns.StepText = ST

-- Index of the sources bit field per verb (docs/ROUTE-FORMAT.md §Compiled form); status follows it.
local SRC_AT = {
	[1] = 3,
	[2] = 3,
	[3] = 3,
	[4] = 4,
	[5] = 6,
	[6] = 4,
	[7] = 2,
	[8] = 2,
	[9] = 2,
	[10] = 2,
	[11] = 3,
	[12] = 3,
	-- format 2 (docs/ROUTE-FORMAT.md §Compiled form 2)
	[V.LEARN] = 3,
	[V.USE] = 3,
	[V.CAST] = 3,
	[V.VENDOR] = 3,
	[V.DESTROY] = 3,
	[V.ABANDON] = 3,
	[V.BANK] = 4,
	[V.EQUIP] = 4,
	[V.STABLE] = 2,
	[V.DEATHSKIP] = 2,
	[V.DIALOG] = 3,
	[V.TARGET] = 3,
	[V.KILL] = 3,
	[V.SCAN] = 3,
	[V.LINE] = 4,
	[V.PIN] = 5,
	[V.TIMER] = 3,
	[V.HINT] = 3,
	[V.LINK] = 3,
	[V.AREA] = 3,
	[V.FLY] = 3,
	[V.SKILL] = 4,
	[V.REP] = 4,
	[V.JUMP] = 3,
	[V.CHOOSE] = 3,
	[V.DANGER] = 3,
	[V.TEXT] = 3,
}
ST.SRC_AT = SRC_AT
-- Order in texts. The game data projects show as one "open game data": the interface names no other addon
-- (owner 04.11.2026); credits and licences stay in NOTICE and CREDITS.md, as the licences ask.
local SOURCE_ORDER = { "att", "eglink", "polestar", "own", "plan", "route" }
local SOURCE_KEY = {
	polestar = "SRC_OPEN",
	att = "SRC_OPEN",
	eglink = "SRC_OPEN",
	own = "SRC_OWN",
	plan = "SRC_PLAN",
	route = "SRC_PLAN",
}

local function bit(v, b)
	return v % (b * 2) >= b
end

-- Quoted quest title; asks the client to load it when it is not cached yet.
function ST.Quest(q)
	local title = ns.Connect.Title(q) or (C_QuestLog.GetTitleForQuestID and Str(C_QuestLog.GetTitleForQuestID(q)))
	if not title then
		if C_QuestLog.RequestLoadQuestByID then
			C_QuestLog.RequestLoadQuestByID(q)
		end
		title = L.QUEST_FALLBACK:format(q)
	end
	return L.QUOTE:format(title)
end

function ST.MapName(map)
	local info = map and C_Map.GetMapInfo(map)
	return info and Str(info.name) or nil
end

-- Area name (dungeons): C_Map.GetAreaInfo(areaID) -> name.
function ST.Area(area)
	return area and C_Map.GetAreaInfo and Str(C_Map.GetAreaInfo(area)) or nil
end

function ST.Item(id)
	local name = C_Item.GetItemNameByID and Str(C_Item.GetItemNameByID(id))
	return name or L.ITEM_FALLBACK:format(id)
end

-- First open objective of a quest in the log: text without the counter, done, needed.
function ST.Objective(q)
	if not q or not Num(C_QuestLog.GetLogIndexForQuestID(q)) then
		return nil
	end
	local objs = C_QuestLog.GetQuestObjectives(q)
	if type(objs) ~= "table" or #objs == 0 then
		return nil
	end
	local pick = objs[#objs]
	for _, o in ipairs(objs) do
		if not o.finished then
			pick = o
			break
		end
	end
	local text = Str(pick.text)
	if text then
		text = text:gsub("^%s*%d+%s*/%s*%d+%s*", ""):gsub("[:%s]*%d+%s*/%s*%d+%s*$", "")
		if text == "" then
			text = nil
		end
	end
	return text, Num(pick.numFulfilled), Num(pick.numRequired), pick.finished == true
end

-- Zone of a step: target of its travel, else the map of its goto.
function ST.ZoneMap(info)
	local step = info and info.step
	if not step then
		return nil
	end
	local map
	for _, el in ipairs(step) do
		if el[1] == V.TRAVEL then
			return el[3]
		elseif el[1] == V.GOTO then
			map = el[2]
		end
	end
	return map
end

local TRAVEL_KEY = {
	"TRAVEL_WALK",
	"TRAVEL_FLY",
	"TRAVEL_BOAT",
	"TRAVEL_ZEPPELIN",
	"TRAVEL_AIRSHIP",
	"TRAVEL_TRAM",
	"TRAVEL_PORTAL",
	"TRAVEL_HEARTH",
}

-- Names from the client for format 2: spell, NPC (UI/NpcNames.lua), skill line, faction and standing.
function ST.Spell(id)
	local name = C_Spell and C_Spell.GetSpellName and Str(C_Spell.GetSpellName(id))
	return name or L.SPELL_FALLBACK:format(id)
end

function ST.NpcName(id)
	local names = ns.NpcNames
	local name = id and id > 0 and names and names.Name and names.Name(id) or nil
	return name
end

function ST.SkillLine(id)
	local info = C_SkillInfo and C_SkillInfo.GetSkillLineInfoByID and C_SkillInfo.GetSkillLineInfoByID(id)
	return type(info) == "table" and Str(info.name) or L.SKILL_FALLBACK:format(id)
end

function ST.Faction(id)
	local data = C_Reputation and C_Reputation.GetFactionDataByID and C_Reputation.GetFactionDataByID(id)
	return type(data) == "table" and Str(data.name) or L.FACTION_FALLBACK:format(id)
end

function ST.Standing(n)
	return Str(_G["FACTION_STANDING_LABEL" .. tostring(n)]) or tostring(n)
end

-- Text of a key of the route data (hint, menu answer), nil without one.
function ST.Text(key)
	return ns.Connect.Text(key)
end

-- Name of the quest giver or turn-in NPC (M4), nil while the client language has none.
local function Npc(kind, q)
	local names = ns.NpcNames
	return names and names[kind](q) or nil
end
ST.Npc = Npc

-- Text of one element; prev = the NPC the step named just before, so "turn in to X, accept from X"
-- names X once; who = name of the step's target NPC (innkeeper, flight master, trainer) or nil. Returns text,
-- done, needed, questID, NPC named.
local function Phrase(el, withObjective, prev, who)
	local v = el[1]
	if v == V.ACCEPT or v == V.TURNIN then
		local accept = v == V.ACCEPT
		local npc = Npc(accept and "Giver" or "TurnIn", el[2])
		if npc and npc ~= prev then
			return (accept and L.STEP_ACCEPT_FROM or L.STEP_TURNIN_TO):format(ST.Quest(el[2]), npc), nil, nil, nil, npc
		end
		return (accept and L.STEP_ACCEPT or L.STEP_TURNIN):format(ST.Quest(el[2])), nil, nil, nil, npc
	elseif v == V.COMPLETE then
		local text, have, need = nil, nil, nil
		if withObjective then
			text, have, need = ST.Objective(el[2])
		end
		if text then
			return L.STEP_OBJECTIVE:format(ST.Quest(el[2]), text), have, need, el[2]
		end
		return L.STEP_COMPLETE:format(ST.Quest(el[2])), nil, nil, el[2]
	elseif v == V.COLLECT then
		return L.STEP_COLLECT:format(el[3], ST.Item(el[2]))
	elseif v == V.TRAVEL then
		local zone = ST.MapName(el[3]) or L.ZONE_FALLBACK
		if el.arrive == "fly" then
			return L.ARRIVE_FLY:format(zone) -- the way to the start of the route (Runtime2 rule E3)
		elseif el.arrive == "cross" then
			return L.ARRIVE_CROSS:format(zone)
		end
		return L[TRAVEL_KEY[el[2]] or "TRAVEL_WALK"]:format(zone)
	elseif v == V.HS then
		return L.STEP_HS
	elseif v == V.SETHOME then
		-- who and where (owner 23.12.2026: "go to the inn, to NPC XY, set your hearthstone there"); the area in
		-- brackets, because German client names carry their article ("Das Basislager von Grom'gol")
		local area = ST.Area(el.area)
		local text = who and L.STEP_SETHOME_AT:format(who) or L.STEP_SETHOME
		return area and L.STEP_PLACE:format(text, area) or text
	elseif v == V.FP then
		local node = ST.FlightPoint(el.node)
		if who and node then
			return L.STEP_FP_AT:format(node, who)
		end
		return node and L.STEP_FP_NODE:format(node) or L.STEP_FP
	elseif v == V.TRAIN then
		return who and L.STEP_TRAIN_AT:format(who) or L.STEP_TRAIN
	elseif v == V.XP then
		if el.pts then
			return L.STEP_XP_PTS:format(el[2], el.pts)
		end
		return L.STEP_XP:format(el[2])
	elseif v == V.NOTE then
		return Str(el[2])
	end
	return ST.Phrase2(el)
end

-- Elements of format 2 (docs/ROUTE-FORMAT.md §Compiled form 2). Line, pin, link, jump and menu answers
-- have no text line: the map shows line and pin, the window shows the answers as buttons.
local BANK_KEY = { "STEP_BANK_TAKE", "STEP_BANK_PUT" }
function ST.Phrase2(el)
	local v = el[1]
	local npc
	if v == V.LEARN then
		return L.STEP_LEARN:format(ST.Spell(el[2]))
	elseif v == V.USE then
		return L.STEP_USE:format(ST.Item(el[2]))
	elseif v == V.CAST then
		return L.STEP_CAST:format(ST.Spell(el[2]))
	elseif v == V.VENDOR then
		npc = ST.NpcName(el[2])
		return npc and L.STEP_VENDOR_AT:format(npc) or L.STEP_VENDOR
	elseif v == V.DESTROY then
		return L.STEP_DESTROY:format(ST.Item(el[2]))
	elseif v == V.ABANDON then
		return L.STEP_ABANDON:format(ST.Quest(el[2]))
	elseif v == V.BANK then
		local names = {}
		for _, id in ipairs(type(el[3]) == "table" and el[3] or {}) do
			names[#names + 1] = ST.Item(id)
		end
		return L[BANK_KEY[el[2]] or "STEP_BANK_PUT"]:format(ST.List(names))
	elseif v == V.EQUIP then
		return L.STEP_EQUIP:format(ST.Item(el[2]))
	elseif v == V.STABLE then
		return L.STEP_STABLE
	elseif v == V.DEATHSKIP then
		return L.STEP_DEATHSKIP
	elseif v == V.DIALOG then
		npc = ST.NpcName(el[2])
		return npc and L.STEP_DIALOG_AT:format(npc) or L.STEP_DIALOG
	elseif v == V.TARGET then
		return nil -- arrow and automation use it; the step text names the NPC where the step needs it (owner 23.12.2026)
	elseif v == V.KILL then
		return L.STEP_KILL:format(ST.NpcName(el[2]) or L.MOB_FALLBACK)
	elseif v == V.SCAN then
		return L.STEP_SCAN:format(ST.NpcName(el[2]) or L.NPC_FALLBACK)
	elseif v == V.TIMER then
		return L.STEP_TIMER:format(el[2] or 0)
	elseif v == V.HINT then
		return ST.Text(el[2])
	elseif v == V.AREA then
		return L.STEP_AREA:format(ST.Area(el[2]) or L.ZONE_FALLBACK)
	elseif v == V.FLY then
		local to = ST.FlightPoint(el[2])
		return to and L.STEP_FLY_TO:format(to) or L.STEP_FLY
	elseif v == V.SKILL then
		return L.STEP_SKILL:format(ST.SkillLine(el[2]), el[3] or 0)
	elseif v == V.REP then
		return L.STEP_REP:format(ST.Faction(el[2]), ST.Standing(el[3]))
	end
end

-- Short name of a flight point ("Orgrimmar" of "Orgrimmar, Durotar"), nil when the client cannot tell.
function ST.FlightPoint(node)
	local name = node and ns.Route and ns.Route.FlightName and ns.Route.FlightName(node)
	return name and (name:match("^(.-),") or name) or nil
end

-- Placeholders of our step texts in the client's language: quest, item, spell and area by ID, an NPC or creature
-- by ID (UI/NpcNames.lua) else its label, a name without ID as its label, a warning in red.
function ST.Resolve(text)
	text = text:gsub("{quest:(%d+)}", function(q)
		return ST.Quest(tonumber(q))
	end)
	text = text:gsub("{item:(%d+)}", function(i)
		return ST.Item(tonumber(i))
	end)
	text = text:gsub("{spell:(%d+)}", function(s)
		return ST.Spell(tonumber(s))
	end)
	text = text:gsub("{area:(%d+)}", function(a)
		return ST.Area(tonumber(a)) or L.ZONE_FALLBACK
	end)
	text = text:gsub("{%a+:(%d+)|([^}]*)}", function(id, label)
		return ST.NpcName(tonumber(id)) or label
	end)
	text = text:gsub("{%a+|([^}]*)}", "%1")
	text = text:gsub("{warn}(.-){/warn}", function(w)
		return ns.Theme.Wrap(RED_FONT_COLOR, w)
	end)
	return text
end

-- Quests with a part (accept, objective, item, abandon, turn-in) among the elements of a step.
local QUEST_PART = { [V.ACCEPT] = true, [V.COMPLETE] = true, [V.TURNIN] = true, [V.ABANDON] = true }
local function ShownQuests(step)
	local out = {}
	for _, el in ipairs(step) do
		if QUEST_PART[el[1]] then
			if type(el[2]) == "number" then
				out[el[2]] = true
			end
			for _, q in ipairs(type(el.any) == "table" and el.any or {}) do
				out[q] = true
			end
		elseif el[1] == V.COLLECT and el.quest then
			out[el.quest] = true
		end
	end
	return out
end

-- Our step text (owner 26.12.2026: in the German client it takes the place of the line the elements build, the
-- quest counter stays): its lines in the client's language, nil when the step has no text element or the client's
-- language no text for one of them. A line with quests drops once none of them has a part left among the shown
-- elements; a line with flytime gets the flight time of the step's flight.
local function Own(info, step)
	local lines, had, present, fly = {}, false, nil, nil
	for _, el in ipairs(step) do
		if el[1] == V.FLY then
			fly = el[2]
		end
	end
	for _, el in ipairs(step) do
		if el[1] == V.TEXT then
			had = true
			local text = ST.Text(el[2])
			if not text then
				return nil
			end
			local keep = el.quests == nil
			if not keep then
				present = present or ShownQuests(step)
				for _, q in ipairs(el.quests) do
					keep = keep or present[q] == true
				end
			end
			if keep then
				text = ST.Resolve(text)
				local secs = el.flytime and fly and ns.FlightTime and ns.FlightTime.Seconds(info.key, fly)
				if secs then
					text = L.STEP_FLY_TIME:format(text, ST.Duration(secs))
				end
				lines[#lines + 1] = text
			end
		end
	end
	return had and lines or nil
end
ST.Own = Own

-- Text of a step and the counter of its first open objective: text, done, needed, questID. With withObjective
-- (step window: current step and companions) our step text stands in place of the phrases where the client's
-- language has one, one line each, the first open objective below it; the preview list, map pins and the way to
-- the route keep the phrases.
function ST.Step(info, withObjective)
	local step = info and (info.shown or info.step)
	if not step then
		return ""
	end
	local own = withObjective and not info.arrival and Own(info, step)
	if own then
		local have, need, quest
		for _, el in ipairs(step) do
			if el[1] == V.COMPLETE then
				local text, h, n = ST.Objective(el[2])
				if text then
					own[#own + 1] = text
					have, need, quest = h, n, el[2]
					break
				end
			end
		end
		if #own > 0 then
			return table.concat(own, "\n"), have, need, quest
		end
	end
	local parts, have, need, quest, npc = {}, nil, nil, nil, nil
	local who
	for _, el in ipairs(info.step or step) do
		if el[1] == V.TARGET and not who then
			who = ST.NpcName(el[2])
		end
	end
	for _, el in ipairs(step) do
		local text, h, n, q, named = Phrase(el, withObjective, npc, who)
		npc = named
		if el[1] == V.FLY and ns.FlightTime then
			local secs = ns.FlightTime.Seconds(info.key, el[2])
			text = secs and L.STEP_FLY_TIME:format(text, ST.Duration(secs)) or text
		end
		if text then
			parts[#parts + 1] = text
			if n and not need then
				have, need, quest = h, n, q
			end
		end
	end
	if #parts == 0 then
		local fallback = ""
		for _, el in ipairs(step) do
			if el[1] == V.GOTO then
				fallback = L.STEP_GOTO
			elseif el[1] == V.CHOOSE and fallback == "" then
				fallback = L.STEP_CHOOSE
			end
		end
		parts[1] = fallback
	end
	local text = table.concat(parts, L.JOIN)
	local a = info.arrival
	if a then
		-- name both flight points where the client lists them (owner 23.12.2026: "flieg nach Ashenvale" in Ashenvale)
		local from, to = ST.FlightPoint(a.origin), ST.FlightPoint(a.node)
		if a.kind == "fly" and from and to then
			text = L.ARRIVE_FLY_FROM:format(from, to)
		elseif a.kind == "fly" and to then
			text = L.ARRIVE_FLY_TO:format(to)
		end
		text = L.ARRIVE_HEAD:format(ST.MapName(a.map) or L.ZONE_FALLBACK, text)
	end
	return text, have, need, quest
end

-- Short title of a step for the arrow and TomTom (owner 23.12.2026: under the arrow only a short hint): the place
-- of an arrival, else the NPC of the first open accept, turn-in, vendor, talk or target, else the first quest of the
-- step, else the goal of a travel; "" without one, then the arrow shows only the distance.
function ST.Short(info)
	local step = info and (info.shown or info.step)
	if not step then
		return ""
	end
	local a = info.arrival
	if a then
		return ST.FlightPoint(a.node) or ST.MapName(a.map) or ""
	end
	local quest, zone
	for _, el in ipairs(step) do
		local v = el[1]
		local npc
		if v == V.ACCEPT or v == V.TURNIN then
			npc = Npc(v == V.ACCEPT and "Giver" or "TurnIn", el[2])
			quest = quest or ST.Quest(el[2])
		elseif v == V.VENDOR or v == V.DIALOG or v == V.TARGET then
			npc = ST.NpcName(el[2])
		elseif v == V.COMPLETE and not quest then
			quest = ST.Quest(el[2])
		elseif v == V.TRAVEL and not zone then
			zone = ST.MapName(el[3])
		elseif v == V.FLY and not zone then
			zone = ST.FlightPoint(el[2])
		end
		if npc then
			return npc
		end
	end
	return quest or zone or ""
end

-- Zone name of the header: the step's zone, else the player's map.
function ST.HeaderZone(info)
	return ST.MapName(ST.ZoneMap(info)) or ST.MapName(Num(C_Map.GetBestMapForUnit("player"))) or ""
end

-- "Step 4/48 • Elwynn Forest": the step's place among the steps of its module. The number
-- stands first, so a narrow window cuts the zone name and never the number a tester reports (owner 01.01.2027).
function ST.Header(info)
	local zone = ST.HeaderZone(info)
	if not info then
		return zone
	end
	return L.HEADER:format(info.at or info.index, info.of or info.total, zone)
end

-- "Westfall • 42 yd": place (zone of the target) and distance. The NPC stands in the step text (M4) and
-- the route data has no place text, so when the target lies in the zone the header already names, the
-- line says only how far it is ("Orgrimmar • 48" repeated the header, Welle 5d Q3).
function ST.Detail(target, dist, zone)
	local place = target and ST.MapName(target.map)
	if place and place == zone then
		return dist and L.DETAIL_DIST:format(ns.Theme.Distance(dist)) or ""
	end
	if place and dist then
		return L.DETAIL:format(place, ns.Theme.Distance(dist))
	end
	return place or ""
end

local function SourceNames(bits)
	local names, seen = {}, {}
	for _, key in ipairs(SOURCE_ORDER) do
		local name = L[SOURCE_KEY[key]]
		if bit(bits, R.SOURCE[key]) and not seen[name] then
			seen[name] = true
			names[#names + 1] = name
		end
	end
	return names
end

-- "A, B and C"
function ST.List(names)
	if #names <= 1 then
		return names[1] or ""
	end
	return table.concat(names, ", ", 1, #names - 1) .. L.LIST_AND .. names[#names]
end

local EL_LABEL = {
	[V.ACCEPT] = "TT_GIVER",
	[V.COMPLETE] = "TT_OBJECTIVE",
	[V.TURNIN] = "TT_TURNIN",
	[V.COLLECT] = "TT_ITEM",
	[V.GOTO] = "TT_PLACE",
	[V.TRAVEL] = "TT_TRAVEL",
	[V.XP] = "TT_LEVEL",
}

-- Origin tooltip of a step: title, lines (concept §2.2: source and status of each value).
function ST.Origin(info)
	local step = info.step or {}
	local title
	for _, el in ipairs(step) do
		if el[1] == V.ACCEPT or el[1] == V.COMPLETE or el[1] == V.TURNIN then
			title = ST.Quest(el[2])
			break
		end
	end
	local lines, seen = {}, {}
	for _, el in ipairs(step) do
		local at = SRC_AT[el[1]]
		local bits, status = at and el[at], at and el[at + 1]
		if type(bits) == "number" then
			local label = L[EL_LABEL[el[1]] or "TT_HINT"]
			local line = L.TT_LINE:format(
				label,
				ST.List(SourceNames(bits)),
				status == R.STATUS.CONFIRMED and L.ST_CONFIRMED or L.ST_UNCONFIRMED
			)
			if not seen[line] then
				seen[line] = true
				lines[#lines + 1] = line
			end
		end
	end
	return title or ST.Step(info, false), L.TT_STEP:format(info.at or info.index, info.of or info.total), lines
end

-- "Provisional" tooltip of a module: own runs and the union of its sources.
function ST.Provisional(module, runs)
	local bits = 0
	for _, step in ipairs(module and module.steps or {}) do
		for _, el in ipairs(step) do
			local at = SRC_AT[el[1]]
			local b = at and el[at]
			if type(b) == "number" then
				for _, key in ipairs(SOURCE_ORDER) do
					local v = R.SOURCE[key]
					if bit(b, v) and not bit(bits, v) then
						bits = bits + v
					end
				end
			end
		end
	end
	return L.PROV_TEXT:format(runs or 0, ST.List(SourceNames(bits)))
end

-- XP line: "Level 3 • 620 XP to go • this step +260 XP"; numbers in white.
function ST.XP(b)
	if not b then
		return nil
	end
	local W = function(v)
		return ns.Theme.Wrap(HIGHLIGHT_FONT_COLOR, v)
	end
	local word = XP or "XP"
	local parts = { L.XP_LEVEL:format(W(b.level)) } -- XP_TOGO and XP_STEP hold number and "EP" together (Q5)
	if not b.stopped then
		parts[#parts + 1] = L.XP_TOGO:format(W(ns.Theme.Number(b.toLevel)), word)
		local s = b.step
		if s and s.xp and s.xp > 0 then
			local n = ns.Theme.Number(s.xp)
			if s.source ~= "log" then
				n = L.ABOUT:format(n)
			end
			parts[#parts + 1] = L.XP_STEP:format(W(n), word)
		end
	end
	return table.concat(parts, L.SEP)
end

-- Level notice of format 2: the character's level, the level the route plans here and the advice for behind or
-- ahead.
function ST.LevelGap(gap)
	if not gap or not gap.level or not gap.planned then
		return nil
	end
	local key = gap.kind == "ahead" and "LEVEL_AHEAD" or gap.kind == "behind" and "LEVEL_BEHIND" or nil
	return key and L[key]:format(gap.level, gap.planned) or nil
end

-- Dungeon question of format 2, with the gap to the planned level when there is one.
function ST.DungeonAsk(question, area)
	local gap = question and question.gap
	if gap and gap.kind == "ahead" then
		return L.DUNGEON_ASK_AHEAD:format(area, gap.levels)
	elseif gap and gap.kind == "behind" then
		return L.DUNGEON_ASK_BEHIND:format(area, gap.levels)
	end
	return L.DUNGEON_ASK:format(area)
end

-- "1 h 25 min", "25 min", "under 1 min".
function ST.Duration(seconds)
	local m = math.floor((tonumber(seconds) or 0) / 60 + 0.5)
	if m < 1 then
		return L.TIME_LESS
	elseif m < 60 then
		return L.TIME_M:format(m)
	end
	return L.TIME_HM:format(math.floor(m / 60), m % 60)
end

-- Tooltip of the XP line (Welle 5b, owner guideline 7): planned level of this step against the
-- character's level, then the quests the route passed on entry. Returns title and a list of
-- { text, gold } lines.
function ST.XPTip(info, b, earlier)
	local lines = {}
	local function add(text, gold)
		lines[#lines + 1] = { text = text, gold = gold }
	end
	local level = b and b.level
	if info and info.lv then
		add(L.TT_PLAN_LEVEL:format(info.lv))
		if level then
			local d = level - info.lv
			local dev = d == 0 and L.DEV_ON
				or d == 1 and L.DEV_ABOVE_1
				or d > 1 and L.DEV_ABOVE_N:format(d)
				or d == -1 and L.DEV_BELOW_1
				or L.DEV_BELOW_N:format(-d)
			add(L.TT_OWN_LEVEL:format(level, dev))
		end
	end
	-- Quests the route passed on entry although they were not done (Welle 7, Polestar #86): the
	-- number, then the first EARLIER_SHOWN names.
	local skipped = earlier and #earlier or 0
	if skipped > 0 then
		add(skipped == 1 and L.TT_EARLIER_1 or L.TT_EARLIER_N:format(skipped), true)
		for i = 1, math.min(skipped, ST.EARLIER_SHOWN) do
			add(ST.Quest(earlier[i]))
		end
		if skipped > ST.EARLIER_SHOWN then
			add(L.TT_MORE:format(skipped - ST.EARLIER_SHOWN))
		end
	end
	return L.TT_XP_TITLE, lines
end

-- "The route falls short of Westfall …" when the route to the next zone does not reach its level.
-- Without a name for the zone (the client does not know the map) the sentence names no zone instead of
-- a placeholder (Welle 5d, M8: "bis ?").
-- Only near the zone end (owner 2026-11-05): at level 1 the balance counts only hand-in XP of the whole
-- zone and converts the rest into enemies of the current level, which overstated the grinding many
-- times. Near the end the quest kills are behind the player and the current level is the one he grinds at.
ST.REACH_STEPS = 5 -- chosen: shown from this many steps before the zone end
ST.REACH_LEVELS = 2 -- chosen: or from this many levels below the level planned for the next zone
function ST.Reach(b)
	local z = b and b.zone
	if not z or z.enough ~= false or not z.shortfall or z.shortfall <= 0 then
		return nil
	end
	local near = (z.stepsLeft and z.stepsLeft <= ST.REACH_STEPS)
		or (z.nextLevel and b.level and b.level >= z.nextLevel - ST.REACH_LEVELS)
	if not near then
		return nil
	end
	local shortfall, kills = ns.Theme.Number(z.shortfall), ns.Theme.Number(z.kills or 0)
	local zone = ST.MapName(z.nextMap)
	if not zone then
		return L.REACH_NEXT:format(shortfall, kills, tostring(b.level))
	end
	return L.REACH:format(zone, shortfall, kills, tostring(b.level))
end

-- Replanning question (Welle 7): "You are 3 levels above the plan. Adjust the route?" or the switch
-- point "Wetlands fits your level better (planned from level 20). Go there next?".
function ST.Offer(o)
	if o.kind == "class" then
		return L.CLASS_ASK:format(ST.MapName(o.map) or L.ZONE_FALLBACK)
	elseif o.kind == "ready" then
		-- level hint (ME-1106): quest, giver and place; the giver only when the client knows the name
		local npc = o.quest and Npc("Giver", o.quest)
		local zone = ST.MapName(o.map) or L.ZONE_FALLBACK
		if npc then
			return L.READY_ASK_NPC:format(ST.Quest(o.quest), npc, zone)
		end
		return L.READY_ASK:format(ST.Quest(o.quest), zone)
	elseif o.kind == "opt" then
		local n = o.quests and #o.quests or 0
		return n == 1 and L.OPT_ASK_1 or L.OPT_ASK_N:format(n)
	elseif o.kind == "later" then
		local n = o.classes or (o.quests and #o.quests) or 0
		return n == 1 and L.LATER_ASK_1 or L.LATER_ASK_N:format(n)
	end
	if o.kind == "switch" then
		local c = o.choice or {}
		local text = L.SWITCH_ASK:format(ST.MapName(c.map) or L.ZONE_FALLBACK, c.plan or 0)
		if c.gain and c.gain >= 60 then
			text = text .. " " .. L.SWITCH_GAIN:format(ST.Duration(c.gain))
		end
		return text
	end
	return L.OVER_ASK:format(o.gap or 0)
end

-- Status line after "adjust": how many quests were left out.
function ST.Adjusted(n)
	return n == 1 and L.ADJUSTED_1 or L.ADJUSTED_N:format(n)
end

-- Right-click menu: "Undo: checked off “Wolves …”".
function ST.Undo(act)
	if not act then
		return L.UNDO
	end
	local fmt = L["ACT_" .. tostring(act.kind)]
	if act.kind == "unknown" or not fmt or fmt == "ACT_" .. tostring(act.kind) then
		return L.UNDO
	end
	if
		act.kind == "back"
		or act.kind == "adjust"
		or act.kind == "switch"
		or act.kind == "takelater"
		or act.kind == "optional"
	then
		return L.UNDO_ACTION:format(fmt)
	end
	return L.UNDO_ACTION:format(fmt:format(act.quest and ST.Quest(act.quest) or ""))
end
