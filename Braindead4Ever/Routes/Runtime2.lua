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

-- Routes/Runtime2.lua: the logic behind the step window for routes in format 2 (version 1, Horde 1 to 60).
-- Pure Lua: the client state comes in through a world table, so the offline tests run the same code.
-- Rules: docs/ROUTE-RUNTIME.md §Format 2.
--
-- * The route is one line. From the saved anchor it moves forward over every step that is done, skipped or
--   that falls away; a step is decided at its place: when the route reaches it and one of its conditions
--   does not hold, or every quest part falls away, it is passed and stays behind.
-- * Quest parts fall away by themselves: an accept of a quest in the log, handed in or whose prerequisite
--   is not handed in; a turn-in, objective, item or abandon of a quest that is not in the log (a quest the
--   route never accepts begins at its turn-in and falls away only once handed in).
-- * Companion steps (until=, pin, opt without counted parts) run beside the current step until their
--   target is done or their own parts are; they never hold the route.
-- * Dungeons: the first step with a dungeon condition without an answer asks "with or without".
-- * Quest state is never saved: it comes from the server each time.
local _, ns = ...
local R = ns.Routes
local V = R.VERB
local XP = ns.XP

local RT = {}
RT.__index = RT
ns.Runtime2 = RT

RT.UNDO_MAX = 20
RT.LOOKAHEAD = 3 -- an event (flight path, hearthstone, trainer, landing) counts for the next 3 open steps too
RT.FLY_RADIUS = 60 -- yards around the flight point that count as landed after a /reload in the air
-- a hearthstone counts once the character left the place of the cast by HS_MOVED yards (or another instance or map)
-- or HS_WAIT seconds passed: UNIT_SPELLCAST_SUCCEEDED comes before the move
RT.HS_MOVED = 100
RT.HS_WAIT = 15
RT.ORIGIN_RADIUS = 30 -- yards from a flight step's place to the flight point it starts from (chosen value)
RT.VENDOR_BACK = 3 -- steps before the current one that may still be the merchant step (RT:Services, chosen value)
RT.ENTRY_DONE = 0.5 -- share of the turn-ins up to the target a jump at login or level-up needs (chosen value)
-- Level notice (owner 20.12.2026): a character this many levels under the level the route plans at the current
-- step falls behind it, this many over it runs ahead. The planned level runs evenly through the module's level
-- band (lo + (hi - lo) * position / steps, as the walk of the workshop). No notice where the route plans less than
-- GAP_FROM (start areas without a dungeon) and none at the level cap.
RT.GAP_BEHIND = 3
RT.GAP_AHEAD = 3
RT.GAP_FROM = 10
RT.MAX_LEVEL = 60
-- Entry (owner 22.12.2026, rule E1): a quest the character has not taken that the game shows grey at its level falls
-- away at the entry. A step or element whose class list names at most this many classes is bound to them (class
-- quests stay); a filter "class=!MAGE" lists 7 or 8 classes (measured 22.12.2026 over Data_Horde: 1 to 6 or 7 to 8).
RT.CLASS_BOUND = 6
-- Arrival (owner 22.12.2026, rule E3): from the entry until walking is the quickest way to the first place of the
-- route, and whenever the current step lies on another continent, the window shows the way there. Chosen values;
-- they only weigh walking against flying, they do not decide whether the character gets there.
RT.ARRIVAL_KEY = "_anreise"
RT.WALK = 7 -- yards per second on foot
RT.RIDE = 11.2 -- yards per second on a mount (60 % faster), from RIDE_LEVEL on
RT.RIDE_LEVEL = 40
RT.FLIGHT_EXTRA = 45 -- seconds a flight costs beyond its legs: flight master, take-off, landing
RT.CROSS_SECONDS = 300 -- seconds for a zeppelin or ship, with the wait
RT.RIDE_MIN = 4000 -- yards between departure and landing from which a zone change on one continent is a ride
-- (measured 22.12.2026 over the Horde route: the zeppelin Tirisfal to Stranglethorn 14,241, zone changes on foot at
-- most 2,488)
RT.ARRIVAL_GAIN = 60 -- seconds a flight must save over walking
RT.ARRIVAL_LOOK = 5 -- open steps after the current one whose place can be the goal (a step without a goto)
RT.ARRIVAL_ORIGINS = 3 -- nearest flight points the arrival weighs as the start of a flight

local HEARTHSTONE = 6948

-- Condition codes (docs/ROUTE-FORMAT.md §Compiled form 2).
local C = {
	LOG = 1,
	DONE = 2,
	COMPLETE = 3,
	OPEN = 4,
	LEVEL = 5,
	ZONE = 6,
	AREA = 7,
	ITEM = 8,
	GEAR = 9,
	MONEY = 10,
	COOLDOWN = 11,
	AURA = 12,
	HOME = 13,
	SKILL = 14,
	REP = 15,
	DUNGEON = 16,
	RULES = 17,
	REALM = 18,
	PLAY = 19,
	PHASE = 20,
	SPELL = 21,
	PICKED = 22,
	FLIGHT = 23,
	WORTH = 24,
}
RT.COND = C

-- Fixed values of version 1 (decision sheet EB-1219): auction house on, self-found, group version, hardcore
-- rules and realm off; a phase step applies when its range reaches PHASE.
RT.PLAY = { [1] = true, [2] = false, [3] = false }
RT.HARDCORE = false
RT.PHASE = 4

local QUEST = { [V.ACCEPT] = true, [V.COMPLETE] = true, [V.TURNIN] = true, [V.ABANDON] = true }
-- Counted elements: the step waits for them (docs/ROUTE-FORMAT.md, column "counted").
local COUNTED = {
	[V.ACCEPT] = true,
	[V.COMPLETE] = true,
	[V.TURNIN] = true,
	[V.COLLECT] = true,
	[V.TRAVEL] = true,
	[V.HS] = true,
	[V.SETHOME] = true,
	[V.FP] = true,
	[V.TRAIN] = true,
	[V.XP] = true,
	[V.LEARN] = true,
	[V.DESTROY] = true,
	[V.ABANDON] = true,
	[V.BANK] = true,
	[V.EQUIP] = true,
	[V.AREA] = true,
	[V.FLY] = true,
	[V.SKILL] = true,
	[V.REP] = true,
	[V.CHOOSE] = true,
}
-- Elements done by an event the runtime sees (RT:MarkEvent).
local EVENT = { [V.HS] = true, [V.SETHOME] = true, [V.FP] = true, [V.TRAIN] = true, [V.FLY] = true }

local function copy(t)
	local c = {}
	for k, v in pairs(t or {}) do
		c[k] = v
	end
	return c
end

local function noop() end

local function compare(op, a, b)
	if op == 1 then
		return a < b
	elseif op == 2 then
		return a <= b
	elseif op == 3 then
		return a == b
	elseif op == 4 then
		return a >= b
	elseif op == 5 then
		return a > b
	end
	return false
end
RT.Compare = compare

-- Quest IDs of a quest element: the "any" list or the one quest.
local function questsOf(el)
	return el.any or { el[2] }
end

-- Key of a dungeon answer: the area ID, "<area>.<part>" for dungeons that share one area.
local function dungeonKey(c)
	return c[3] and (c[2] .. "." .. c[3]) or tostring(c[2])
end
RT.DungeonKey = dungeonKey

