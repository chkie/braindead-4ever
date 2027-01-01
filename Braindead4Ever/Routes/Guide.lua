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

-- Routes/Guide.lua: module "route". Connects the route runtime with the game: Runtime.lua for data in
-- format 1, Runtime2.lua for data in format 2 (version 1). Picks the route for faction, race and class,
-- feeds quest, level, zone, position and XP events in, saves progress per character and offers the
-- interface of the step window. Interface: docs/ROUTE-RUNTIME.md.
-- Quest events: abandon vs. turn-in after QUEST_REMOVED via the completion flag 1 s later, because
-- Forever sends QUEST_TURNED_IN late or not at all (brain chapter 06 §3, §4).
local _, ns = ...
local U, M, Guard = ns.Util, ns.Modules, ns.Guard
local R, RT, P = ns.Routes, ns.Runtime, ns.Prereq
local RT2 = ns.Runtime2
local Num, Str = U.Num, U.Str

local Route = {
	MODES = { speed = true }, -- the explorer route of version 0.9 is gone (FU-1220)
	EVENTS = {
		StepChanged = true,
		RouteRecalculated = true,
		XPBalance = true,
		QuestAbandoned = true,
		OfferChanged = true,
		NotOffered = true, -- the giver did not offer the quest of the step (Route.Offers)
	},
	EVALUATE_DELAY = 0.1, -- quest events come in bursts; one evaluation per burst
	JOB_BUDGET = 0.002, -- seconds of replanning per frame outside a fight (brain chapter 21 §6.2)
	REMOVED_DELAY = 1, -- completion flag check after QUEST_REMOVED (Questie, chapter 06 §3)
	TAXI_DELAY = 1, -- UnitOnTaxi after PLAYER_CONTROL_LOST (as Collector/Collect.lua)
	HEARTHSTONE_SPELL = 8690, -- spell of the hearthstone, item 6948 (client data, brain chapter 14 §4.6)
	-- C_Trainer.GetTrainerType: 0 general (class trainers), 2 professions, 3 pets (Forever UI source,
	-- TrainerConstantsDocumentation); a `train` step is the class trainer, so 2 and 3 do not count
	OTHER_TRAINER = { [2] = true, [3] = true },
	SAVE_FORMAT = 1,
	SAVE_FORMAT2 = 2, -- progress of a route in format 2; a saved state of format 1 starts at the entry
	ARRIVAL_TICK = 1, -- seconds between position checks while a step waits for arrival (outside a fight)
	-- zone texts an area condition is compared with (C_Map.GetAreaInfo gives the area's name)
	ZONE_TEXTS = { "GetSubZoneText", "GetMinimapZoneText", "GetRealZoneText", "GetZoneText" },
	CONTINENT = 2, -- Enum.UIMapType.Continent (Forever UI source, MapConstantsDocumentation)
}
ns.Route = Route

local LISTENER = "route-listener" -- errors of other modules' callbacks are recorded under this name
local api = {} -- optional client functions
local listeners = {} -- event -> { { owner, fn }, ... }
local rt, root -- runtime; BraindeadForeverCharDB.route
local store -- prerequisite observations, account-wide (BraindeadForeverDB.prereq)
local modules -- compiled modules of the played faction (read only)
local turnedIn = {} -- quests handed in this session (QUEST_TURNED_IN), the flag can lag behind
local levelSeen -- PLAYER_LEVEL_UP payload; UnitLevel can lag behind
local evalQueued, balanceQueued, offerQueued = false, false, false
local offer -- open question of the replanning (Routes/Replan.lua), or nil
local driver -- frame whose OnUpdate runs the replanning job one slice per frame
local lastXP, lastMax
local onTaxi = false -- on a flight since PLAYER_CONTROL_LOST (landing marks a `travel fly` step)
local discovered -- flight points of the player's continent { [node] = known }, false: none, nil: ask again
local nodeNames = {} -- names of the flight points the client listed { [node] = "Orgrimmar, Durotar" }

-- Name of an area (AreaTable ID) from the client, nil when it cannot tell.
local function AreaName(area)
	local name = api.GetAreaInfo and Str(api.GetAreaInfo(area))
	if name == "" then
		return nil
	end
	return name
end

-- Callbacks -------------------------------------------------------------------------------------

-- fn(owner, ...) like Blizzard's CallbackRegistry. One callback per owner and event.
function Route.RegisterCallback(event, owner, fn)
	assert(Route.EVENTS[event], "unknown route event")
	assert(owner ~= nil and type(fn) == "function", "owner and function required")
	local list = listeners[event] or {}
	listeners[event] = list
	for _, l in ipairs(list) do
		if l.owner == owner then
			l.fn = fn
			return
		end
	end
	list[#list + 1] = { owner = owner, fn = fn }
end

function Route.UnregisterCallback(event, owner)
	local list = listeners[event] or {}
	for i = #list, 1, -1 do
		if list[i].owner == owner then
			table.remove(list, i)
		end
	end
end

-- A failing listener is recorded in the error buffer and does not stop the others.
local function Fire(event, ...)
	for _, l in ipairs(listeners[event] or {}) do
		Guard.Call(LISTENER, l.fn, l.owner, ...)
	end
end

-- World: the client state the runtime reads. Every value goes through Num/Str (secret values).
-- Whether the character discovered the flight point; nil for a point of another continent.
local function FlightKnown(node)
	if discovered == nil then
		discovered = false
		local map = Num(C_Map.GetBestMapForUnit("player"))
		for _ = 1, 8 do
			local info = map and api.GetMapInfo and api.GetMapInfo(map)
			if type(info) ~= "table" or Num(info.mapType) == Route.CONTINENT then
				break
			end
			map = Num(info.parentMapID)
		end
		local list = map and api.GetTaxiNodesForMap and api.GetTaxiNodesForMap(map)
		if type(list) == "table" then
			discovered = {}
			for _, n in ipairs(list) do
				local id = Num(n.nodeID)
				if id then
					discovered[id] = n.isUndiscovered ~= true
					nodeNames[id] = Str(n.name) or nodeNames[id]
				end
			end
		end
	end
	if not discovered then
		return nil
	end
	return discovered[node]
end

local world = {
	IsFlagged = function(q)
		return turnedIn[q] == true or C_QuestLog.IsQuestFlaggedCompleted(q) == true
	end,
	InLog = function(q)
		return Num(C_QuestLog.GetLogIndexForQuestID(q)) ~= nil
	end,
	IsComplete = function(q)
		return C_QuestLog.IsComplete(q) == true
	end,
	-- Objective progress (entry anchor, brain chapter 21 §6.1): an objective with a count above zero.
	Progress = function(q)
		if C_QuestLog.IsComplete(q) == true then
			return true
		end
		local list = api.GetQuestObjectives and api.GetQuestObjectives(q)
		for _, o in ipairs(type(list) == "table" and list or {}) do
			if o.finished == true or (Num(o.numFulfilled) or 0) > 0 then
				return true
			end
		end
		return false
	end,
	Level = function()
		local level = Num(UnitLevel("player")) or 1
		return math.max(level, levelSeen or 0)
	end,
	Map = function()
		return Num(C_Map.GetBestMapForUnit("player"))
	end,
	-- Seconds of the client clock (the hearthstone waits for the move, Runtime2 HearthPending).
	Time = function()
		return GetTime()
	end,
	MapParent = function(map)
		local info = api.GetMapInfo and api.GetMapInfo(map)
		return info and Num(info.parentMapID) or nil
	end,
	XP = function()
		local rested = api.GetXPExhaustion and Num(api.GetXPExhaustion()) or 0
		return Num(UnitXP("player")) or 0, Num(UnitXPMax("player")) or 0, rested
	end,
	-- GetQuestLogRewardXP is undocumented and may vanish (Polestar): optional, only for quests in the log.
	RewardXP = function(q)
		if not api.GetQuestLogRewardXP or Num(C_QuestLog.GetLogIndexForQuestID(q)) == nil then
			return nil
		end
		local ok, xp = pcall(api.GetQuestLogRewardXP, q)
		return ok and Num(xp) or nil
	end,
	ItemCount = function(item)
		return api.GetItemCount and Num(api.GetItemCount(item)) or 0
	end,
	-- World position (west, north) and instance, for reordering a block from where the player stands;
	-- nil inside instances (restricted there).
	Position = function()
		if not api.UnitPosition then
			return nil
		end
		local north, west, _, inst = api.UnitPosition("player")
		return Num(west), Num(north), Num(inst)
	end,
	InCombat = function()
		return api.InCombatLockdown ~= nil and api.InCombatLockdown() == true
	end,
	-- Format 2 (Routes/Runtime2.lua). nil means the client cannot tell: the runtime lets such a condition
	-- hold. Every function is in Blizzard's UI source of Forever (branch forever, 1.60.1.71542,
	-- Blizzard_APIDocumentationGenerated or Blizzard's own use).
	Objective = function(q, n)
		local list = api.GetQuestObjectives and api.GetQuestObjectives(q)
		local o = type(list) == "table" and list[n] or nil
		if type(o) ~= "table" then
			return nil
		end
		return o.finished == true
	end,
	SpellKnown = function(spell)
		local fn = api.IsSpellKnown or api.IsPlayerSpell
		if not fn then
			return nil
		end
		return fn(spell) == true
	end,
	-- The character is in the area: its name is the subzone, minimap, real or zone text.
	InArea = function(area)
		local name = AreaName(area)
		if not name then
			return nil
		end
		local asked = false
		for _, fn in ipairs(Route.ZONE_TEXTS) do
			local f = api[fn]
			if f then
				asked = true
				if Str(f()) == name then
					return true
				end
			end
		end
		if not asked then
			return nil
		end
		return false
	end,
	-- The hearthstone is bound to the area (GetBindLocation gives the area's name).
	Home = function(area)
		local name = AreaName(area)
		local bind = api.GetBindLocation and Str(api.GetBindLocation())
		if not (name and bind) then
			return nil
		end
		return bind == name
	end,
	BagCount = function(item)
		return api.GetItemCount and Num(api.GetItemCount(item)) or nil
	end,
	-- Item ID in an inventory slot, 0 when it is empty.
	Equipped = function(slot)
		if not api.GetInventoryItemID then
			return nil
		end
		return Num(api.GetInventoryItemID("player", slot)) or 0
	end,
	-- Value of the item in an inventory slot: stat 1 dps, 2 armor, 3 quality; an empty slot counts as 0.
	-- Dps and armor stay unknown: the keys of C_Item.GetItemStats are not in Blizzard's UI source.
	Gear = function(slot, stat)
		if api.GetInventoryItemID and not Num(api.GetInventoryItemID("player", slot)) then
			return 0
		end
		if stat == 3 and api.GetInventoryItemQuality then
			return Num(api.GetInventoryItemQuality("player", slot)) or 0
		end
		return nil
	end,
	Money = function()
		return api.GetMoney and Num(api.GetMoney()) or nil
	end,
	-- Money plus the sell value of the grey items in the bags (Backpack to Bag_4, as UI/Auto.lua): what the merchant
	-- step sells ("Verkauf deinen Müll.", the merchant automation sells grey only), so a step that ends at an amount
	-- leaves at least that much copper after the sale. Nil while the client does not know the quality or the sell
	-- price of an item in the bags.
	Worth = function()
		local total = api.GetMoney and Num(api.GetMoney())
		if not (total and api.GetContainerNumSlots and api.GetContainerItemInfo and api.GetItemInfo) then
			return nil
		end
		for bag = 0, 4 do
			for slot = 1, Num(api.GetContainerNumSlots(bag)) or 0 do
				local info = api.GetContainerItemInfo(bag, slot)
				local item = type(info) == "table" and Num(info.itemID)
				if item and info.hasNoValue ~= true then
					local quality = Num(info.quality)
					if not quality then
						return nil
					end
					if quality == 0 then
						local price = Num((select(11, api.GetItemInfo(item))))
						if not price then
							return nil
						end
						total = total + price * (Num(info.stackCount) or 1)
					end
				end
			end
		end
		return total
	end,
	-- Remaining cooldown in seconds: what 1 item, 2 spell (the global cooldown does not count).
	Cooldown = function(what, id)
		local start, duration
		if what == 1 then
			if not api.GetItemCooldown then
				return nil
			end
			start, duration = api.GetItemCooldown(id)
		else
			local info = api.GetSpellCooldown and api.GetSpellCooldown(id)
			if type(info) ~= "table" then
				return nil
			end
			if info.isOnGCD == true then
				return 0
			end
			start, duration = info.startTime, info.duration
		end
		start, duration = Num(start), Num(duration)
		if not (start and duration) then
			return nil
		end
		if start <= 0 or duration <= 0 then
			return 0
		end
		return math.max(0, start + duration - GetTime())
	end,
	Aura = function(spell)
		if not api.GetPlayerAuraBySpellID then
			return nil
		end
		local ok, aura = pcall(api.GetPlayerAuraBySpellID, spell)
		if not ok then
			return nil
		end
		return aura ~= nil
	end,
	-- Rank in a skill line, 0 when the character does not have it.
	Skill = function(line)
		if not api.GetSkillLineInfoByID then
			return nil
		end
		local info = api.GetSkillLineInfoByID(line)
		return type(info) == "table" and Num(info.rank) or 0
	end,
	-- Standing with a faction, 1 hated to 8 exalted.
	Rep = function(faction)
		local data = api.GetFactionDataByID and api.GetFactionDataByID(faction)
		return type(data) == "table" and Num(data.reaction) or nil
	end,
	FlightKnown = function(node)
		return FlightKnown(node)
	end,
	-- Name of a flight point of the player's continent as the client lists it, nil when it cannot tell.
	FlightName = function(node)
		if not nodeNames[node] and discovered == nil then
			FlightKnown(node)
		end
		return nodeNames[node]
	end,
	-- World position (west, north, instance) of a map position in percent, as UnitPosition gives it.
	ToWorld = function(map, x, y)
		if not (api.GetWorldPosFromMapPos and CreateVector2D) then
			return nil
		end
		local cont, pos = api.GetWorldPosFromMapPos(map, CreateVector2D(x / 100, y / 100))
		if not (cont and pos) then
			return nil
		end
		local north, west = pos:GetXY()
		return Num(west), Num(north), Num(cont)
	end,
	Trivial = function(q)
		if not api.IsQuestTrivial then
			return nil
		end
		return api.IsQuestTrivial(q) == true
	end,
}
Route.world = world

-- Replanning job (Routes/Replan.lua): one slice of at most JOB_BUDGET per frame, nothing in a fight.
local function Clock()
	return debugprofilestop() / 1000
end

local function Tick()
	if not rt or not rt:RunJob(Clock, Route.JOB_BUDGET) then
		driver:Hide()
	end
end

local function Drive()
	if driver and rt and rt.Busy and rt:Busy() then
		driver:Show()
	end
end

-- Balance and evaluation, bundled per burst of events ---------------------------------------------

local function SendBalance()
	balanceQueued = false
	if rt then
		Fire("XPBalance", rt:Balance())
	end
end

local function QueueBalance()
	if balanceQueued then
		return
	end
	balanceQueued = true
	C_Timer.After(Route.EVALUATE_DELAY, Guard.Wrap("route", SendBalance))
end

local function Evaluate()
	evalQueued = false
	if rt then
		rt:Evaluate()
		Drive()
	end
end

local function QueueEvaluate()
	if evalQueued or not rt then
		return
	end
	evalQueued = true
	C_Timer.After(Route.EVALUATE_DELAY, Guard.Wrap("route", Evaluate))
end

-- Open question of the replanning ("over the plan", switch point): computed after a step change, a
-- recalculation or a level-up, not per frame; OfferChanged when it changes.
local function UpdateOffer()
	offerQueued = false
	local o = rt and rt.Offer and rt:Offer() or nil
	if (o and o.id) ~= (offer and offer.id) then
		offer = o
		Fire("OfferChanged", o)
	else
		offer = o
	end
end

local function QueueOffer()
	if offerQueued then
		return
	end
	offerQueued = true
	C_Timer.After(Route.EVALUATE_DELAY, Guard.Wrap("route", UpdateOffer))
end

local function OnRuntime(event, ...)
	Drive()
	if event == "StepChanged" then
		QueueBalance()
	end
	if event == "StepChanged" or event == "RouteRecalculated" then
		QueueOffer()
	end
	Fire(event, ...)
end

-- Saved state: BraindeadForeverCharDB.route = { mode = "speed", speed = {...} }. Version 0.9 also kept
-- the explorer route, the XP rate and the level section of the time forecast and the run times; they
-- are dropped.
local function Root()
	if type(BraindeadForeverCharDB) ~= "table" then
		BraindeadForeverCharDB = {}
	end
	if type(BraindeadForeverCharDB.route) ~= "table" then
		BraindeadForeverCharDB.route = {}
	end
	local r = BraindeadForeverCharDB.route
	r.explorer, r.rate, r.lvl = nil, nil, nil
	return r
end

local function Build()
	rt, Route.missing, offer = nil, nil, nil
	root = Root()
	local mode = Route.MODES[root.mode] and root.mode or "speed"
	root.mode = mode
	local faction = Str((UnitFactionGroup("player")))
	local _, _, raceID = UnitRace("player")
	local _, _, classID = UnitClass("player")
	raceID, classID = Num(raceID), Num(classID)
	local data = faction and R.Load(faction)
	local v2 = data and data.format == 2 and RT2 ~= nil
	if v2 then
		mode = "speed" -- version 1 has one route
		root.mode = mode
	end
	local version = v2 and Route.SAVE_FORMAT2 or Route.SAVE_FORMAT
	local saved = root[mode]
	local fresh = type(saved) ~= "table" or saved.v ~= version or saved.race ~= raceID or saved.class ~= classID
	-- alternative modules the player chose at switch points (Routes/Replan.lua, stage 2)
	local swap = not v2 and not fresh and type(saved.alts) == "table" and saved.alts or nil
	local steps = faction and raceID and classID and R.Steps(faction, mode, raceID, classID, swap)
	if not steps then
		-- New race/class pairs are announced (brain chapter 14 §1): report, do not fail.
		Route.missing = ("no route for %s %s/%s"):format(tostring(faction), tostring(raceID), tostring(classID))
		Fire("RouteRecalculated", "missing")
		return
	end
	R.Release()
	modules = data.modules
	if fresh then
		saved = { v = version, race = raceID, class = classID }
		root[mode] = saved
	end
	saved.split, saved.dungeons = nil, nil -- module run and hidden dungeon hints of version 0.9
	if v2 then
		rt = RT2.New(steps, data.quests, world, saved, {
			race = raceID,
			class = classID,
			modules = data.modules,
			all = data.modules,
			maps = data.maps,
			nodes = ns.FlightFacts and ns.FlightFacts.nodes,
			legs = ns.FlightFacts and ns.FlightFacts.legs,
		})
		rt.format2 = true
		if not fresh then
			rt:Recheck() -- played without the addon meanwhile? The entry only moves forward.
		end
	else
		rt = RT.New(steps, data.quests, world, saved, {
			race = raceID,
			class = classID,
			modules = data.modules,
			unsure = data.unsure,
			maps = data.maps,
			alts = data.alts,
		})
	end
	rt.data, rt.race, rt.class = data, raceID, classID
	if store and not v2 then
		for q, r in pairs(store:Known()) do
			rt:SetObserved(q, r.state, r.groups)
		end
	end
	rt.notify = OnRuntime
	Fire("RouteRecalculated", "start")
	rt:Evaluate()
	Drive()
	QueueBalance()
end

-- Public interface (docs/ROUTE-RUNTIME.md) --------------------------------------------------------

-- fn nil: the runtime has no such method (format 2 drops replanning, the "later" list and the lost-quest
-- question); the call gives nil.
local function Call(fn, ...)
	if not rt or not fn or not M.IsActive("route") then
		return nil
	end
	return Guard.Call("route", fn, ...)
end

function Route.Current()
	return Call(function()
		return rt:Current()
	end)
end

function Route.Upcoming(n)
	return Call(function()
		return rt:Upcoming(n or 3)
	end) or {}
end

function Route.StepState(key)
	return Call(function()
		local i = rt.index[key]
		return i and rt:StepState(i) or nil
	end)
end

function Route.Check(key)
	return Call(rt and rt.Check, rt, key) == true
end

function Route.Skip(key)
	return Call(rt and rt.Skip, rt, key) == true
end

function Route.Back()
	return Call(rt and rt.Back, rt) == true
end

function Route.Undo()
	return Call(rt and rt.Undo, rt) == true
end

function Route.Pending()
	return rt and rt.Pending and rt:Pending() or nil
end

function Route.ResolveAbandon(choice)
	return Call(rt and rt.ResolveAbandon, rt, choice) == true
end

function Route.Balance()
	return Call(function()
		return rt:Balance()
	end)
end

-- For the step window: follow-up quests a skip takes with it, before anything moves.
function Route.SkipPreview(key)
	return Call(rt and rt.SkipPreview, rt, key)
end

-- Whether a skip of the step (or the answer "skip" to an abandon question) postpones a class chain
-- (KQ-1105): it comes back at the next zone change.
function Route.SkipPostpones(key)
	return Call(rt and rt.Postpones, rt, key) == true
end

function Route.AbandonPreview()
	return Call(rt and rt.AbandonPreview, rt)
end

-- The action Undo takes back ({ kind, key, quest }), nil when there is nothing to undo.
function Route.LastAction()
	return Call(rt and rt.LastAction, rt)
end

-- Compiled module (read only) of a module key or a step key "<module>/<step id>": label, version,
-- levels, steps. For the step window's "provisional" symbol and origin tooltip.
function Route.Module(key)
	if not modules or type(key) ~= "string" then
		return nil
	end
	return modules[key] or modules[key:match("^(.-)/[^/]*$") or ""]
end

function Route.Mode()
	return root and root.mode or nil
end

-- Highest level the route data reaches (the top of the highest module band), or nil without a route.
-- The step window names it at the end of the route (requirement A32: no promise beyond the data).
function Route.TopLevel()
	if not modules then
		return nil
	end
	local top
	for _, m in pairs(modules) do
		local hi = type(m.levels) == "table" and tonumber(m.levels[2])
		if hi and (not top or hi > top) then
			top = hi
		end
	end
	return top
end

-- Format of the route data (1 or 2), nil without a route.
function Route.Format()
	return rt and (rt.format2 and 2 or 1) or nil
end

-- Text of a key of the route data in the client's language (format 2: hint, menu answers), English when
-- the client's language has none; nil without one.
function Route.Text(key)
	local texts = rt and rt.data and rt.data.texts
	if type(texts) ~= "table" or type(key) ~= "string" then
		return nil
	end
	local own, en = texts[GetLocale()], texts.enUS
	return (own and own[key]) or (en and en[key]) or nil
end

-- Answer to the dungeon question of format 2 (Current().question): yes = with the dungeon. key: the
-- question's key, default the open one. True if answered.
function Route.AnswerDungeon(yes, key)
	return Call(rt and rt.AnswerDungeon, rt, yes == true, key) == true
end

-- The level notice of format 2 (Current().levelGap) was shown for this module and direction.
function Route.LevelGapSeen(module, kind)
	return Call(rt and rt.LevelGapSeen, rt, module, kind) == true
end

-- Answer n at the menu (choose) of a step of format 2, default the current step. True if answered.
function Route.Choose(n, key)
	return Call(rt and rt.Choose, rt, n, key) == true
end

-- Prerequisites from player data (Welle 4, docs/ROUTE-RUNTIME.md) -------------------------------

local function Store()
	if not store then
		local db = ns.db or (type(BraindeadForeverDB) == "table" and BraindeadForeverDB) or {}
		db.prereq = type(db.prereq) == "table" and db.prereq or {}
		store = P.New(db.prereq)
	end
	return store
end

-- One observation of quest q (own, from the collector, or received): token of the observer, the
-- quest turned in directly before at the giver (0 = none), whether that turn-in unlocked q, quests
-- done and checked candidates not done. A changed result changes the route at once
-- (RouteRecalculated "prereq"). Returns true when the result for q changed.
function Route.Observe(q, token, link, unlock, done, missing)
	if not M.IsActive("route") then
		return false
	end
	return Guard.Call("route", function()
		local s = Store()
		if not s:Add(q, token, link, unlock, done, missing) then
			return false
		end
		q = tonumber(q)
		local state, groups = s:Result(q)
		if rt and rt.SetObserved and rt:SetObserved(q, state, groups) then
			rt:Changed("prereq")
		end
		return true
	end) == true
end

-- "known" | "observed" | "none" | "incomplete"; nil without a route.
function Route.ChainState(q)
	return Call(rt and rt.ChainState, rt, q)
end

-- Quests that may be prerequisites of q: what observers reported and what the route data names.
function Route.Candidates(q)
	local set = {}
	if store then
		for _, c in ipairs(store:Candidates(q)) do
			set[c] = true
		end
	end
	if rt and rt.Groups then
		for _, group in ipairs(rt:Groups(q)) do
			for _, c in ipairs(group) do
				set[c] = true
			end
		end
	end
	local out = {}
	for c in pairs(set) do
		out[#out + 1] = c
	end
	table.sort(out)
	return out
end

-- Whether an offer of q is worth recording: its prerequisites are not secured by a source, or
-- observers already named candidates for it.
function Route.Wants(q)
	if not M.IsActive("route") then
		return false
	end
	if rt and rt.unsure and rt.unsure[q] then
		return true
	end
	return store ~= nil and #store:Candidates(q) > 0
end

-- Flight points the automation may fly to now: { nodeID, ... } of the current step and its companions
-- (format 2, docs/ROUTE-RUNTIME.md §Format 2); format 1 names no flight point and gives none.
function Route.Flights()
	return Call(function()
		return rt.format2 and rt:Flights() or {}
	end) or {}
end

-- Flight point the flight step `key` starts from (format 2, RT:FlightOrigin), or nil.
function Route.FlightOrigin(key)
	return Call(function()
		local i = rt.format2 and rt.index[key]
		return i and rt:FlightOrigin(i) or nil
	end)
end

-- Merchant and innkeeper the automation may act for now (format 2, RT:Services): { vendor = { any } or
-- { npcs }, home = { area, name, npcs } }; `name` is the area's name from the client (nil when it cannot
-- tell), the name CONFIRM_BINDER and GetBindLocation give. Format 1 gives none.
function Route.Services()
	return Call(function()
		local out = rt.format2 and rt:Services() or {}
		if out.home then
			out.home.name = AreaName(out.home.area)
		end
		return out
	end) or {}
end

-- Quests the route still follows: set { [questID] = true } of the route's quests without the ones the
-- player skipped and their follow-up quests. For Blizzard's quest tracker (UI/QuestWatch.lua).
function Route.Quests()
	return Call(function()
		if rt.format2 then
			return rt:Quests()
		end
		local blocked, out = rt:Blocked(), {}
		for q in pairs(rt.routeQuests) do
			if not blocked[q] then
				out[q] = true
			end
		end
		return out
	end) or {}
end

-- Quests the current part of the route takes and hands in, for the optional automation (UI/Auto.lua):
-- the current step and the next DIALOG_AHEAD open steps, without quests the player skipped and their
-- follow-up quests and without optional quests whose question is not answered yes (RT:OptPending).
-- { accept = { [questID] = true }, turnin = { [questID] = true } }, nil without a route.
-- Steps the route passed (level rule, entry anchor) are not part of it.
Route.DIALOG_AHEAD = 3
function Route.DialogQuests()
	return Call(function()
		if rt.format2 then
			return rt:DialogQuests(Route.DIALOG_AHEAD)
		end
		local out = { accept = {}, turnin = {} }
		local ctx = rt:Context()
		local i, n = rt.cur, 0
		while i and rt.steps[i] and n <= Route.DIALOG_AHEAD do
			if i == rt.cur or (rt:StepState(i, ctx) == "open" and not rt:Passed(i, ctx)) then
				n = n + 1
				for _, el in ipairs(rt.steps[i].els) do
					local v, q = el[1], el[2]
					if not ctx.blocked[q] and not (v == R.VERB.ACCEPT and rt:OptPending(q)) then
						if v == R.VERB.ACCEPT then
							out.accept[q] = true
						elseif v == R.VERB.TURNIN then
							out.turnin[q] = true
						end
					end
				end
			end
			i = i + 1
		end
		return out
	end)
end

-- An NPC listed the quests it offers (GOSSIP_SHOW, QUEST_GREETING; Collector/Collect.lua). kind and id
-- name the NPC (Util.Ref: "c" for a creature), set holds the offered quest IDs. A quest the route set
-- aside comes back when it is offered; an accept of the current part of the route whose giver this NPC
-- is and which it does not offer is set aside (RT:NotOffered). Only creatures with a known single giver
-- (Routes/Data_Npcs.lua): a quest box or a poster lists nothing.
function Route.Offers(kind, id, set)
	return Call(function()
		if type(set) ~= "table" or rt.format2 then
			return false
		end
		local changed = false
		for q in pairs(set) do
			if rt:Offered(q) then
				changed = true
			end
		end
		local Names = ns.NpcNames
		if kind ~= "c" or not id or not (Names and Names.GiverID) then
			return changed
		end
		local dq = Route.DialogQuests()
		for q in pairs(dq and dq.accept or {}) do
			if not set[q] and Names.GiverID(q) == id and rt:NotOffered(q) then
				changed = true
			end
		end
		return changed
	end)
end

-- Open question of the replanning (docs/ROUTE-RUNTIME.md §Replanning), or nil:
-- { kind = "over", id, gap, plan, level, drop } or { kind = "switch", id, plan, level, map, choice, options }.
function Route.Offer()
	if not rt or not M.IsActive("route") then
		return nil
	end
	return offer
end

-- Answers the open question: yes = true takes it (leaves out quests, switches the zone), false keeps the
-- route; the question does not come again. True if answered.
function Route.AnswerOffer(yes)
	return Call(function()
		local o = offer
		if not o then
			return false
		end
		local r, module = rt:AnswerOffer(o.id, yes == true)
		if r == "rebuild" then
			local m = modules and modules[module]
			local first = m and m.steps and m.steps[1]
			rt.saved.anchor = first and (module .. "/" .. first.id) or nil
			Build()
		end
		UpdateOffer()
		return r ~= false
	end) == true
end

-- Quests the route passed on entry although they were neither done nor in the log (anchor rule,
-- docs/ROUTE-RUNTIME.md §Replanning): list of quest IDs in route order, {} when none.
function Route.Earlier()
	return Call(rt and rt.Earlier, rt) or {}
end

-- Last XP gain seen (for the probe check xp.kill).
function Route.LastGain()
	return Route.lastGain
end

-- For diagnostics and tests: the runtime object, nil without a route.
function Route.Runtime()
	return rt
end

-- Current step for the problem report (Core/Report.lua).
ns.CurrentStep = function()
	local c = rt and rt:Current()
	return c and c.key or (rt and "end") or Route.missing
end

-- Events ----------------------------------------------------------------------------------------

local function Init()
	for name, path in pairs({
		GetQuestLogRewardXP = "GetQuestLogRewardXP",
		GetXPExhaustion = "GetXPExhaustion",
		GetMapInfo = "C_Map.GetMapInfo",
		GetItemCount = "C_Item.GetItemCount",
		GetQuestObjectives = "C_QuestLog.GetQuestObjectives",
		UnitPosition = "UnitPosition",
		InCombatLockdown = "InCombatLockdown",
		UnitOnTaxi = "UnitOnTaxi",
		GetTrainerType = "C_Trainer.GetTrainerType",
		-- format 2
		IsSpellKnown = "C_SpellBook.IsSpellKnown",
		IsPlayerSpell = "IsPlayerSpell",
		GetAreaInfo = "C_Map.GetAreaInfo",
		GetSubZoneText = "GetSubZoneText",
		GetMinimapZoneText = "GetMinimapZoneText",
		GetRealZoneText = "GetRealZoneText",
		GetZoneText = "GetZoneText",
		GetBindLocation = "GetBindLocation",
		GetInventoryItemID = "GetInventoryItemID",
		GetInventoryItemQuality = "GetInventoryItemQuality",
		GetMoney = "GetMoney",
		GetContainerNumSlots = "C_Container.GetContainerNumSlots",
		GetContainerItemInfo = "C_Container.GetContainerItemInfo",
		GetItemInfo = "C_Item.GetItemInfo",
		GetItemCooldown = "C_Container.GetItemCooldown",
		GetSpellCooldown = "C_Spell.GetSpellCooldown",
		GetPlayerAuraBySpellID = "C_UnitAuras.GetPlayerAuraBySpellID",
		GetSkillLineInfoByID = "C_SkillInfo.GetSkillLineInfoByID",
		GetFactionDataByID = "C_Reputation.GetFactionDataByID",
		GetTaxiNodesForMap = "C_TaxiMap.GetTaxiNodesForMap",
		GetAllTaxiNodes = "C_TaxiMap.GetAllTaxiNodes",
		GetTaxiMapID = "GetTaxiMapID",
		GetWorldPosFromMapPos = "C_Map.GetWorldPosFromMapPos",
		IsQuestTrivial = "C_QuestLog.IsQuestTrivial",
	}) do
		api[name] = M.Optional(path)
	end
	-- Arrival: a step of format 2 that ends at its goal (or a flight at its flight point) needs the
	-- position, which has no event; checked on a timer outside a fight, only while such a step is open.
	C_Timer.NewTicker(
		Route.ARRIVAL_TICK,
		Guard.Wrap("route", function()
			if rt and rt.WantsPosition and M.IsActive("route") and not world.InCombat() and rt:WantsPosition() then
				Evaluate()
			end
		end)
	)
	driver = CreateFrame("Frame")
	driver:Hide() -- OnUpdate runs only while the frame is shown
	driver:SetScript("OnUpdate", function()
		Guard.Call("route", Tick)
	end)
	Route.driver = driver
	root = Root()
	Store()
end

local function TrackXP()
	local xp, max = Num(UnitXP("player")), Num(UnitXPMax("player"))
	if xp and lastXP then
		local gain = xp - lastXP
		if gain < 0 then -- level-up between two updates: rest of the old level plus the new XP
			gain = (lastMax or lastXP) - lastXP + xp
		end
		if gain > 0 then
			Route.lastGain = { xp = gain, level = Num(UnitLevel("player")), at = GetTime() }
		end
	end
	lastXP, lastMax = xp, max
end

-- Flight point names for the step text (UI/StepText.lua).
function Route.FlightName(node)
	return node and world.FlightName(node) or nil
end

local events = {
	PLAYER_LOGIN = function()
		lastXP, lastMax = Num(UnitXP("player")), Num(UnitXPMax("player"))
		Build()
	end,
	PLAYER_LOGOUT = function()
		-- Write the live table back into whatever BraindeadForeverCharDB holds now (Polestar trap, chapter 15).
		Root()
		if root then
			BraindeadForeverCharDB.route = root
		end
		if store and type(BraindeadForeverDB) == "table" and BraindeadForeverDB.prereq ~= store.db then
			BraindeadForeverDB.prereq = store.db
		end
	end,
	QUEST_ACCEPTED = function(_, _, questID)
		local q = Num(questID)
		if q and rt and rt.OnAccepted then
			rt:OnAccepted(q)
		end
		QueueEvaluate()
	end,
	QUEST_TURNED_IN = function(_, _, questID)
		local q = Num(questID)
		if q then
			turnedIn[q] = true
		end
		QueueEvaluate()
	end,
	QUEST_REMOVED = function(_, _, questID)
		local q = Num(questID)
		if not q then
			return
		end
		C_Timer.After(
			Route.REMOVED_DELAY,
			Guard.Wrap("route", function()
				if rt and rt.OnAbandoned and not world.IsFlagged(q) and not world.InLog(q) then
					rt:OnAbandoned(q)
				end
				QueueEvaluate()
			end)
		)
	end,
	QUEST_LOG_UPDATE = QueueEvaluate,
	QUEST_WATCH_UPDATE = QueueEvaluate,
	-- Forever duel and emote quests progress only with this event and QUEST_LOG_UPDATE (Questie).
	QUEST_LOG_CRITERIA_UPDATE = QueueEvaluate,
	UNIT_QUEST_LOG_CHANGED = function(_, _, unit)
		if unit == "player" then
			QueueEvaluate()
		end
	end,
	ZONE_CHANGED_NEW_AREA = function()
		discovered = nil -- another continent maybe
		QueueEvaluate()
	end,
	BAG_UPDATE_DELAYED = QueueEvaluate,
	-- format 2: conditions and parts on areas, spells, money, gear, skills, reputation, auras, cooldowns
	ZONE_CHANGED = QueueEvaluate,
	ZONE_CHANGED_INDOORS = QueueEvaluate,
	SPELLS_CHANGED = QueueEvaluate,
	LEARNED_SPELL_IN_SKILL_LINE = QueueEvaluate,
	PLAYER_MONEY = QueueEvaluate,
	PLAYER_EQUIPMENT_CHANGED = QueueEvaluate,
	SKILL_LINES_CHANGED = QueueEvaluate,
	UPDATE_FACTION = QueueEvaluate,
	BAG_UPDATE_COOLDOWN = QueueEvaluate,
	SPELL_UPDATE_COOLDOWN = QueueEvaluate,
	UNIT_AURA = function(_, _, unit)
		if unit == "player" then
			QueueEvaluate()
		end
	end,
	PLAYER_LEVEL_UP = function(_, _, level)
		levelSeen = Num(level)
		if rt then
			rt:Recheck() -- played without the route meanwhile? (brain chapter 21 §6.1)
		end
		QueueEvaluate()
		QueueOffer()
		QueueBalance()
	end,
	PLAYER_XP_UPDATE = function(_, _, unit)
		if unit ~= "player" then
			return
		end
		TrackXP()
		QueueBalance()
	end,
	UPDATE_EXHAUSTION = QueueBalance,
	UI_INFO_MESSAGE = function(_, _, _, message)
		if rt and Str(message) and message == ERR_NEWTAXIPATH then
			discovered = nil
			rt:MarkEvent(R.VERB.FP)
		end
	end,
	-- The flight map opens only at a flight master whose flight point the character knows (talking to
	-- an unknown one teaches it first), so an `fp` step is done also when the point was known before.
	TAXIMAP_OPENED = function()
		discovered = nil
		if not rt then
			return
		end
		rt:MarkEvent(R.VERB.FP)
		-- format 2: the flight points the map shows as current or reachable are known (Unreachable can also
		-- mean "known, not connected", chapter 15 §6: no flight there from here)
		if rt.SeeFlights and api.GetTaxiMapID and api.GetAllTaxiNodes then
			local FP = Enum.FlightPathState
			local map = Num(api.GetTaxiMapID())
			local known = {}
			for _, n in ipairs(map and api.GetAllTaxiNodes(map) or {}) do
				local node, state = Num(n.nodeID), Num(n.state)
				-- Unreachable: unknown, or known and not linked from here; either way no flight from here now
				if node and FP then
					known[node] = state == FP.Current or state == FP.Reachable
				end
			end
			rt:SeeFlights(known)
		end
	end,
	HEARTHSTONE_BOUND = function()
		if rt then
			rt:MarkEvent(R.VERB.SETHOME)
		end
	end,
	UNIT_SPELLCAST_SUCCEEDED = function(_, _, unit, _, spellID)
		if rt and Str(unit) == "player" and Num(spellID) == Route.HEARTHSTONE_SPELL then
			rt:MarkEvent(R.VERB.HS)
		end
	end,
	-- format 2: the merchant window ends the merchant steps on screen (steps whose only task is the merchant), with
	-- the merchant automation on or off, also those that come on screen while it is open (RT:MarkMerchant)
	MERCHANT_SHOW = function()
		if rt and rt.format2 then
			local kind, id = U.Ref("npc")
			rt:MerchantOpen(kind == "c" and id or nil)
		end
	end,
	MERCHANT_CLOSED = function()
		if rt and rt.format2 then
			rt:MerchantClosed()
		end
	end,
	TRAINER_SHOW = function()
		if not rt then
			return
		end
		local kind = api.GetTrainerType and Num(api.GetTrainerType())
		if not (kind and Route.OTHER_TRAINER[kind]) then
			rt:MarkEvent(R.VERB.TRAIN)
		end
	end,
	PLAYER_CONTROL_LOST = function()
		if not api.UnitOnTaxi then
			return
		end
		C_Timer.After(
			Route.TAXI_DELAY,
			Guard.Wrap("route", function()
				if api.UnitOnTaxi("player") == true then
					onTaxi = true
				end
			end)
		)
	end,
	PLAYER_CONTROL_GAINED = function()
		if onTaxi then
			onTaxi = false
			if rt and rt.format2 then
				rt:MarkEvent(R.VERB.FLY) -- landed: the flight of the step is done
			elseif rt then
				rt:MarkEvent(R.VERB.TRAVEL, 2) -- 2: travel fly
			end
		end
	end,
}

M.Define("route", {
	core = true,
	requires = {
		funcs = {
			"C_QuestLog.IsQuestFlaggedCompleted",
			"C_QuestLog.GetLogIndexForQuestID",
			"C_QuestLog.IsComplete",
			"C_Map.GetBestMapForUnit",
			"UnitLevel",
			"UnitRace",
			"UnitClass",
			"UnitFactionGroup",
			"UnitXP",
			"UnitXPMax",
		},
		events = { "PLAYER_LOGIN", "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_LOG_UPDATE" },
	},
	optional = {
		funcs = {
			"GetQuestLogRewardXP",
			"GetXPExhaustion",
			"C_Map.GetMapInfo",
			"C_Item.GetItemCount",
			"C_QuestLog.GetQuestObjectives",
			"UnitPosition",
			"InCombatLockdown",
			"UnitOnTaxi",
			"C_Trainer.GetTrainerType",
			"C_SpellBook.IsSpellKnown",
			"IsPlayerSpell",
			"C_Map.GetAreaInfo",
			"GetSubZoneText",
			"GetMinimapZoneText",
			"GetRealZoneText",
			"GetZoneText",
			"GetBindLocation",
			"GetInventoryItemID",
			"GetInventoryItemQuality",
			"GetMoney",
			"C_Container.GetItemCooldown",
			"C_Spell.GetSpellCooldown",
			"C_UnitAuras.GetPlayerAuraBySpellID",
			"C_SkillInfo.GetSkillLineInfoByID",
			"C_Reputation.GetFactionDataByID",
			"C_TaxiMap.GetTaxiNodesForMap",
			"C_TaxiMap.GetAllTaxiNodes",
			"GetTaxiMapID",
			"C_Map.GetWorldPosFromMapPos",
			"C_QuestLog.IsQuestTrivial",
		},
		events = {
			"PLAYER_LOGOUT",
			"QUEST_TURNED_IN",
			"QUEST_WATCH_UPDATE",
			"QUEST_LOG_CRITERIA_UPDATE",
			"UNIT_QUEST_LOG_CHANGED",
			"ZONE_CHANGED_NEW_AREA",
			"BAG_UPDATE_DELAYED",
			"PLAYER_LEVEL_UP",
			"PLAYER_XP_UPDATE",
			"UPDATE_EXHAUSTION",
			"UI_INFO_MESSAGE",
			"HEARTHSTONE_BOUND",
			"TAXIMAP_OPENED",
			"UNIT_SPELLCAST_SUCCEEDED",
			"TRAINER_SHOW",
			"MERCHANT_SHOW",
			"MERCHANT_CLOSED",
			"PLAYER_CONTROL_LOST",
			"PLAYER_CONTROL_GAINED",
			"ZONE_CHANGED",
			"ZONE_CHANGED_INDOORS",
			"SPELLS_CHANGED",
			"LEARNED_SPELL_IN_SKILL_LINE",
			"PLAYER_MONEY",
			"PLAYER_EQUIPMENT_CHANGED",
			"SKILL_LINES_CHANGED",
			"UPDATE_FACTION",
			"BAG_UPDATE_COOLDOWN",
			"SPELL_UPDATE_COOLDOWN",
			"UNIT_AURA",
		},
	},
	init = Init,
	events = events,
})