-- steps: { { module = key, step = compiled step } } of one race and class (Routes.Steps, which already
-- dropped modules and steps whose filter does not apply). quests: compiled quest facts { [q] = { level,
-- xp, { groups } } }. world: client state (docs/ROUTE-RUNTIME.md). saved: per-character table, changed in
-- place. opts: race, class, modules (compiled modules), all (every compiled module of the faction, for the
-- quests the route never accepts), nodes (flight point positions { [node] = { instance, west, north } }),
-- maps ({ [uiMap] = instance } of the goto points), legs (flight legs, Routes/Data_Flights.lua) and all (every module
-- of the faction).
function RT.New(steps, quests, world, saved, opts)
	opts = opts or {}
	for _, f in ipairs({
		"marks",
		"open",
		"dungeon",
		"picked",
		"kept",
		"flights",
		"undo",
		"gap",
		"dropped",
		"paired",
		"pairReady",
	}) do
		saved[f] = type(saved[f]) == "table" and saved[f] or {}
	end
	local self = setmetatable({
		world = world,
		quests = quests or {},
		saved = saved,
		modules = opts.modules or {},
		nodes = opts.nodes or {},
		legs = opts.legs or {}, -- flight legs { ["a>b"] = seconds } (the arrival, rule E3)
		allModules = opts.all or opts.modules or {},
		maps = opts.maps or {},
		race = opts.race,
		class = opts.class,
		steps = {},
		index = {},
		notify = noop,
		firstTurnin = {}, -- questID -> index of its first turn-in in this route
		accepts = {}, -- questID -> list of indices that accept it
		groupHint = {}, -- questID -> true: accepted in a step with the hint "gruppe-spaeter" (case 2)
		manual = {}, -- questID -> true: an accept of the faction's route says `manual`; the automation never takes it
		modPos = {}, -- module -> { [step id] = position from 0, n = steps of the module }
	}, RT)
	for key, m in pairs(self.modules) do
		local pos = { n = type(m.steps) == "table" and #m.steps or 0 }
		for j, st in ipairs(type(m.steps) == "table" and m.steps or {}) do
			if st.id ~= nil then
				pos[st.id] = j - 1
			end
		end
		self.modPos[key] = pos
	end
	local race, class = opts.race, opts.class
	local function fits(t)
		if not (t.r or t.c or t.alt) or not race then
			return true
		end
		return R.Applies(t, race, class)
	end
	local byModule = {} -- module -> { id -> index }
	local order = {} -- module -> list of indices in route order
	for i, entry in ipairs(steps) do
		local data = entry.step
		local s = {
			key = entry.module .. "/" .. data.id,
			module = entry.module,
			id = data.id,
			i = i,
			data = data,
			els = {},
			conds = {},
			quests = {},
			has = {},
		}
		s.condQuests = {}
		for _, c in ipairs(data.when or {}) do
			-- A condition with its own filter applies only to the characters it names; for the others it holds.
			if fits(c) then
				s.conds[#s.conds + 1] = c
				if c[1] <= C.OPEN and type(c[2]) == "table" then
					for _, q in ipairs(c[2]) do
						s.condQuests[q] = true
					end
				end
			end
		end
		local counted, hint = false, false
		for _, el in ipairs(data) do
			if fits(el) then
				s.els[#s.els + 1] = el
				local v = el[1]
				if COUNTED[v] and not (v == V.TURNIN and el.nowait) then
					counted = true
				end
				if QUEST[v] then
					for _, q in ipairs(questsOf(el)) do
						if not s.has[q] then
							s.has[q] = true
							s.quests[#s.quests + 1] = q
						end
						if v == V.ACCEPT then
							local list = self.accepts[q] or {}
							self.accepts[q] = list
							list[#list + 1] = i
						elseif v == V.TURNIN and not self.firstTurnin[q] then
							self.firstTurnin[q] = i
						end
					end
				elseif v == V.GOTO and not el.via then
					s.goal = el -- the last goto that is not a waypoint
				elseif v == V.JUMP then
					s.jump = el[2]
				elseif v == V.CHOOSE then
					s.choose = el[2]
				elseif v == V.HINT and el[2] == "gruppe-spaeter" then
					hint = true
				end
			end
		end
		-- an item that starts a quest the same step accepts ("collect X for=Q" then "accept Q"): the game takes the
		-- item at the accept, so the item counts as collected once the quest is taken
		for _, el in ipairs(s.els) do
			if el[1] == V.COLLECT and el.quest then
				for _, other in ipairs(s.els) do
					if other[1] == V.ACCEPT and other[2] == el.quest then
						s.starts = s.starts or {}
						s.starts[el] = other
					end
				end
			end
		end
		if hint then
			for _, el in ipairs(s.els) do
				if el[1] == V.ACCEPT then
					self.groupHint[el[2]] = true
				end
			end
		end
		s.counted = counted
		-- a merchant step (vendor, no counted element) ends when the merchant window opens while it is on screen,
		-- not on arrival: its goal often lies within reach of the step before (owner 27.12.2026, HF-1227)
		if not counted then
			for _, el in ipairs(s.els) do
				if el[1] == V.VENDOR then
					s.sells = true
				end
			end
		end
		-- The step as the character sees it: the compiled step without the elements filtered out above.
		if #s.els == #data then
			s.view = data
		else
			local view = {}
			for k, v in pairs(data) do
				if type(k) ~= "number" then
					view[k] = v
				end
			end
			for n, el in ipairs(s.els) do
				view[n] = el
			end
			s.view = view
		end
		self.steps[i], self.index[s.key] = s, i
		byModule[s.module] = byModule[s.module] or {}
		byModule[s.module][s.id] = i
		order[s.module] = order[s.module] or {}
		local list = order[s.module]
		list[#list + 1] = i
	end
	local function resolve(s, ref)
		if not ref then
			return nil
		end
		local mod, id = ref:match("^(.+)/([^/]+)$")
		if mod then
			return byModule[mod] and byModule[mod][id] or nil
		end
		return byModule[s.module] and byModule[s.module][ref] or nil
	end
	for _, s in ipairs(self.steps) do
		local d = s.data
		local list = order[s.module]
		s.first, s.last = list[1], list[#list] -- first and last step of the module in this route
		if d.till == "" then
			-- until=next: the next step of the module this character sees, else the end of the module
			for k = s.i + 1, #self.steps do
				if self.steps[k].module == s.module then
					s.till = k
					break
				end
			end
			s.tillEnd = s.till == nil
		elseif d.till == "*" then
			s.tillEnd = true
		elseif d.till then
			s.till = resolve(s, d.till)
		end
		s.after = resolve(s, d.after)
		if s.jump then
			s.jumpTo = resolve(s, s.jump)
		end
		-- Companion: runs beside the current step and never holds the route.
		s.companion = d.till ~= nil or d.pin == true or (d.opt == true and not s.counted)
		if d.opt and not s.counted and d.till == nil and not s.jump then
			-- an optional step without counted parts (a hint) runs beside the next step of the module
			for k = s.i + 1, #self.steps do
				if self.steps[k].module == s.module then
					s.till = k
					break
				end
			end
			s.tillEnd = s.till == nil
		end
		if s.jump then
			s.companion = false
		end
	end
	-- Quests the route never accepts (case 7): over every module of the faction, so a
	-- quest another class accepts is not counted as one without accept.
	local acc, tin, named = {}, {}, {}
	for _, m in pairs(opts.all or self.modules) do
		for _, st in ipairs(m.steps or {}) do
			for _, el in ipairs(st) do
				if el[1] == V.ACCEPT then
					for _, q in ipairs(questsOf(el)) do
						acc[q] = true
						if el.manual then
							self.manual[q] = true
						end
					end
				elseif el[1] == V.TURNIN then
					for _, q in ipairs(questsOf(el)) do
						tin[q] = true
					end
				elseif el[1] == V.COLLECT and el.quest then
					named[el.quest] = true
				end
			end
		end
	end
	self.unaccepted = {}
	for q in pairs(tin) do
		if not acc[q] then
			self.unaccepted[q] = true
		end
	end
	-- An item for a quest the route never accepts nor hands in counts like one without a quest.
	self.collectOnly = {}
	for q in pairs(named) do
		if not acc[q] and not tin[q] then
			self.collectOnly[q] = true
		end
	end
	-- Goal steps of each quest in route order (questID -> list of indices): the steps that bring it back beside a
	-- turn-in of the quest while it is not complete (RT:PullBack).
	-- Hearthstone pairs (`pair=<id>`, owner 27.12.2026): the steps of a group that name the same first step and carry a
	-- condition on the hearthstone's cooldown that applies to the character; a group counts with both sides only. The
	-- side of a step: "ready" (`unless cooldown item 6948 >0`) or "cool" (`when cooldown item 6948 >0`).
	self.pairs = {}
	for _, s in ipairs(self.steps) do
		local id = s.data.pair
		local side
		for _, c in ipairs(id and s.conds or {}) do
			if c[1] == C.COOLDOWN and c[2] == 1 and c[3] == HEARTHSTONE then
				side = c.neg and "ready" or "cool"
			end
		end
		if side then
			local key = s.module .. "/" .. id
			local g = self.pairs[key] or { key = key, members = {}, sides = {} }
			self.pairs[key] = g
			g.members[#g.members + 1] = s.i
			g.sides[side] = true
			s.pair, s.side = g, side
		end
	end
	for key, g in pairs(self.pairs) do
		if g.sides.ready and g.sides.cool then
			-- the group runs from its first step to the last step any of its steps runs beside
			g.first, g.last = g.members[1], g.members[#g.members]
			for _, k in ipairs(g.members) do
				local t = self.steps[k]
				local stop = t.till or (t.tillEnd and t.last) or k
				if stop > g.last then
					g.last = stop
				end
			end
		else
			for _, k in ipairs(g.members) do
				self.steps[k].pair, self.steps[k].side = nil, nil
			end
			self.pairs[key] = nil
		end
	end
	self.goals = {}
	for i, s in ipairs(self.steps) do
		for _, el in ipairs(s.els) do
			local q = self:GoalQuest(s, el)
			if q then
				local list = self.goals[q] or {}
				self.goals[q] = list
				if list[#list] ~= i then
					list[#list + 1] = i
				end
			end
		end
	end
	-- Abandon steps (case 11): a work step when the route accepts the same quest again later, else a hint.
	for _, s in ipairs(self.steps) do
		for _, el in ipairs(s.els) do
			if el[1] == V.ABANDON then
				local again = false
				for _, k in ipairs(self.accepts[el[2]] or {}) do
					if k > s.i then
						again = true
						break
					end
				end
				if not again then
					s.hintAbandon = s.hintAbandon or {}
					s.hintAbandon[el[2]] = true
				end
			end
		end
	end
	return self
end

-- World ------------------------------------------------------------------------------------------------

local function call(w, name, ...)
	local fn = w[name]
	if fn then
		return fn(...)
	end
	return nil
end

function RT:InZone(target)
	local w = self.world
	local map = call(w, "Map")
	for _ = 1, 8 do
		if not map then
			return false
		end
		if map == target then
			return true
		end
		map = call(w, "MapParent", map)
	end
	return false
end

-- Whether the character is within the radius of a goto element; nil when the position is unknown.
function RT:AtGoal(el)
	local w = self.world
	local west, north, inst = call(w, "Position")
	if not west then
		return nil
	end
	local gw, gn, gi = el[3], el[4], self.maps[el[2]]
	if el.pct then
		gw, gn, gi = call(w, "ToWorld", el[2], el[3], el[4])
		if not gw then
			return nil
		end
	end
	if gi ~= nil and inst ~= nil and gi ~= inst then
		return false
	end
	local dx, dy, r = west - gw, north - gn, el[5] or 10
	return dx * dx + dy * dy <= r * r
end

-- Conditions -------------------------------------------------------------------------------------------

-- Value of a world function for a condition, or UNKNOWN when the client cannot tell (function missing or
-- no value): such a condition holds, whether it is "when" or "unless".
local UNKNOWN = {}
local function query(w, name, ...)
	local fn = w[name]
	if not fn then
		return UNKNOWN
	end
	local v = fn(...)
	if v == nil then
		return UNKNOWN
	end
	return v
end

-- true, false, or nil for a dungeon condition without an answer.
function RT:Cond(s, c)
	local w, kind = self.world, c[1]
	local val
	if kind <= C.OPEN then
		local hits, any, all = c[2], false, true
		for _, q in ipairs(hits) do
			local hit
			if kind == C.LOG then
				hit = w.InLog(q)
			elseif kind == C.DONE then
				hit = w.IsFlagged(q)
			elseif kind == C.COMPLETE then
				hit = w.InLog(q) and w.IsComplete(q)
			else
				hit = not w.InLog(q) and not w.IsFlagged(q)
			end
			any = any or hit
			all = all and hit
		end
		val = c.all and all or (not c.all and any)
	elseif kind == C.LEVEL then
		local level = query(w, "Level")
		if level == UNKNOWN then
			return true
		end
		local diff = level - c[3]
		if diff == 0 and c[4] then
			local xp = query(w, "XP")
			diff = (xp == UNKNOWN and 0 or xp) - c[4]
		end
		val = compare(c[2], diff, 0)
	elseif kind == C.ZONE then
		-- a client that names no map (no function, or no map during a loading screen) cannot answer: it holds
		if not w.Map or call(w, "Map") == nil then
			return true
		end
		val = self:InZone(c[2])
	elseif kind == C.DUNGEON then
		local a = self.saved.dungeon[dungeonKey(c)]
		if a == nil then
			return nil
		end
		val = a == true
	elseif kind == C.RULES or kind == C.REALM then
		val = RT.HARDCORE
	elseif kind == C.PLAY then
		val = RT.PLAY[c[2]] == true
	elseif kind == C.PHASE then
		val = (c[3] or c[2]) >= RT.PHASE
	elseif kind == C.PICKED then
		local k = self.index[s.module .. "/" .. c[2]]
		local got = k and self.saved.picked[self.steps[k].key]
		val = got == c[3]
	elseif kind == C.FLIGHT then
		-- known when the client says so or cannot tell (another continent); SeeFlights can record a point as
		-- unknown
		local seen = self.saved.flights[c[2]]
		if seen ~= nil then
			val = seen
		else
			local v = query(w, "FlightKnown", c[2])
			val = v == UNKNOWN or v == true
		end
	else
		local v
		if kind == C.AREA then
			v = query(w, "InArea", c[2])
		elseif kind == C.ITEM then
			v = query(w, "ItemCount", c[2])
			if v ~= UNKNOWN then
				v = compare(c[3], v, c[4])
			end
		elseif kind == C.GEAR then
			v = query(w, "Gear", c[2], c[3])
			if v ~= UNKNOWN then
				v = compare(c[4], v, c[5])
			end
		elseif kind == C.MONEY or kind == C.WORTH then
			v = query(w, kind == C.MONEY and "Money" or "Worth")
			if v ~= UNKNOWN then
				v = compare(c[2], v, c[3])
			end
		elseif kind == C.COOLDOWN then
			if
				s.side == "cool"
				and c[2] == 1
				and c[3] == HEARTHSTONE
				and not c.neg
				and self:PairReadyBlocked(s.pair)
			then
				return true -- the hearthstone step cannot show (bound elsewhere): the pair shows its other side
			end
			v = query(w, "Cooldown", c[2], c[3])
			if v ~= UNKNOWN then
				v = compare(c[4], v, c[5])
			end
		elseif kind == C.AURA then
			v = query(w, "Aura", c[2])
		elseif kind == C.HOME then
			v = query(w, "Home", c[2])
		elseif kind == C.SKILL then
			v = query(w, "Skill", c[2])
			if v ~= UNKNOWN then
				v = compare(c[3], v, c[4])
			end
		elseif kind == C.REP then
			v = query(w, "Rep", c[2])
			if v ~= UNKNOWN then
				v = compare(c[3], v, c[4])
			end
		elseif kind == C.SPELL then
			v = query(w, "SpellKnown", c[2])
		else
			v = UNKNOWN -- a condition of a newer format
		end
		if v == UNKNOWN then
			return true
		end
		val = v == true
	end
	if c.neg then
		return not val
	end
	return val
end

-- "hold", "fail" or "ask" (with the dungeon condition that needs an answer).
function RT:Conditions(s)
	local ask
	for _, c in ipairs(s.conds) do
		local r = self:Cond(s, c)
		if r == false then
			return "fail"
		elseif r == nil then
			ask = ask or c
		end
	end
	if ask then
		return "ask", ask
	end
	return "hold"
end

-- Parts ------------------------------------------------------------------------------------------------

-- An accept falls away while its prerequisite is not handed in and the route's turn-in of it fell away or was
-- put back (the rogue without 2479 does not see 2480). A prerequisite group counts
-- only when the route hands one of its quests in at or before the accept (at: index of the accepting step):
-- the order of the file stands where the facts name a quest the route does later or not at all (501 before
-- 499; 788 without 787).
function RT:Locked(q, at)
	local info = self.quests[q]
	local groups = info and info[3]
	if not groups then
		return false
	end
	local w = self.world
	at = at or self.cur or #self.steps
	for _, group in ipairs(groups) do
		local any, counts = #group == 0, false
		for _, m in ipairs(group) do
			if w.IsFlagged(m) then
				any = true
				break
			end
			local t = self.firstTurnin[m]
			if t and t <= at then
				counts = true
			end
		end
		if not any and counts then
			return true
		end
	end
	return false
end

-- Whether a part falls away for the character now (nil for elements that are no quest part). s: the step,
-- for an item that starts the quest the step accepts (it falls away with that accept).
function RT:Away(el, s)
	local v, w = el[1], self.world
	local starter = s and s.starts and s.starts[el]
	if starter then
		el, v = starter, V.ACCEPT
	end
	if v == V.ACCEPT then
		for _, q in ipairs(questsOf(el)) do
			if
				not w.InLog(q)
				and not w.IsFlagged(q)
				and not self:Locked(q, s and s.i)
				and not self.saved.dropped[q]
			then
				return false
			end
		end
		return true
	elseif v == V.COLLECT and el.quest and not el.supply and not self.collectOnly[el.quest] then
		-- an objective of the quest falls away once the quest is done (owner 26.12.2026);
		-- a supply (`supply`: no item objective of the quest at Blizzard, a purchase or other item the route ties to
		-- it) is no quest part and stays until collected; a start item falls away with its accept (above)
		local q = el.quest
		if w.InLog(q) then
			return false
		end
		if w.IsFlagged(q) or self.saved.dropped[q] then
			return true
		end
		-- the character passed every accept of q on its route without taking it (skipped or locked)
		return self.accepts[q] ~= nil and not self:AcceptAhead(q, s and s.i or self.cur or #self.steps)
	elseif v == V.TURNIN or v == V.COMPLETE or v == V.ABANDON then
		for _, q in ipairs(questsOf(el)) do
			if w.InLog(q) then
				-- case 11: a quest the player kept at a hint abandon is handed in only when it is complete
				if v == V.TURNIN and self.saved.kept[q] and not w.IsComplete(q) then
					return true
				end
				return false
			end
			-- a quest the route never accepts begins at its turn-in, at an item or an object (case 7)
			if v ~= V.ABANDON and self.unaccepted[q] and not w.IsFlagged(q) then
				return false
			end
		end
		return true
	end
	return nil
end

-- Whether the route still accepts q at or after step index at, for a character who can take it there (not locked
-- by a predecessor the character passed without handing it in).
function RT:AcceptAhead(q, at)
	for _, k in ipairs(self.accepts[q] or {}) do
		if k >= at then
			return not self:Locked(q, at)
		end
	end
	return false
end

-- The quest an element works towards: an objective, or an item for a quest that the item does not start, that the
-- route accepts or hands in and that is no mere supply of it (`supply`: ammunition, water, a rune the route ties to a
-- quest, no item objective of it at Blizzard; set by the compiler); nil for every other element.
function RT:GoalQuest(s, el)
	if el[1] == V.COMPLETE then
		return el[2]
	elseif
		el[1] == V.COLLECT
		and el.quest
		and not el.supply
		and not self.collectOnly[el.quest]
		and not (s.starts and s.starts[el])
	then
		return el.quest
	end
	return nil
end

-- Whether the step waits for an element: a turn-in marked `nowait` holds the step
-- while one of its quests is in the log and complete, otherwise the step does not wait for it (owner 27.12.2026,
-- TM-1227); every other element counts as before.
function RT:Waits(el)
	if el[1] ~= V.TURNIN or not el.nowait then
		return true
	end
	local w = self.world
	for _, q in ipairs(questsOf(el)) do
		if w.InLog(q) and w.IsComplete(q) then
			return true
		end
	end
	return false
end

-- Whether a counted element is done.
function RT:Done(s, el)
	local v, w = el[1], self.world
	if v == V.ACCEPT then
		for _, q in ipairs(questsOf(el)) do
			if w.InLog(q) or w.IsFlagged(q) then
				return true
			end
		end
		return false
	elseif v == V.COMPLETE then
		local q = el[2]
		if w.IsFlagged(q) then
			return true
		end
		if not w.InLog(q) then
			return false
		end
		if w.IsComplete(q) then
			return true
		end
		return el.obj ~= nil and call(w, "Objective", q, el.obj) == true
	elseif v == V.TURNIN then
		for _, q in ipairs(questsOf(el)) do
			if w.IsFlagged(q) then
				return true
			end
		end
		return false
	elseif v == V.ABANDON then
		return not w.InLog(el[2])
	elseif v == V.COLLECT then
		local q = el.quest
		-- a supply is not done by the hand-in: the purchase stays to do after the quest is done (owner 26.12.2026);
		-- a complete quest in the log still counts (pendant halves consumed in the step that combines them)
		if q and ((not el.supply and w.IsFlagged(q)) or (w.InLog(q) and w.IsComplete(q))) then
			return true
		end
		if q and s.starts and s.starts[el] and w.InLog(q) then
			return true
		end
		return (call(w, "ItemCount", el[2]) or 0) >= el[3]
	elseif v == V.TRAVEL then
		return self:InZone(el[3])
	elseif v == V.AREA then
		return call(w, "InArea", el[2]) == true
	elseif v == V.XP then
		local level = call(w, "Level") or 1
		if level ~= el[2] then
			return level > el[2]
		end
		return not el.pts or (call(w, "XP") or 0) >= el.pts
	elseif v == V.LEARN then
		return call(w, "SpellKnown", el[2]) == true
	elseif v == V.SKILL then
		return (call(w, "Skill", el[2]) or 0) >= el[3]
	elseif v == V.REP then
		return (call(w, "Rep", el[2]) or 0) >= el[3]
	elseif v == V.DESTROY then
		return (call(w, "BagCount", el[2]) or call(w, "ItemCount", el[2]) or 0) == 0
	elseif v == V.EQUIP then
		return call(w, "Equipped", el[3]) == el[2]
	elseif v == V.BANK then
		local items = el[3]
		for _, item in ipairs(items) do
			local n = call(w, "BagCount", item) or 0
			if (el[2] == 1 and n == 0) or (el[2] == 2 and n > 0) then
				return false
			end
		end
		return true
	elseif v == V.CHOOSE then
		return self.saved.picked[s.key] ~= nil
	elseif v == V.SETHOME then
		if el.area and call(w, "Home", el.area) == true then
			return true
		end
		return self.saved.marks[s.key] == "e"
	elseif v == V.FP then
		-- Forever reports every node as discovered (GetTaxiNodesForMap): only the open flight map or the event counts
		if el.node and self.saved.flights[el.node] == true then
			return true
		end
		local m = self.saved.marks[s.key]
		return m == "e" or m == "f"
	elseif v == V.HS then
		return self.saved.marks[s.key] == "e" and not self:HearthPending()
	elseif v == V.FLY then
		if self.saved.marks[s.key] == "e" then
			return true
		end
		local p = self.nodes[el[2]]
		if p and p[2] then
			local west, north, inst = call(w, "Position")
			if west and inst == p[1] then
				local dx, dy = west - p[2], north - p[3]
				return dx * dx + dy * dy <= RT.FLY_RADIUS * RT.FLY_RADIUS
			end
		end
		return false
	elseif EVENT[v] then
		return self.saved.marks[s.key] == "e"
	end
	return true
end

-- Step state -------------------------------------------------------------------------------------------

-- "done", "away", "open", "ask", "wait" (after= not met) and, for "ask", the dungeon condition.
-- manual: ignore the player's marks (used by Back).
function RT:State(i, manual)
	local s = self.steps[i]
	if not s then
		return nil
	end
	local mark = not manual and self.saved.marks[s.key]
	if mark == "c" then
		return "done"
	elseif mark == "s" then
		return "away"
	end
	if s.pair then
		local side = self:PairSide(s.pair)
		if side and side ~= s.side then
			return "away" -- the pair is decided for the other side
		end
	end
	local cs, ask = self:Conditions(s)
	if cs == "fail" then
		return "away"
	end
	local parts, partsAway, open, counted = 0, 0, false, 0
	for _, el in ipairs(s.els) do
		local v = el[1]
		local away = self:Away(el, s)
		local waits = self:Waits(el)
		if away ~= nil and waits then
			parts = parts + 1
			if away then
				partsAway = partsAway + 1
			end
		end
		-- choose counts only without other counted parts: the step is done also without an answer when
		-- its other counted parts are done
		if COUNTED[v] and v ~= V.CHOOSE and waits and not away then
			counted = counted + 1
			if not self:Done(s, el) then
				open = true
			end
		end
	end
	-- §5: a step with quest parts falls away when all of them do and nothing else is left to do
	if parts > 0 and partsAway == parts and counted == 0 then
		return "away"
	end
	if counted == 0 and s.choose then
		counted = 1
		open = self.saved.picked[s.key] == nil
	end
	if cs == "ask" then
		return "ask", ask
	end
	if s.after and not self:Finished(s.after) then
		return "wait"
	end
	if counted > 0 then
		return open and "open" or "done"
	end
	if s.counted then
		return "done" -- every counted part fell away, other parts are done
	end
	if s.sells then
		return self.saved.marks[s.key] == "e" and "done" or "open" -- the merchant window marks it (RT:MarkEvent)
	end
	if s.goal then
		return self:AtGoal(s.goal) == true and "done" or "open"
	end
	if s.data.hide and not s.jump then
		return "done" -- hidden and nothing to detect: the player cannot see it to check it
	end
	return "open" -- nothing to detect: the player checks it
end

-- Whether a part of the step is done (a step "away" by §5 because its quest is taken or handed in already).
function RT:AnyDone(s)
	for _, el in ipairs(s.els) do
		if COUNTED[el[1]] and el[1] ~= V.CHOOSE and self:Done(s, el) then
			return true
		end
	end
	return false
end

-- Whether a step counts as finished for until= (span = true) and after=: a companion once it ended (or the
-- route passed it without starting it), any other step once the route passed it or its parts are done.
function RT:Finished(j, span)
	local s = self.steps[j]
	if not s then
		return true
	end
	if s.companion and self.saved.open[s.key] then
		if self.fresh and self.fresh[s.key] and not self:PartsDone(s) then
			return false -- opened in this walk: it stays until the window showed it (see Evaluate)
		end
		return self:Ended(s)
	end
	if self.cur and j < self.cur then
		-- a step that fell away hands its end to the next step the character does (s81 until=s85 while
		-- s82 to s90 fall away: the companion stays until s91 is done); a skipped step counts as passed
		if span and self.skipped and self.skipped[j] and self.saved.marks[s.key] ~= "s" then
			for k = j + 1, self.cur - 1 do
				local t = self.steps[k]
				if not t.companion and not t.jump and not self.skipped[k] then
					return true
				end
			end
			return false
		end
		return true
	end
	if s.companion then
		return false
	end
	if self.cur == j or span then
		return false -- a span ends when the route passes its end, not when the end's parts are done early
	end
	return self:State(j) == "done"
end

-- Whether an open companion has ended. Companions that name each other (s80 until=s84, s84 until=s80)
-- end by their own parts; the guard stops the cycle.
function RT:Ended(s)
	self.visiting = self.visiting or {}
	if self.visiting[s.i] then
		return false
	end
	self.visiting[s.i] = true
	local ended = self:EndedNow(s)
	self.visiting[s.i] = nil
	return ended
end

function RT:EndedNow(s)
	if self:PartsDone(s) then
		return true
	end
	local held = self.saved.open[s.key]
	if type(held) == "string" then
		-- held for the step the window first showed it with: ends once the route is past that step
		local h = self.index[held]
		return not h or (self.cur ~= nil and h < self.cur)
	end
	return self:SpanOver(s)
end

-- Whether the span of a companion (until=, until=end) is over.
function RT:SpanOver(s)
	if s.till and s.till ~= s.i and self:Finished(s.till, true) then
		return true
	end
	if s.tillEnd and self.cur and self.cur > s.last then
		return true
	end
	return false
end

-- Whether an earlier companion of the module that the window shows or showed names a quest of t's
-- conditions or parts.
function RT:FedBy(t)
	for k = t.i - 1, t.first, -1 do
		local c = self.steps[k]
		if c.companion and self.saved.open[c.key] ~= nil then
			for _, q in ipairs(c.quests) do
				if t.condQuests[q] or t.has[q] then
					return true
				end
			end
		end
	end
	return false
end

-- Whether a companion ended by its own parts: counted parts done, every counted part fallen away, or, with no
-- counted part, arrival at its goal (s84 until=s86 "goto … r=20" while s86 after=s84 waits for it).
function RT:PartsDone(s)
	local counted, open = 0, false
	for _, el in ipairs(s.els) do
		local v = el[1]
		if COUNTED[v] and v ~= V.CHOOSE and self:Waits(el) and not self:Away(el, s) then
			counted = counted + 1
			if not self:Done(s, el) then
				open = true
			end
		end
	end
	if counted == 0 and s.choose then
		counted, open = 1, self.saved.picked[s.key] == nil
	end
	if counted > 0 and not open then
		return true
	end
	if s.counted and counted == 0 then
		return true -- every counted part fell away
	end
	if counted == 0 and s.sells then
		return self.saved.marks[s.key] == "e"
	end
	if counted == 0 and not s.counted and s.goal then
		return self:AtGoal(s.goal) == true
	end
	return false
end

-- Walk -------------------------------------------------------------------------------------------------

-- Entry (first start with format 2, a new character, a save of another version): the later of the first
-- step of the first module whose level band reaches the character's level and the first turn-in of the
-- quest handed in furthest along the route. With `from` (login, level-up) the route stands there and only moves
-- forward, and only over a stretch the character played: at least ENTRY_DONE of its turn-ins are handed in (one
-- quest handed in early moves nothing). The turn-in rule never leads into a module planned above the character's
-- level, and never past a step that still serves a quest in the log (owner 01.01.2027, SP-0101).
function RT:EntryIndex(levelRule, from)
	local level = call(self.world, "Level") or 1
	local idx = from or 1
	if levelRule then
		for i, s in ipairs(self.steps) do
			local m = self.modules[s.module]
			local hi = m and m.levels and m.levels[2]
			if not hi or hi >= level then
				idx = i
				break
			end
			idx = i + 1
		end
	end
	local base, n, done, flagged = idx, 0, 0, self.world.IsFlagged
	for _, t in ipairs(self:Turnins()) do
		local handed = t.i >= base and flagged(t.q) == true
		if handed then
			n, done = n + 1, done + 1
			local m = self.modules[self.steps[t.i].module]
			local lo = m and m.levels and m.levels[1]
			if t.i > base and (not lo or lo <= level) and (not from or done >= n * RT.ENTRY_DONE) then
				idx = t.i
			end
		elseif t.i >= base and not t.dungeon then
			n = n + 1 -- a dungeon quest counts only once it is handed in: the player may have left the dungeon out
		end
	end
	for i = base, idx - 1 do
		if self:ServesLog(i) then
			idx = i
			break
		end
	end
	return math.min(idx, #self.steps + 1)
end

-- The first turn-in of every quest in route order, { { i = step, q = questID, dungeon = true or nil }, ... }.
function RT:Turnins()
	if self.turnins then
		return self.turnins
	end
	local out = {}
	for q, i in pairs(self.firstTurnin) do
		local t = { i = i, q = q }
		for _, c in ipairs(self.steps[i].conds) do
			t.dungeon = t.dungeon or c[1] == C.DUNGEON or nil
		end
		out[#out + 1] = t
	end
	table.sort(out, function(x, y)
		if x.i ~= y.i then
			return x.i < y.i
		end
		return x.q < y.q
	end)
	self.turnins = out
	return out
end

-- Whether step i still has an objective, an item or the turn-in of a quest in the log open.
function RT:ServesLog(i)
	local s, inLog = self.steps[i], self.world.InLog
	local serves = false
	for _, el in ipairs(s.els) do
		local v = el[1]
		if v == V.COMPLETE or v == V.TURNIN then
			for _, q in ipairs(questsOf(el)) do
				serves = serves or inLog(q)
			end
		elseif v == V.COLLECT and el.quest then
			serves = serves or inLog(el.quest)
		end
	end
	if not serves then
		return false
	end
	local st = self:State(i)
	return st ~= "done" and st ~= "away"
end

-- Class quests over the faction's whole route: { [questID] = true } for a quest every accept of which, in every
-- module and variant, names a class filter, and all of them together at most CLASS_BOUND classes. A quest the route
-- splits by class (the shaman's step and one for the seven others) is no class quest.
function RT:ClassQuests()
	if self.classQuests then
		return self.classQuests
	end
	local classes, free = {}, {}
	local function add(q, t)
		local alt = type(t.alt) == "table" and t.alt or nil
		if type(t.c) ~= "table" and not alt then
			free[q] = true -- no class filter: every class takes it here
			return
		end
		local set = classes[q] or {}
		classes[q] = set
		for _, k in ipairs(type(t.c) == "table" and t.c or {}) do
			set[k] = true
		end
		for _, a in ipairs(alt or {}) do
			if type(a.c) ~= "table" then
				free[q] = true -- an alternative without a class filter holds for every class
				return
			end
			for _, k in ipairs(a.c) do
				set[k] = true
			end
		end
	end
	for _, m in pairs(self.allModules) do
		for _, st in ipairs(m.steps or {}) do
			for _, el in ipairs(st) do
				if type(el) == "table" and el[1] == V.ACCEPT then
					for _, q in ipairs(questsOf(el)) do
						add(q, type(el.c) == "table" and el or st)
					end
				end
			end
		end
	end
	local out = {}
	for q, set in pairs(classes) do
		local n = 0
		for _ in pairs(set) do
			n = n + 1
		end
		if not free[q] and n > 0 and n <= RT.CLASS_BOUND then
			out[q] = true
		end
	end
	self.classQuests = out
	return out
end

-- Rule E1 (owner 22.12.2026): the quests that fall away at the entry at step i, { [questID] = true }. A quest the
-- route accepts at i or later falls away when the character has not taken it, its level is known and the game
-- shows it grey at the character's level (XP.QuestGray). Class quests stay, and so does every quest a quest that
-- stays needs: a prerequisite group of the quest facts (a group whose members would all fall away keeps them all)
-- or a quest a `when quest done/log` condition of its accept step names.
function RT:EntryDrop(i)
	local w, out = self.world, {}
	local level = call(w, "Level")
	if not level or not XP then
		return out
	end
	local gray = XP.QuestGray(level)
	local bound, needs = {}, {}
	for k = i, #self.steps do
		local s = self.steps[k]
		for _, el in ipairs(s.els) do
			if el[1] == V.ACCEPT then
				for _, q in ipairs(questsOf(el)) do
					if self:ClassQuests()[q] then
						bound[q] = true
					end
					for _, c in ipairs(s.conds) do
						if (c[1] == C.DONE or c[1] == C.LOG) and not c.neg and type(c[2]) == "table" then
							needs[q] = needs[q] or {}
							for _, x in ipairs(c[2]) do
								needs[q][#needs[q] + 1] = x
							end
						end
					end
				end
			end
		end
	end
	local function later(list)
		return list[#list] >= i
	end
	for q, list in pairs(self.accepts) do
		local info = self.quests[q]
		local ql = info and info[1]
		if later(list) and not bound[q] and ql and ql > 0 and not w.InLog(q) and not w.IsFlagged(q) and ql <= gray then
			out[q] = true
		end
	end
	local changed = true
	while changed do
		changed = false
		for r, list in pairs(self.accepts) do
			local info = self.quests[r]
			if not out[r] and later(list) and not w.IsFlagged(r) and info and info[3] then
				for _, group in ipairs(info[3]) do
					local lost = #group > 0
					for _, m in ipairs(group) do
						if w.IsFlagged(m) or not out[m] then
							lost = false
							break
						end
					end
					if lost then
						for _, m in ipairs(group) do
							out[m] = nil
						end
						changed = true
					end
				end
			end
			if not out[r] and needs[r] and not w.IsFlagged(r) then
				for _, x in ipairs(needs[r]) do
					if out[x] then
						out[x] = nil
						changed = true
					end
				end
			end
		end
	end
	return out
end

-- Reopens the steps from j to i (a jump back after an answer): marks, answers and companions there go.
function RT:Reopen(j, i)
	local s = self.saved
	for k = j, i do
		local t = self.steps[k]
		local key = t.key
		s.marks[key], s.picked[key], s.open[key] = nil, nil, nil
		if t.pair then
			s.paired[t.pair.key], s.pairReady[t.pair.key] = nil, nil
		end
	end
end

-- Hearthstone pairs: the side a pair is decided for, nil while it is open. A pair is decided once the route reached
-- one of its steps and the player did it (its own parts, the hearthstone cast) or checked or skipped it; doing it counts
-- while its condition holds. The decision is saved, the other side falls away for good (RT:State).
function RT:PairSide(g)
	local saved, cur = self.saved, self.cur
	local side = saved.paired[g.key]
	if side ~= nil or not cur then
		return side
	end
	local readyNow = false
	for _, k in ipairs(g.members) do
		local t = self.steps[k]
		local mark = saved.marks[t.key]
		local holds = k <= cur and self:Conditions(t) == "hold"
		if k <= cur and (mark == "c" or mark == "s" or mark == "e" or (holds and self:PartsDone(t))) then
			saved.paired[g.key] = t.side
			return t.side
		end
		if holds and t.side == "ready" then
			readyNow = true
		end
	end
	-- the hearthstone step stood and the cooldown started: the hearthstone was used, also when the cast event
	-- reached no step
	if readyNow then
		saved.pairReady[g.key] = true
	elseif saved.pairReady[g.key] then
		local cooling = false
		for _, k in ipairs(g.members) do
			local t = self.steps[k]
			if t.side == "cool" and k <= cur and self:Conditions(t) == "hold" then
				cooling = true
			end
		end
		if cooling then
			saved.paired[g.key] = "ready"
			for _, k in ipairs(g.members) do
				local t = self.steps[k]
				if t.side == "ready" and k <= cur and saved.marks[t.key] == nil then
					for _, el in ipairs(t.els) do
						if el[1] == V.HS then
							saved.marks[t.key] = "e" -- the cast, as RT:MarkEvent would have marked it
						end
					end
				end
			end
			return "ready"
		end
	end
	return nil
end

-- Whether no hearthstone step of an undecided pair can show for a reason other than the cooldown (review P2 of
-- 27.12.2026: bound elsewhere, `when home`; already at the place, `unless area`): then the other side shows.
function RT:PairReadyBlocked(g)
	if not g or self.saved.paired[g.key] ~= nil then
		return false
	end
	for _, k in ipairs(g.members) do
		local t = self.steps[k]
		if t.side == "ready" then
			local blocked = false
			for _, c in ipairs(t.conds) do
				if not (c[1] == C.COOLDOWN and c[2] == 1 and c[3] == HEARTHSTONE) and self:Cond(t, c) == false then
					blocked = true
					break
				end
			end
			if not blocked then
				return false
			end
		end
	end
	return true
end

-- Whether the route still stands within a pair: up to its last step or the end of a companion of it, or while a
-- step of it the walk opened has not ended (h-v1-15-1445 s27/s28 until=s29 beside s29 until=s33; a companion held for
-- the step the walk stopped at).
function RT:PairRuns(g)
	if self.cur and self.cur <= g.last then
		return true
	end
	for _, k in ipairs(g.members) do
		local t = self.steps[k]
		if self.saved.open[t.key] and not self:Ended(t) then
			return true
		end
	end
	return false
end

-- The open pair a step belongs to, else nil.
function RT:OpenPair(s)
	local g = s and s.pair
	if g and self:PairSide(g) == nil then
		return g
	end
	return nil
end

function RT:Evaluate()
	local saved, prev, n = self.saved, self.cur, #self.steps
	local i
	if saved.anchor == "_end" then
		i = n + 1
	else
		i = self.index[saved.anchor]
	end
	local entering = false
	if not i then
		i = self:EntryIndex(true)
		saved.dropped = self:EntryDrop(i)
		entering = true
	elseif self.recheck then
		i = math.max(i, self:EntryIndex(false, i))
	end
	self.recheck = nil
	self.question = nil
	-- A step of an open hearthstone pair is current: the walk starts at the pair's first step, so a step of the other
	-- side the route passed comes back once its condition holds (the cooldown ran out at s65, s64 casts).
	if i and i <= n then
		local g = self:OpenPair(self.steps[i])
		if g and g.first < i then
			i = g.first
		end
	end
	local guard = 0
	self.fresh = self.fresh or {} -- companions opened since the window last showed a step (not a question)
	if not self.skipped then
		-- the first walk of this runtime (also after /reload): the steps of the anchor's module before it were passed
		-- in an earlier session; what fell away there hands its end on as well (Finished)
		self.skipped = {}
		local here = self.steps[i]
		for k = here and here.first or i, i - 1 do
			local t = self.steps[k]
			self.skipped[k] = (self:State(k) == "away" and not self:AnyDone(t)) or nil
		end
	end
	while i <= n do
		guard = guard + 1
		if guard > 20 * n then
			break -- jumps back without end: stop at the current step instead of hanging the client
		end
		local s = self.steps[i]
		local st, ask = self:State(i)
		-- steps the walk passed because they fell away (not because the player did them): their end as an
		-- until= target goes to the next step the character does (Finished)
		self.skipped[i] = (st == "away" and not self:AnyDone(s)) or nil
		if self.trace then
			self.trace(i, st) -- every step the walk reaches, with its state (tests and the workshop comparison)
		end
		if st == "ask" and ask then
			self.question = { kind = "dungeon", key = dungeonKey(ask), area = ask[2], part = ask[3], step = s.key }
			break
		end
		if s.jump and st ~= "away" and st ~= "done" then
			local to = s.jumpTo
			if to == i then
				to = nil
			end
			if to and to < i then
				self:Reopen(to, i)
			end
			if to then
				self.cur = to
				i = to
			else
				i = i + 1
			end
		elseif s.companion then
			if (st == "open" or st == "wait") and saved.open[s.key] == nil then
				saved.open[s.key] = true
				self.fresh[s.key] = true
			end
			i = i + 1
		elseif st == "open" or st == "wait" then
			break
		else
			i = i + 1
		end
		self.cur = i
	end
	self.cur = i
	-- A companion the walk passed while it fell away because an earlier companion beside it had not done its
	-- quest part yet comes once that part is done and its own span still runs (s47 "accept 6521" and s49
	-- "when quest log 6521" until=next: the file does s47 before s49). Other passed companions stay passed
	-- (s228 "when quest log 1718" until=s233: 1718 comes from the main step s231, s232 flies from there).
	local here = self.steps[i]
	if here then
		for k = i - 1, here.first, -1 do
			local t = self.steps[k]
			if
				t.companion
				and saved.open[t.key] == nil
				and saved.marks[t.key] == nil
				and ((t.till and t.till >= i) or t.tillEnd)
				and self:FedBy(t)
				and not self:SpanOver(t)
				and self:State(k) == "open"
			then
				saved.open[t.key] = true
				self.fresh[t.key] = true
			end
		end
	end
	-- companions that ended, and those the route left behind a jump back. One the walk opened now whose span
	-- is already over (the steps up to its end are done or fell away) stays with the step the walk stopped at,
	-- so the window shows it once (an opt hint, an accept from an item: s87 until=next while s88 is done).
	-- A companion that ended keeps the value false while the route is in its module: it does not come back
	-- when its parts open again (s84 "goto … r=20" until=s86 ended on arrival, the player walks on).
	for key, v in pairs(saved.open) do
		local k = self.index[key]
		if not k or k > i then
			saved.open[key] = nil
		elseif v == false then
			if not here or k < here.first then
				saved.open[key] = nil
			end
		elseif self:Ended(self.steps[k]) then
			if self.fresh[key] and not self:PartsDone(self.steps[k]) then
				if not self.question then
					saved.open[key] = self.steps[i] and self.steps[i].key or false
				end
			else
				saved.open[key] = false
			end
		end
	end
	if not self.question then
		self.fresh = {}
	end
	saved.anchor = self.steps[i] and self.steps[i].key or "_end"
	if entering then
		-- the module the character starts in gives no level notice (rule E2); the arrival leads there (rule E3)
		saved.entry = self.steps[i] and self.steps[i].module or nil
		saved.arrive = true
		saved.arriveOff = nil
	end
	local before = self.arrival
	self.arrival = self:Arrival()
	local changedArrival = (before and before.sig) ~= (self.arrival and self.arrival.sig)
	if prev ~= i or changedArrival then
		self.notify("StepChanged", self.arrival and self:Current() or self:Info(i), prev and self:Info(prev) or nil)
	end
	-- a merchant step that comes on screen while the merchant window is open ends if this is its own merchant or it
	-- names none (s288 after the purchase at s287 at the same merchant); a step at another merchant waits for its own
	-- window (h-v1-09-1435 s67 in Orgrimmar after s60 in the Stranglethorn Vale)
	if self.merchant and not self.merchantPass then
		self.merchantPass = true
		while self:MarkMerchant(self.merchant.npc, true) do
			self:Evaluate()
		end
		self.merchantPass = false
	end
	return self:Current()
end

-- The next evaluation checks the entry rule again (login, level-up): the route only moves forward.
function RT:Recheck()
	self.recheck = true
end

-- Info -------------------------------------------------------------------------------------------------

-- Whether step t has an objective or item of quest q that is not done yet.
function RT:GoalOpen(t, q)
	for _, el in ipairs(t.els) do
		if self:GoalQuest(t, el) == q and not self:Done(t, el) then
			return true
		end
	end
	return false
end

-- Rule F9 (Discord 23.12.2026, h-v1-08-1434 s127 handed in 192 at 0/10): goal steps brought back beside the current
-- step, in route order. A turn-in of the current step the window shows (a `nowait` one aside) for a quest in the log
-- that is not complete brings back the steps before it, over the whole route, that have an objective or item of that
-- quest still open; the steps in between (flight, hearthstone, accepts, areas) stay passed and the current step stays
-- where the route stands. A step the player checked or skipped does not come back, nor does anything for a quest kept
-- at a hint abandon (case 11). Nothing is saved: they come as long as the quest is in the log, not complete, and its
-- turn-in is the current step's, whatever the module and until= of the goal step say.
function RT:PullBack()
	local out, i = {}, self.cur
	local s = i and self.steps[i]
	if not s or self.question then
		return out
	end
	local w, saved, seen = self.world, self.saved, {}
	for _, el in ipairs(s.els) do
		if el[1] == V.TURNIN and not el.nowait and not self:Away(el, s) then
			for _, q in ipairs(questsOf(el)) do
				if w.InLog(q) and not w.IsComplete(q) and not saved.kept[q] then
					for _, k in ipairs(self.goals[q] or {}) do
						if k >= i then
							break
						end
						local t = self.steps[k]
						if not seen[k] and saved.marks[t.key] == nil and self:GoalOpen(t, q) then
							seen[k] = true
							out[#out + 1] = k
						end
					end
				end
			end
		end
	end
	table.sort(out)
	return out
end

-- The goal step brought back (RT:PullBack) that arrow and map lead to: the first shown one with a place among the
-- steps the route itself stops at, else the first one with a place among those it runs beside another step (s116, the
-- round trip of 192, before s104, which runs beside the round trip s105 of another quest); nil without one.
function RT:Lead(list)
	local first
	for _, k in ipairs(list) do
		local t = self.steps[k]
		local place = false
		for _, el in ipairs(t.els) do
			place = place or el[1] == V.GOTO
		end
		if place and not t.data.hide and self:Conditions(t) == "hold" and self:State(k) ~= "away" then
			if not t.companion then
				return k
			end
			first = first or k
		end
	end
	return first
end

-- Open companions the character sees now (conditions hold, not every part fallen away), in route order;
-- hidden ones only with hidden = true. The goal steps of rule F9 (RT:PullBack) come with them.
function RT:Companions(hidden)
	local out, seen = {}, {}
	local function add(k)
		local s = k and self.steps[k]
		if
			s
			and not seen[k]
			and (hidden or not s.data.hide)
			and self:Conditions(s) == "hold"
			and self:State(k) ~= "away"
		then
			seen[k] = true
			out[#out + 1] = k
		end
	end
	for key, v in pairs(self.saved.open) do
		add(v and self.index[key])
	end
	for _, k in ipairs(self:PullBack()) do
		add(k)
	end
	-- an open hearthstone pair the route stands in: the step of it whose condition holds now (a step the walk passed
	-- because the cooldown ran or the hearthstone was ready when it came)
	local cur = self.cur
	for _, g in pairs(self.pairs) do
		if cur and g.first < cur and self:PairRuns(g) and self:PairSide(g) == nil then
			-- only a group the walk opened a step of (an entry behind it brings nothing back), and only one side: with
			-- both sides holding (no cooldown known) nothing comes
			local opened, holds = false, {}
			for _, k in ipairs(g.members) do
				local t = self.steps[k]
				opened = opened or self.saved.open[t.key] ~= nil
				if k < cur and self:Conditions(t) == "hold" then
					holds[t.side] = true
				end
			end
			if opened and not (holds.ready and holds.cool) then
				for _, k in ipairs(g.members) do
					if k < cur then
						add(k)
					end
				end
			end
		elseif cur and g.first < cur and self:PairRuns(g) then
			-- decided by a step of a side the walk passed while it could not show (review P1: s93's flight point
			-- known from the map at s92, the cooldown runs out): the companions of that side not ended come
			local side, opened = self:PairSide(g), false
			for _, k in ipairs(g.members) do
				opened = opened or self.saved.open[self.steps[k].key] ~= nil
			end
			for _, k in ipairs(opened and g.members or {}) do
				local t = self.steps[k]
				if k < cur and t.side == side and t.companion and not self.saved.marks[t.key] and not self:Ended(t) then
					add(k)
				end
			end
		end
	end
	table.sort(out, function(a, b)
		local pa, pb = self.steps[a].data.pin and 0 or 1, self.steps[b].data.pin and 0 or 1
		if pa ~= pb then
			return pa < pb
		end
		return a < b
	end)
	return out
end

-- Quest parts the window names: those not done and not fallen away (Discord 23.12.2026: a step kept naming the
-- accepts of quests already in the log). Falling away of turn-ins, objectives and items depends on the quest log now,
-- so it counts only for the current step (now) and, for objectives and items, for the companions beside it (beside:
-- s104 brought back for 192 named the objectives of 570 not in the log); an accept falls away for good (flagged,
-- locked, dropped). The preview keeps the objectives of quests the route accepts before them.
local PART = { [V.ACCEPT] = true, [V.COMPLETE] = true, [V.COLLECT] = true, [V.ABANDON] = true, [V.TURNIN] = true }
local WORK = { [V.COMPLETE] = true, [V.COLLECT] = true }

-- The elements of a step the window shows: its view without done or fallen-away quest parts; the view itself when
-- nothing is left out.
function RT:Shown(s, now, beside)
	local out, cut = {}, false
	for _, el in ipairs(s.view) do
		local v = el[1]
		local drop = false
		if PART[v] then
			drop = v ~= V.TURNIN and self:Done(s, el) == true
			if not drop and (now or v == V.ACCEPT or (beside and WORK[v])) then
				drop = self:Away(el, s) == true
			end
		end
		if drop then
			cut = true
		else
			out[#out + 1] = el
		end
	end
	if not cut then
		return s.view
	end
	for k, v in pairs(s.view) do
		if type(k) ~= "number" then
			out[k] = v
		end
	end
	return out
end

-- beside: the step runs beside the current one (a companion).
function RT:Info(i, beside)
	local s = self.steps[i]
	if not s then
		return nil
	end
	local m = self.modules[s.module]
	local d = s.data
	local at, of = R.ModulePlace(self, i)
	local info = {
		index = i,
		total = #self.steps,
		at = at,
		of = of,
		key = s.key,
		module = s.module,
		id = s.id,
		ret = d.ret,
		kind = #s.quests > 0 and "quest" or "other",
		label = m and m.label,
		quests = copy(s.quests),
		step = s.view,
		shown = self:Shown(s, i == self.cur, beside),
		opt = d.opt,
		loop = d.loop,
		pin = d.pin,
		nocheck = d.nocheck,
		group = d.group,
		solo = d.solo,
		companion = s.companion,
		hintAbandon = s.hintAbandon and copy(s.hintAbandon) or nil,
	}
	if s.choose then
		info.choose = { keys = s.choose, picked = self.saved.picked[s.key] }
	end
	for _, c in ipairs(s.conds) do
		if c[1] == C.GEAR then
			info.gear = true -- an equipment step: the window gives its items no use button
		end
	end
	return info
end

-- Current step with its companions and an open question: info.companions = { info, ... },
-- info.question = { kind = "dungeon", key, area, part } while the route waits for an answer.
function RT:Current()
	local i = self.cur
	if not i or i > #self.steps then
		return nil
	end
	if self.arrival then
		return self:ArrivalInfo(self.arrival)
	end
	local info = self:Info(i)
	info.question = self.question
	if self.question then
		local kind, level, planned = self:LevelOff(self.steps[i])
		if kind then
			local q = copy(self.question)
			q.gap = { kind = kind, levels = math.abs(level - math.floor(planned + 0.5)) }
			info.question = q
		end
	end
	local list, byIndex = {}, {}
	for _, k in ipairs(self:Companions()) do
		list[#list + 1] = self:Info(k, true)
		byIndex[k] = list[#list]
	end
	info.companions = list
	-- rule F9: arrow and map lead to the goal step brought back while one is open (the window keeps the current step)
	local lead = self:Lead(self:PullBack())
	info.lead = lead and (byIndex[lead] or self:Info(lead, true)) or nil
	info.trivial = self:TrivialGroupQuests()
	info.levelGap = self:LevelGap()
	return info
end

-- Level the route plans at step s (fraction), or nil for a module without a level band.
function RT:PlannedLevel(s)
	local m = s and self.modules[s.module]
	local band = m and m.levels
	if type(band) ~= "table" or not band[1] or not band[2] then
		return nil
	end
	local pos = self.modPos[s.module] or {}
	local n = math.max(1, pos.n or 1)
	return band[1] + (band[2] - band[1]) * (pos[s.id] or 0) / n
end

-- How far the character's level lies from the planned level at step s: "behind" | "ahead" | nil, level, planned.
function RT:LevelOff(s)
	local planned = self:PlannedLevel(s)
	local level = call(self.world, "Level")
	if not planned or not level or planned < RT.GAP_FROM or level >= RT.MAX_LEVEL then
		return nil
	end
	if level <= planned - RT.GAP_BEHIND then
		return "behind", level, planned
	elseif level >= planned + RT.GAP_AHEAD then
		return "ahead", level, planned
	end
	return nil
end

-- Level notice: { kind = "behind" | "ahead", level, planned, module } at the current step, once per module and
-- direction (LevelGapSeen); nil otherwise, in a module without a band and in a dungeon's steps (the player chose
-- the dungeon at its question, which names the gap).
function RT:LevelGap()
	local s = self.steps[self.cur or 0]
	if not s then
		return nil
	end
	for _, c in ipairs(s.conds) do
		if c[1] == C.DUNGEON then
			return nil
		end
	end
	if s.module == self.saved.entry then
		return nil -- rule E2: no notice in the module the character started in
	end
	local kind, level, planned = self:LevelOff(s)
	if not kind or self.saved.gap[s.module .. ":" .. kind] then
		return nil
	end
	return { kind = kind, level = level, planned = math.floor(planned + 0.5), module = s.module }
end

-- The level notice of this module and direction was shown: it does not come again.
function RT:LevelGapSeen(module, kind)
	if type(module) ~= "string" or (kind ~= "behind" and kind ~= "ahead") then
		return false
	end
	self.saved.gap[module .. ":" .. kind] = true
	return true
end

-- Quests of case 2 (hint "gruppe-spaeter") in the log that the game shows grey: the window offers to
-- abandon them.
function RT:TrivialGroupQuests()
	local out, w = nil, self.world
	if not w.Trivial then
		return nil
	end
	for q in pairs(self.groupHint) do
		if w.InLog(q) and not w.IsComplete(q) and w.Trivial(q) then
			out = out or {}
			out[#out + 1] = q
		end
	end
	if out then
		table.sort(out)
	end
	return out
end

-- The next n open steps after the current one (default 3), as the route would reach them now.
-- Whether the route accepts q at a step from index from up to before index to, for a character who can take it
-- there: the quest will be in the log when the route reaches to.
function RT:Coming(q, from, to)
	local w = self.world
	if w.InLog(q) or w.IsFlagged(q) or self.saved.dropped[q] then
		return false
	end
	for _, k in ipairs(self.accepts[q] or {}) do
		if k >= from and k < to then
			return not self:Locked(q, k)
		end
	end
	return false
end

-- State of a step ahead of the current one as the character will meet it: a step whose objectives, turn-ins or
-- items belong to a quest the route accepts in between is open, though the quest is not in the log yet (Discord
-- 23.12.2026: the preview showed none of the steps after "accept X, Y, Z").
function RT:StateAhead(i)
	local st, ask = self:State(i)
	local s = self.steps[i]
	if st ~= "away" or self.saved.marks[s.key] == "s" or self:Conditions(s) == "fail" then
		return st, ask
	end
	local from = self.cur or 1
	for _, el in ipairs(s.els) do
		local v = el[1]
		if PART[v] and v ~= V.ACCEPT and not (v == V.TURNIN and el.nowait) then
			local qs = v == V.COLLECT and { el.quest } or questsOf(el)
			for _, q in ipairs(qs) do
				if q and self:Coming(q, from, i) then
					return "open"
				end
			end
		end
	end
	return st, ask
end

function RT:Upcoming(n)
	local out = {}
	local i = (self.cur or 0) + (self.arrival and 0 or 1) -- during the arrival the step it leads to comes next
	n = n or 3
	while self.steps[i] and #out < n do
		local s = self.steps[i]
		local st = self:StateAhead(i)
		if s.jump and st ~= "away" and st ~= "done" then
			break -- the route jumps here; what comes after depends on it
		end
		if (st == "open" or st == "wait" or st == "ask") and not s.companion then
			out[#out + 1] = self:Info(i)
		end
		i = i + 1
	end
	return out
end

function RT:StepState(i)
	local st = self:State(i)
	if st == nil then
		return nil
	end
	if st == "done" then
		return "done"
	elseif st == "away" then
		return "skipped"
	end
	return "open"
end

-- Undo -------------------------------------------------------------------------------------------------

function RT:Push(kind, key, quest)
	local s, u = self.saved, self.saved.undo
	u[#u + 1] = {
		marks = copy(s.marks),
		open = copy(s.open),
		dungeon = copy(s.dungeon),
		picked = copy(s.picked),
		kept = copy(s.kept),
		anchor = s.anchor,
		act = kind and { kind = kind, key = key, quest = quest } or nil,
	}
	while #u > RT.UNDO_MAX do
		table.remove(u, 1)
	end
end

function RT:Undo()
	local snap = table.remove(self.saved.undo)
	if not snap then
		return false
	end
	local s = self.saved
	s.marks, s.open, s.dungeon = copy(snap.marks), copy(snap.open), copy(snap.dungeon)
	s.picked, s.kept, s.anchor = copy(snap.picked), copy(snap.kept), snap.anchor
	self:Changed("undo")
	return true
end

function RT:LastAction()
	local snap = self.saved.undo[#self.saved.undo]
	if not snap then
		return nil
	end
	return snap.act and copy(snap.act) or { kind = "unknown" }
end

function RT:Changed(reason)
	self:Evaluate()
	self.notify("RouteRecalculated", reason)
end

-- Player actions ---------------------------------------------------------------------------------------

local function Key(self, key)
	if key == nil then
		local s = self.cur and self.steps[self.cur]
		return s and s.key
	end
	return self.index[key] and key or nil
end

function RT:Check(key)
	if self:EndArrival(key) then
		return true
	end
	key = Key(self, key)
	if not key or self.steps[self.index[key]].data.nocheck then
		return false
	end
	self:Push("check", key, self.steps[self.index[key]].quests[1])
	self.saved.marks[key] = "c"
	self.saved.open[key] = nil
	self:Changed("check")
	return true
end

-- Skip: the step only (its quests fall away or come back by the quest rules). At a hint abandon (case 11)
-- the player keeps the quest: its later turn-ins come only when it is complete.
function RT:Skip(key)
	if self:EndArrival(key) then
		return true
	end
	key = Key(self, key)
	if not key then
		return false
	end
	local s = self.steps[self.index[key]]
	self:Push("skip", key, s.quests[1])
	self.saved.marks[key] = "s"
	self.saved.open[key] = nil
	for q in pairs(s.hintAbandon or {}) do
		if self.world.InLog(q) then
			self.saved.kept[q] = true
		end
	end
	self:Changed("skip")
	return true
end

-- Back: reopens the nearest earlier step that is not done by the game state (a mark of the player or a step
-- the route passed although it is open).
function RT:Back()
	for j = (self.cur or 1) - 1, 1, -1 do
		local s = self.steps[j]
		if not s.companion and not s.jump then
			local st = self:State(j, true)
			if st == "open" or st == "wait" then
				self:Push("back", s.key, s.quests[1])
				self.saved.marks[s.key] = nil
				for key in pairs(self.saved.open) do
					if (self.index[key] or 0) >= j then
						self.saved.open[key] = nil
					end
				end
				self.saved.anchor = s.key
				self:Changed("back")
				return true
			end
		end
	end
	return false
end

-- Answer to the dungeon question: yes = with the dungeon. key: the question's key (default: the open one).
-- A later change applies from the current step on.
function RT:AnswerDungeon(yes, key)
	key = key or (self.question and self.question.key)
	if not key then
		return false
	end
	self:Push("dungeon", self.question and self.question.step, nil)
	self.saved.dungeon[key] = yes == true
	self:Changed("dungeon")
	return true
end

-- Answer n at the choose of a step (default: the current one).
function RT:Choose(n, key)
	key = Key(self, key)
	local s = key and self.steps[self.index[key]]
	if not s or not s.choose or type(n) ~= "number" or n < 1 or n > #s.choose then
		return false
	end
	self:Push("choose", key, nil)
	self.saved.picked[key] = n
	self:Changed("choose")
	return true
end

-- Event seen in the game: marks the first step among the current one, the open companions and the next
-- LOOKAHEAD open steps that has this element and no mark yet. node: only elements of this flight point
-- (or without one).
function RT:MarkEvent(verb, node)
	if verb == V.VENDOR then -- node: the merchant's NPC ID (RT:MarkMerchant)
		local hit = self:MarkMerchant(node)
		if hit then
			self:Evaluate()
		end
		return hit
	end
	local cur = self.cur
	if not cur or cur > #self.steps then
		return false -- the end of the route: no step to mark
	end
	local function hasFly(s)
		for _, el in ipairs(s.els) do
			if el[1] == V.FLY then
				return true
			end
		end
		return false
	end
	local function matches(k)
		local s = self.steps[k]
		local mark = self.saved.marks[s.key]
		-- "f": the flight point of a step that also flies; the landing still marks it
		if mark ~= nil and not (mark == "f" and verb ~= V.FP) then
			return false
		end
		for _, el in ipairs(s.els) do
			-- the flight point of the element: fly <node> holds it in el[2], fp <node> in el.node
			local elNode = el[1] == V.FLY and el[2] or el.node
			if el[1] == verb and (node == nil or elNode == nil or elNode == node) then
				return true
			end
		end
		return false
	end
	-- every step on screen that names the event (s204 hidden "fly 23" and s208 after=s204 "fly 23"), else
	-- the first of the next open steps
	local hit = {}
	if matches(cur) then
		hit[#hit + 1] = cur
	end
	for _, k in ipairs(self:Companions(true)) do
		if matches(k) then
			hit[#hit + 1] = k
		end
	end
	if #hit == 0 then
		local seen = 0
		for k = cur + 1, #self.steps do
			if seen >= RT.LOOKAHEAD then
				break
			end
			local st = self:State(k)
			if st == "open" or st == "wait" then
				seen = seen + 1
				if matches(k) then
					hit[1] = k
					break
				end
			end
		end
	end
	if #hit == 0 then
		return false
	end
	for _, k in ipairs(hit) do
		local s = self.steps[k]
		-- the flight point of a step that also flies does not finish its flight
		self.saved.marks[s.key] = (verb == V.FP and hasFly(s)) and "f" or "e"
	end
	if verb == V.HS then
		local west, north, inst = call(self.world, "Position")
		self.hearth =
			{ west = west, north = north, inst = inst, map = call(self.world, "Map"), at = call(self.world, "Time") }
	end
	self:Evaluate()
	return true
end

-- Merchant steps (owner 27.12.2026, HF-1227) -------------------------------------------------------------

-- NPCs whose merchant window ends merchant step s: the NPC of its `vendor` element, else its `target` NPCs, else its
-- `scan` NPCs (a wandering merchant); nil when it names none (any merchant).
local function merchantNpcs(s)
	local out
	for _, verb in ipairs({ V.VENDOR, V.TARGET, V.SCAN }) do
		for _, el in ipairs(s.els) do
			if el[1] == verb and el[2] and el[2] ~= 0 then
				out = out or {}
				out[el[2]] = true
			end
		end
		if out then
			return out
		end
	end
	return nil
end

-- The merchant window of npc (nil: unknown) is open: marks the merchant steps on screen it ends (the current step at
-- any merchant, a companion only at its own merchant or, naming none, at any; with later, for steps that came on
-- screen after the window opened, the current step too only at its own); no step further ahead. True when it marked
-- one; the caller evaluates.
function RT:MarkMerchant(npc, later)
	local cur = self.cur
	if not cur or cur > #self.steps then
		return false
	end
	local hit = false
	local function try(k, current)
		local s = self.steps[k]
		if not s.sells or self.saved.marks[s.key] ~= nil then
			return
		end
		local own = merchantNpcs(s)
		if current or not own or (npc and own[npc]) then
			self.saved.marks[s.key] = "e"
			hit = true
		end
	end
	try(cur, not later)
	for _, k in ipairs(self:Companions(true)) do
		try(k, false)
	end
	return hit
end

-- The merchant window opened (npc: its NPC ID or nil) and closed again.
function RT:MerchantOpen(npc)
	self.merchant = { npc = npc }
	if self:MarkMerchant(npc) then
		self:Evaluate()
	end
end

function RT:MerchantClosed()
	self.merchant = nil
end

-- Whether a hearthstone cast just ended and the character still stands where it was cast (the event comes before
-- the move): the steps after it are decided at the new place. Ends with a move of HS_MOVED yards, another instance
-- or map, or after HS_WAIT seconds; without a position or a clock it never holds.
function RT:HearthPending()
	local h = self.hearth
	if not h then
		return false
	end
	local w = self.world
	local west, north, inst = call(w, "Position")
	local now = call(w, "Time")
	local moved = west == nil
		or h.west == nil
		or inst ~= h.inst
		or call(w, "Map") ~= h.map
		or (west - h.west) ^ 2 + (north - h.north) ^ 2 >= RT.HS_MOVED * RT.HS_MOVED
	local late = now == nil or h.at == nil or now - h.at >= RT.HS_WAIT
	if moved or late then
		self.hearth = nil
		return false
	end
	return true
end

-- Whether the current step or an open companion waits for the character's position: a step without
-- counted parts that ends at its goal, or a flight that ends near its flight point. The client then checks
-- the position on a timer (Routes/Guide.lua, outside a fight).
function RT:WantsPosition()
	local function wants(k)
		local s = k and self.steps[k]
		if not s then
			return false
		end
		if s.goal and not s.counted then
			return true
		end
		for _, el in ipairs(s.els) do
			if el[1] == V.FLY then
				return true
			end
		end
		return false
	end
	if self.question then
		return false
	end
	if self.hearth then
		return true -- a hearthstone waits for the move (HearthPending)
	end
	if self.arrival or self.saved.arrive then
		return true -- the arrival follows the character's way
	end
	if wants(self.cur) then
		return true
	end
	for _, k in ipairs(self:Companions(true)) do
		if wants(k) then
			return true
		end
	end
	return false
end

-- The flight map showed which flight points the character knows: { [node] = true | false }. A known point is saved
-- as true, an unknown one as false (the arrival and the condition "flight" read them).
function RT:SeeFlights(known)
	local changed = false
	for node, k in pairs(known or {}) do
		local v = k == true
		if self.saved.flights[node] ~= v then
			self.saved.flights[node] = v
			changed = true
		end
	end
	if changed then
		self:Evaluate()
	end
	return changed
end

-- Quests of the current part of the route for the automation (docs/ROUTE-RUNTIME.md §Format 2): the
-- current step, its companions and the next `ahead` open steps; parts that fall away do not count. A quest with a
-- `manual` accept anywhere in the faction's route is never under accept (owner 27.12.2026): the player takes it.
-- { accept = { [q] = true }, turnin = { [q] = true } }.
function RT:DialogQuests(ahead)
	local out = { accept = {}, turnin = {} }
	local cur = self.cur
	if not cur or cur > #self.steps or self.question then
		return out
	end
	local list = { cur }
	for _, k in ipairs(self:Companions(true)) do
		list[#list + 1] = k
	end
	for _, info in ipairs(self:Upcoming(ahead or 3)) do
		list[#list + 1] = info.index
	end
	for _, k in ipairs(list) do
		for _, el in ipairs(self.steps[k].els) do
			local v = el[1]
			if (v == V.ACCEPT or v == V.TURNIN) and not self:Away(el, self.steps[k]) then
				for _, q in ipairs(questsOf(el)) do
					if v == V.TURNIN then
						out.turnin[q] = true
					elseif not self.manual[q] then
						out.accept[q] = true
					end
				end
			end
		end
	end
	return out
end

-- Flight points the automation may fly to now (docs/ROUTE-RUNTIME.md §Format 2): the open `fly` element of the
-- current step, then of its companions (hidden ones too), in that order; none while a question waits. Every step
-- before the current one is done, fell away or was skipped, and companions open only where the route reaches
-- them, so a flight further ahead never counts. { node, ... }
function RT:Flights()
	local out = {}
	if self.arrival then
		if self.arrival.node then
			out[1] = self.arrival.node
		end
		return out
	end
	local cur = self.cur
	if not cur or cur > #self.steps or self.question then
		return out
	end
	local list = { cur }
	for _, k in ipairs(self:Companions(true)) do
		list[#list + 1] = k
	end
	local seen = {}
	for _, k in ipairs(list) do
		local s = self.steps[k]
		for _, el in ipairs(s.els) do
			local node = el[1] == V.FLY and el[2]
			if node and not seen[node] and not self:Done(s, el) then
				seen[node] = true
				out[#out + 1] = node
			end
		end
	end
	return out
end

-- Flight point a flight step starts from: the point on the same continent nearest to the step's place (its last
-- `goto` that is not `via`), at most RT.ORIGIN_RADIUS away; nil without a place or such a point. The places of
-- the version 1 flight steps lie at most 5.2 yards from their flight point (measured 2026-12-21).
function RT:FlightOrigin(i)
	local s = self.steps[i]
	local g = s and s.goal
	local inst = g and self.maps[g[2]]
	if inst == nil or not g[3] then
		return nil
	end
	local best, bestD = nil, RT.ORIGIN_RADIUS * RT.ORIGIN_RADIUS
	for node, p in pairs(self.nodes) do
		if p[1] == inst and p[2] then
			local dx, dy = g[3] - p[2], g[4] - p[3]
			local d = dx * dx + dy * dy
			if d <= bestD and (not best or d < bestD or node < best) then
				best, bestD = node, d
			end
		end
	end
	return best
end

-- NPC IDs of the step's `target` elements, { [npc] = true }, or nil without one.
local function targets(s)
	local out
	for _, el in ipairs(s.els) do
		if el[1] == V.TARGET and el[2] then
			out = out or {}
			out[el[2]] = true
		end
	end
	return out
end

-- Merchant and innkeeper steps the automation may act for now (docs/ROUTE-RUNTIME.md §Format 2); empty while
-- a question waits.
--   vendor: { any = true } or { npcs = { [npc] = true } }, from the current step, its companions (hidden ones
--     too) and the steps right before the current one as long as each has no counted part and fell away or is
--     done (at most VENDOR_BACK steps; a merchant step ends when the merchant window opens, other steps without a
--     counted part within 10 yards of their goal). The NPC is the one of the `vendor` element, else the step's
--     `target` NPCs; without either, any merchant.
--   home: { area = areaID, npcs = { [npc] = true } or nil } for the open `sethome` element of the current step
--     or a companion (only while the hearthstone of that step is not set).
--   bank: { what = 1 take or 2 put, items = { itemID, ... }, key = step key } for the open `bank` element of the
--     current step or a companion (a bank step stays current until its items are where it wants them).
function RT:Services()
	local out = {}
	local cur = self.cur
	if not cur or self.question then
		return out
	end
	local list, back = {}, {} -- back: steps before the current one, for the merchant only
	if cur <= #self.steps then
		list[1] = cur
		for _, k in ipairs(self:Companions(true)) do
			list[#list + 1] = k
		end
	end
	for k = math.min(cur, #self.steps + 1) - 1, math.max(1, cur - RT.VENDOR_BACK), -1 do
		local s = self.steps[k]
		if s.counted then
			break -- a step with a counted part: the character went on from there
		end
		local st = self:State(k)
		if st ~= "away" then
			if st ~= "done" or not s.goal then
				break
			end
			list[#list + 1] = k
			back[k] = true
		end
	end
	for _, k in ipairs(list) do
		local s = self.steps[k]
		for _, el in ipairs(s.els) do
			local v = el[1]
			if v == V.VENDOR then
				local npc = el[2] ~= 0 and el[2] or nil
				local npcs = npc and { [npc] = true } or targets(s)
				if not npcs then
					out.vendor = { any = true }
				elseif not (out.vendor and out.vendor.any) then
					out.vendor = out.vendor or { npcs = {} }
					for id in pairs(npcs) do
						out.vendor.npcs[id] = true
					end
				end
			elseif v == V.SETHOME and not back[k] and el.area and not out.home and not self:Done(s, el) then
				out.home = { area = el.area, npcs = targets(s) }
			elseif v == V.BANK and not back[k] and not out.bank and not self:Done(s, el) then
				out.bank = { what = el[2], items = copy(el[3]), key = s.key }
			end
		end
	end
	return out
end

-- Quests of the route: { [q] = true } (Blizzard's quest tracker).
function RT:Quests()
	local out = {}
	for _, s in ipairs(self.steps) do
		for _, q in ipairs(s.quests) do
			out[q] = true
		end
	end
	return out
end

-- XP balance of version 1: level and points only (the zone forecast of format 1 has no place in it).
function RT:Balance()
	local xp, xpMax, rested = call(self.world, "XP")
	xp, xpMax = xp or 0, xpMax or 0
	local b = {
		level = call(self.world, "Level") or 1,
		xp = xp,
		xpMax = xpMax,
		rested = rested or 0,
		toLevel = math.max(0, xpMax - xp),
		estimate = true,
	}
	if xpMax <= 0 then
		b.stopped = true
	end
	return b
end

-- Arrival (rule E3) ------------------------------------------------------------------------------------

-- World position of a goto element: west, north, instance; nil when the client cannot place it.
function RT:GotoPos(el)
	if el.pct then
		return call(self.world, "ToWorld", el[2], el[3], el[4])
	end
	local inst = self.maps[el[2]]
	if inst == nil or not el[3] then
		return nil
	end
	return el[3], el[4], inst
end

local function dist(aw, an, bw, bn)
	local dx, dy = aw - bw, an - bn
	return math.sqrt(dx * dx + dy * dy)
end

-- The ways the arrival knows, from the route itself: flight points where a step of any
-- module stands at the flight master ({ [node] = { w, n, inst, map } }: the place of an `fp` step, or of a `fly` step's
-- start, the flight point nearest to it within ORIGIN_RADIUS), the flight legs between them (opts.legs, seconds) and
-- the crossings to another continent (a step with a goto and a travel to a map of another continent: from its goto to
-- the first goto on that continent after it in the module). Built once.
function RT:ArrivalNet()
	if self.net then
		return self.net
	end
	local net = { nodes = {}, links = {}, legs = {} }
	self.net = net
	local function nearestNode(gw, gn, inst)
		local best, bestD = nil, RT.ORIGIN_RADIUS
		for node, p in pairs(self.nodes) do
			if p[1] == inst and p[2] then
				local d = dist(gw, gn, p[2], p[3])
				if d <= bestD and (not best or d < bestD or node < best) then
					best, bestD = node, d
				end
			end
		end
		return best
	end
	local mods = {}
	for key in pairs(self.allModules) do
		mods[#mods + 1] = key
	end
	table.sort(mods)
	local seenLink = {}
	for _, key in ipairs(mods) do
		local list = self.allModules[key].steps or {}
		for j, st in ipairs(list) do
			local goal, last
			for _, el in ipairs(st) do
				if el[1] == V.GOTO then
					last = el -- a crossing may lead there over waypoints only (the tower outside Undercity)
					if not el.via then
						goal = el
					end
				end
			end
			goal = goal or last
			local gw, gn, gi
			if goal then
				gw, gn, gi = self:GotoPos(goal)
			end
			if gi ~= nil then
				for _, el in ipairs(st) do
					local node
					if el[1] == V.FP and el.node then
						node = el.node
					elseif el[1] == V.FLY then
						node = nearestNode(gw, gn, gi)
					end
					if node and not net.nodes[node] then
						net.nodes[node] = { gw, gn, gi, goal[2] }
					end
					local to = el[1] == V.TRAVEL and el[3] or nil
					local ti = to and self.maps[to] or nil
					local sig = ti ~= nil and ("%d:%d:%d"):format(math.floor(gw / 50), math.floor(gn / 50), to) or nil
					if sig and to ~= goal[2] and not seenLink[sig] then
						seenLink[sig] = true
						local link = { from = { gw, gn, gi, goal[2] }, map = to }
						-- the landing: the first point after the ride on the other continent, on the same continent the
						-- first one in the target zone (a waypoint too: the zeppelin to Stranglethorn lands at one)
						for k = j + 1, #list do
							for _, e2 in ipairs(list[k]) do
								if e2[1] == V.GOTO and not link.to then
									local aw, an, ai = self:GotoPos(e2)
									if ai == ti and (ti ~= gi or e2[2] == to) then
										link.to = { aw, an, ai, e2[2] }
									end
								end
							end
							if link.to then
								break
							end
						end
						net.links[#net.links + 1] = link
					end
				end
			end
		end
	end
	-- a crossing lands where the way back starts (the zeppelin from Tirisfal lands at the tower in Durotar the route
	-- leaves from to Tirisfal), else at the next place of its module on the other continent; one without either is no
	-- way the arrival knows. A zone change on one continent is a ride (the zeppelin from Tirisfal to Stranglethorn)
	-- only when it lands RIDE_MIN yards or more from where it departs; walking into the next zone is the walk itself.
	local found = {}
	for _, l in ipairs(net.links) do
		for _, back in ipairs(net.links) do
			if back.from[4] == l.map and back.map == l.from[4] then
				l.to = back.from
				break
			end
		end
		if l.to and (l.to[3] ~= l.from[3] or dist(l.from[1], l.from[2], l.to[1], l.to[2]) >= RT.RIDE_MIN) then
			found[#found + 1] = l
		end
	end
	net.links = found
	for k, secs in pairs(self.legs) do
		local a, b = k:match("^(%d+)>(%d+)$")
		a, b = tonumber(a), tonumber(b)
		if a and b and net.nodes[a] and net.nodes[b] and type(secs) == "number" then
			net.legs[a] = net.legs[a] or {}
			net.legs[a][b] = secs
		end
	end
	return net
end

-- Whether the arrival may use flight point node: true when the flight map showed it known, false when it showed
-- it unknown, nil when no flight map said so yet (the arrival then counts on it; the map at the flight master
-- settles it and the arrival plans again).
function RT:FlightUsable(node)
	return self.saved.flights[node] ~= false
end

-- Quickest flight from node a to every flight point over legs between usable points: { [node] = seconds }.
function RT:FlightTimes(a)
	local cache = self.flightCache -- within one RT:Arrival the flight map cannot change
	if cache and cache[a] then
		return cache[a]
	end
	local net = self:ArrivalNet()
	local t, done = { [a] = 0 }, {}
	while true do
		local best
		for node, v in pairs(t) do
			if not done[node] and (not best or v < t[best]) then
				best = node
			end
		end
		if not best then
			break
		end
		done[best] = true
		for b, secs in pairs(net.legs[best] or {}) do
			if self:FlightUsable(b) and (t[b] == nil or t[best] + secs < t[b]) then
				t[b] = t[best] + secs
			end
		end
	end
	if cache then
		cache[a] = t
	end
	return t
end

-- The quickest way between two places on one continent: seconds and, when a flight is quicker by ARRIVAL_GAIN,
-- the flight { origin = node, node = destination node }.
function RT:Way(aw, an, bw, bn, inst, speed, noRide)
	local net = self:ArrivalNet()
	local walk = dist(aw, an, bw, bn) / speed
	local origins = {}
	for node, p in pairs(net.nodes) do
		if p[3] == inst and self:FlightUsable(node) then
			origins[#origins + 1] = { node = node, d = dist(aw, an, p[1], p[2]) }
		end
	end
	table.sort(origins, function(x, y)
		if x.d ~= y.d then
			return x.d < y.d
		end
		return x.node < y.node
	end)
	local best, bestCost = nil, walk - RT.ARRIVAL_GAIN
	for n = 1, math.min(RT.ARRIVAL_ORIGINS, #origins) do
		local o = origins[n]
		for node, secs in pairs(self:FlightTimes(o.node)) do
			local p = net.nodes[node]
			if node ~= o.node and p[3] == inst then
				local cost = o.d / speed + secs + RT.FLIGHT_EXTRA + dist(p[1], p[2], bw, bn) / speed
				if cost < bestCost or (cost == bestCost and best and node < best.node) then
					best, bestCost = { kind = "fly", origin = o.node, node = node }, cost
				end
			end
		end
	end
	-- a ride the route takes on this continent (the zeppelin from Tirisfal to Stranglethorn), then on as above
	if not noRide then
		for _, l in ipairs(net.links) do
			if l.from[3] == inst and l.to[3] == inst then
				local rest = self:Way(l.to[1], l.to[2], bw, bn, inst, speed, true)
				local cost = dist(aw, an, l.from[1], l.from[2]) / speed + RT.CROSS_SECONDS + rest
				if cost < bestCost then
					best, bestCost = { kind = "cross", link = l }, cost
				end
			end
		end
	end
	if best then
		return bestCost, best
	end
	return walk, nil
end

-- Elements by which the route changes the place from wherever the character stands (hearthstone, death, a teleport
-- spell): the arrival leaves such a step to the route, as the current step and as a companion beside it. A flight or
-- a ride starts at a place, so the arrival leads there. The teleports are the spells Efficient Games recorded as
-- teleports in Forever 1.60.1 (game_rules teleports: Moonglade, Undercity, Thunder Bluff, Orgrimmar).
local ANYWHERE = { [V.HS] = true, [V.DEATHSKIP] = true }
RT.TELEPORTS = { [18960] = true, [3563] = true, [3566] = true, [3567] = true }
local function ownWay(el)
	return ANYWHERE[el[1]] or (el[1] == V.CAST and RT.TELEPORTS[el[2]] == true)
end

-- Whether an element by which the route changes the place holds here: a death skip only on the continent of its
-- step (its goal, else the current step's); dying elsewhere leads to another graveyard. Hearthstone and teleports
-- hold anywhere.
function RT:OwnWayHere(s, el)
	if el[1] ~= V.DEATHSKIP then
		return true
	end
	local _, _, here = call(self.world, "Position")
	local goal = s.goal or (self.steps[self.cur] and self.steps[self.cur].goal)
	local inst = goal and select(3, self:GotoPos(goal))
	return here == nil or inst == nil or here == inst
end

-- Goal of the arrival: the place of the current step; at the entry (ahead = true) also of the next open step with a
-- place when the steps before it have none. nil at a step by which the route changes the place itself, and while a
-- companion beside the current step does so (a hearthstone or teleport with until=).
function RT:ArrivalGoal(ahead)
	for _, k in ipairs(self:Companions(true)) do
		local c = self.steps[k]
		local st = self:State(k)
		if st == "open" or st == "wait" then
			for _, el in ipairs(c.els) do
				-- a cast and a death skip are no counted elements: the companion holds the arrival while it is open
				if
					ownWay(el)
					and self:OwnWayHere(c, el)
					and (el[1] == V.CAST or el[1] == V.DEATHSKIP or not self:Done(c, el))
				then
					return nil
				end
			end
		end
	end
	local i = self.cur
	local seen = 0
	while i and self.steps[i] and seen <= RT.ARRIVAL_LOOK do
		local s = self.steps[i]
		local st = self:State(i)
		if st == "open" or st == "wait" then
			for _, el in ipairs(s.els) do
				if ownWay(el) and self:OwnWayHere(s, el) then
					return nil
				end
			end
			if s.goal then
				local w, n, inst = self:GotoPos(s.goal)
				if w then
					return w, n, inst, s.goal[2], s
				end
				return nil
			end
			if not ahead then
				return nil
			end
			seen = seen + 1
		end
		i = i + 1
	end
	return nil
end

-- The arrival now: nil, or { kind = "fly" | "cross", view, node, map, sig } for the first leg the window shows.
function RT:Arrival()
	self.flightCache = {}
	local leg = self:ArrivalLeg()
	self.flightCache = nil
	return leg
end

function RT:ArrivalLeg()
	local saved = self.saved
	if self.question or not self.cur or self.cur > #self.steps then
		return nil
	end
	local pw, pn, pinst = call(self.world, "Position")
	if not pw then
		return nil -- an instance: the arrival waits
	end
	local gw, gn, ginst, gmap, gs = self:ArrivalGoal(saved.arrive)
	if not gw or not gs then
		return nil
	end
	local other = ginst ~= pinst
	if not saved.arrive and not other then
		return nil
	end
	if saved.arriveOff and saved.arriveOff == gs.key then
		return nil -- the player declined the arrival to this step
	end
	local level = call(self.world, "Level") or 1
	local speed = level >= RT.RIDE_LEVEL and RT.RIDE or RT.WALK
	local net = self:ArrivalNet()
	local leg
	if not other then
		local _, first = self:Way(pw, pn, gw, gn, pinst, speed)
		if not first then
			saved.arrive = nil -- walking is quickest: the route's own step leads on
			return nil
		end
		leg = first
	else
		-- one crossing, or two over a third continent (Eastern Kingdoms, Kalimdor, the Skyborne's island)
		local bestCost
		local function consider(l, rest)
			local c1, first = self:Way(pw, pn, l.from[1], l.from[2], pinst, speed)
			local cost = c1 + RT.CROSS_SECONDS + rest
			if not bestCost or cost < bestCost then
				bestCost = cost
				leg = first or { kind = "cross", link = l }
			end
		end
		for _, l in ipairs(net.links) do
			if l.from[3] == pinst and l.to[3] == ginst then
				consider(l, (self:Way(l.to[1], l.to[2], gw, gn, ginst, speed)))
			elseif l.from[3] == pinst then
				for _, l2 in ipairs(net.links) do
					if l2.from[3] == l.to[3] and l2.to[3] == ginst then
						local mid = self:Way(l.to[1], l.to[2], l2.from[1], l2.from[2], l.to[3], speed)
						local last = self:Way(l2.to[1], l2.to[2], gw, gn, ginst, speed)
						consider(l, mid + RT.CROSS_SECONDS + last)
					end
				end
			end
		end
		if not leg then
			return nil -- no crossing in the route: the window says the goal lies on another continent
		end
	end
	local view
	if leg.kind == "fly" then
		local o, d = net.nodes[leg.origin], net.nodes[leg.node]
		view = { { V.GOTO, o[4], o[1], o[2], 10 }, { V.TRAVEL, 2, d[4], arrive = "fly" } }
		leg.map, leg.sig = d[4], "fly:" .. leg.origin .. ">" .. leg.node
	else
		local f = leg.link.from
		view = { { V.GOTO, f[4], f[1], f[2], 30 }, { V.TRAVEL, 0, leg.link.map, arrive = "cross" } }
		leg.map, leg.sig = leg.link.map, "cross:" .. f[4] .. ">" .. leg.link.map
	end
	leg.view, leg.goalMap, leg.goalKey = view, gmap, gs.key
	leg.sig = leg.sig .. ":" .. gs.key
	return leg
end

-- The window's step during the arrival.
function RT:ArrivalInfo(a)
	local at, of = R.ModulePlace(self, self.cur)
	return {
		index = self.cur,
		total = #self.steps,
		at = at,
		of = of,
		key = RT.ARRIVAL_KEY,
		kind = "other",
		quests = {},
		step = a.view,
		arrival = { kind = a.kind, map = a.goalMap, node = a.node, origin = a.origin },
		companions = {},
		trivial = {},
	}
end

-- Check or skip during the arrival: the player goes their own way to the step; the arrival to it ends.
function RT:EndArrival(key)
	if not self.arrival or (key ~= nil and key ~= RT.ARRIVAL_KEY) then
		return false
	end
	self.saved.arrive = nil
	self.saved.arriveOff = self.arrival.goalKey
	self:Changed("arrival")
	return true
end
