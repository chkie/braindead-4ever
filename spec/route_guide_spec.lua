-- SPDX-License-Identifier: GPL-3.0-or-later
-- Routes/Guide.lua (module "route") with the real route data: a route for all 56 combinations, progress
-- that survives /reload, detection from simulated game events, quests done before the login, abandoned
-- quests, the chain rule on real prerequisites, callbacks and the XP balance event.
local wow = require("spec.helpers.wow")

-- 56 combinations from the client table CharBaseInfo (wowf 1.60.1.70707), brain chapter 14 §1.
local COMBOS = {
	Alliance = {
		[1] = { 1, 2, 3, 4, 5, 8, 9 },
		[3] = { 1, 2, 3, 4, 5, 7 },
		[7] = { 1, 4, 5, 8, 9 },
		[4] = { 1, 3, 4, 5, 11 },
		[95] = { 1, 3, 4, 8, 11 },
	},
	Horde = {
		[2] = { 1, 3, 4, 7, 8, 9 },
		[5] = { 1, 2, 4, 5, 8, 9 },
		[8] = { 1, 3, 4, 5, 7, 8, 9 },
		[6] = { 1, 3, 7, 11 },
		[96] = { 1, 3, 4, 7, 11 },
	},
}

local V = { ACCEPT = 1, COMPLETE = 2, TURNIN = 3, TRAVEL = 6, HS = 7, SETHOME = 8, FP = 9, TRAIN = 10 }

-- Plain copy, like SavedVariables written at logout and read at the next login: no shared tables.
local function deepcopy(t)
	if type(t) ~= "table" then
		return t
	end
	local c = {}
	for k, v in pairs(t) do
		c[deepcopy(k)] = deepcopy(v)
	end
	return c
end

local Routes -- ns.Routes of the current session (login)

-- Elements with their own filter count only for their races and classes, as in Routes/Runtime.lua.
local function mine(el, race, class)
	return not (el.r or el.c) or Routes.Applies(el, race, class)
end

-- A session for one character. opts: faction, race, class (IDs), level, completed (set), char, saved.
local function login(opts)
	opts = opts or {}
	wow.reset({ char = opts.char, saved = opts.saved, collect = opts.collect })
	local P = wow.world.player
	P.faction = { opts.faction or "Alliance", "" }
	P.race = { "-", "-", opts.race or 1 }
	P.class = { "-", "-", opts.class or 1 }
	P.level = opts.level or 1
	P.xp, P.xpMax = opts.xp or 0, opts.xpMax or 400
	for q in pairs(opts.completed or {}) do
		wow.world.completed[q] = true
	end
	local ns = wow.loadFiles(wow.addonFiles())
	Routes = ns.Routes
	wow.fire("ADDON_LOADED", "Braindead4Ever")
	wow.fire("PLAYER_LOGIN")
	wow.fire("PLAYER_ENTERING_WORLD", true, false)
	return ns
end

-- /reload: logout writes the SavedVariables, the next session reads a copy of them.
local function reload(opts)
	wow.fire("PLAYER_LOGOUT")
	local o = deepcopy(opts or {})
	o.char = deepcopy(_G.BraindeadForeverCharDB)
	o.saved = deepcopy(_G.BraindeadForeverDB)
	o.collect = deepcopy(_G.BraindeadForeverCollectDB)
	o.completed = deepcopy(wow.world.completed)
	local log = deepcopy(wow.world.questLog)
	local map = wow.world.player.map
	local ns = login(o)
	wow.world.questLog = log
	wow.world.player.map = map
	return ns
end

local function eachCombo(fn)
	for faction, races in pairs(COMBOS) do
		for race, classes in pairs(races) do
			for _, class in ipairs(classes) do
				fn(faction, race, class)
			end
		end
	end
end

local function logEntry(q)
	for _, e in ipairs(wow.world.questLog) do
		if e.questID == q then
			return e
		end
	end
end

-- The player does what the current step says for the character's race and class (elements with their
-- own filter for others are not his), with the events the client sends.
local function play(step, opts)
	opts = opts or {}
	local W = wow.world
	for _, el in ipairs(step) do
		local v, q = el[1], el[2]
		if not mine(el, W.player.race[3], W.player.class[3]) then
			v = nil
		end
		if v == V.ACCEPT and not logEntry(q) and not W.completed[q] then
			W.questLog[#W.questLog + 1] = { questID = q, objectives = {} }
			wow.fire("QUEST_ACCEPTED", q)
		elseif v == V.COMPLETE and logEntry(q) then
			logEntry(q).complete = true
			wow.fire("QUEST_LOG_UPDATE")
		elseif v == V.TURNIN and logEntry(q) then
			for i, e in ipairs(W.questLog) do
				if e.questID == q then
					table.remove(W.questLog, i)
					break
				end
			end
			W.completed[q] = true
			wow.fire("QUEST_REMOVED", q, false)
			if not opts.noTurnedIn then -- Forever may send QUEST_TURNED_IN late or never
				wow.fire("QUEST_TURNED_IN", q, 100, 0)
			end
			wow.fire("QUEST_LOG_UPDATE")
		elseif v == V.TRAVEL and el[2] == 2 then -- a flight: the client takes control, then lands
			W.onTaxi = true
			wow.fire("PLAYER_CONTROL_LOST")
			wow.advance(1.5)
			W.player.map = el[3]
			W.onTaxi = false
			wow.fire("PLAYER_CONTROL_GAINED")
			wow.fire("ZONE_CHANGED_NEW_AREA")
		elseif v == V.TRAVEL then
			W.player.map = el[3]
			wow.fire("ZONE_CHANGED_NEW_AREA")
		elseif v == V.TRAIN then
			wow.fire("TRAINER_SHOW")
		elseif v == V.FP then
			wow.fire("TAXIMAP_OPENED", 0)
		elseif v == V.SETHOME then
			wow.fire("HEARTHSTONE_BOUND")
		elseif v == V.HS then
			wow.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", 8690)
		end
	end
	wow.advance(1.5)
end

describe("Route module", function()
	it("gives all 56 combinations a route from their start module", function()
		local n = 0
		eachCombo(function(faction, race, class)
			local ns = login({ faction = faction, race = race, class = class })
			local label = ("%s %d/%d"):format(faction, race, class)
			local R = ns.Route
			assert.are.equal("on", ns.Modules.state.route, label)
			local cur = R.Current()
			assert.is_table(cur, label)
			if cur.key == "_anreise" then
				-- the test world places every character in Elwynn: the arrival (Runtime2 rule E3) leads to the start
				assert.is_table(cur.arrival, label)
				cur = R.Upcoming(1)[1]
				assert.is_table(cur, label)
			end
			-- the route starts at its first step; in format 2 steps that run beside the route (until=) may come first
			local steps = ns.Routes.Steps(faction, "speed", race, class)
			for i = 1, cur.index - 1 do
				assert.is_not_nil(
					steps[i].step.till,
					("%s: step %d before the start does not run beside"):format(label, i)
				)
			end
			assert.are.equal(steps[1].module, cur.module, label)
			assert.is_nil(R.SetMode, "no explorer route since version 1")
			n = n + 1
		end)
		assert.are.equal(56, n)
	end)

	it("keeps progress of every combination over /reload", function()
		eachCombo(function(faction, race, class)
			local opts = { faction = faction, race = race, class = class }
			local ns = login(opts)
			local R = ns.Route
			assert.is_true(R.Check())
			assert.is_true(R.Skip())
			local key = R.Current().key
			ns = reload(opts)
			assert.are.equal(key, ns.Route.Current().key, ("%s %d/%d"):format(faction, race, class))
			assert.is_true(ns.Route.Undo(), "undo list survives the reload")
		end)
	end)

	it("keeps marks, skipped quests and the undo list over /reload", function()
		local ns = login()
		local R = ns.Route
		R.Check()
		R.Skip()
		local key = R.Current().key
		local blocked = R.Runtime():Blocked()
		assert.is_true(next(blocked) ~= nil)
		ns = reload()
		R = ns.Route
		assert.are.equal(key, R.Current().key)
		assert.are.same(blocked, R.Runtime():Blocked())
		assert.are.equal("speed", R.Mode())
	end)

	it("drops the explorer route, time forecast and run times of version 0.9 from the saved state", function()
		local ns = login()
		local key = ns.Route.Current().key
		local root = _G.BraindeadForeverCharDB.route
		root.mode, root.explorer = "explorer", { v = 1 }
		root.rate, root.lvl = { secs = 1 }, { l = 5 }
		root.speed.split, root.speed.dungeons = { m = "x" }, { [63] = true }
		ns = reload()
		root = _G.BraindeadForeverCharDB.route
		assert.are.equal("speed", ns.Route.Mode())
		assert.are.equal(key, ns.Route.Current().key)
		assert.is_nil(root.explorer)
		assert.is_nil(root.rate)
		assert.is_nil(root.lvl)
		assert.is_nil(root.speed.split)
		assert.is_nil(root.speed.dungeons)
		assert.are.same({}, wow.errors)
	end)

	it("writes the progress back at logout when the client replaced the SavedVariables table", function()
		local ns = login()
		ns.Route.Check()
		local key = ns.Route.Current().key
		_G.BraindeadForeverCharDB = { id = "replaced" } -- Forever beta trap (Polestar, brain chapter 15 §7)
		ns = reload()
		assert.are.equal(key, ns.Route.Current().key)
	end)

	it("follows accept, objectives, turn-in and travel through the whole Elwynn start module", function()
		local ns = login()
		local R = ns.Route
		local steps = 0
		local turnedInMissing = false
		while R.Current() and R.Current().module == "a-speed-start-elwynn" do
			local cur = R.Current()
			turnedInMissing = not turnedInMissing
			play(cur.step, { noTurnedIn = turnedInMissing })
			assert.are_not.equal(cur.key, R.Current() and R.Current().key, "stuck at " .. cur.key)
			assert.is_nil(R.Pending(), "a turn-in without QUEST_TURNED_IN is no abandon: " .. cur.key)
			steps = steps + 1
			assert.is_true(steps < 500)
		end
		assert.is_true(steps > 40, "only " .. steps .. " steps")
		assert.is_table(R.Current())
	end)

	it("shows a step with the elements of the character's class only (element filters)", function()
		-- a-speed-start-elwynn/t7 accepts the class letters as elements with their own filter
		local function letters(class)
			local ns = login({ class = class })
			for _, info in ipairs(ns.Route.Upcoming(100)) do
				if info.key == "a-speed-start-elwynn/t7" then
					local out = {}
					for _, el in ipairs(info.step) do
						if el[1] == V.ACCEPT and el[2] >= 3100 and el[2] <= 3105 then
							out[#out + 1] = el[2]
						end
					end
					return out
				end
			end
		end
		assert.are.same({ 3100 }, letters(1)) -- warrior
		assert.are.same({ 3101 }, letters(2)) -- paladin
		assert.are.same({ 3102 }, letters(4)) -- rogue
	end)

	it("moves on when the character outlevels steps (grinding instead of quests)", function()
		local ns = login()
		local R = ns.Route
		assert.are.equal(1, R.Current().lv)
		wow.world.player.level = 12
		wow.fire("PLAYER_LEVEL_UP", 12)
		wow.advance(0.5)
		assert.is_true(R.Current().lv >= 7, "at planned level " .. R.Current().lv)
	end)

	it("skips quests handed in before the login (entry at level 12 and 25 for each faction)", function()
		for _, who in ipairs({ { "Alliance", 1, 1 }, { "Horde", 2, 1 } }) do
			local base = login({ faction = who[1], race = who[2], class = who[3] })
			local done = {}
			-- format 1: the quests of the steps planned up to level 10; format 2 plans no levels: the quests handed in
			-- in the first third of the route (an accept there can belong to a quest handed in much later)
			local fmt = base.Route.Format()
			-- counted elements of format 2 besides the quest parts (docs/ROUTE-FORMAT.md, column "counted")
			local RV, counted = base.Routes.VERB, {}
			for _, name in ipairs({ "COLLECT", "TRAVEL", "HS", "SETHOME", "FP", "TRAIN", "XP", "LEARN", "DESTROY" }) do
				counted[RV[name]] = true
			end
			for _, name in ipairs({ "BANK", "EQUIP", "AREA", "FLY", "SKILL", "REP", "CHOOSE" }) do
				counted[RV[name]] = true
			end
			local steps = base.Routes.Steps(who[1], "speed", who[2], who[3])
			for i, s in ipairs(steps) do
				local early = fmt == 1 and s.step.lv <= 10 or fmt == 2 and i <= math.floor(#steps / 3)
				if early then
					for _, el in ipairs(s.step) do
						local v = fmt == 1 and el[1] <= V.TURNIN or fmt == 2 and el[1] == V.TURNIN
						if v and mine(el, who[2], who[3]) then
							done[el[2]] = true
						end
					end
				end
			end
			local ns = login({ faction = who[1], race = who[2], class = who[3], level = 12, completed = done })
			local cur = ns.Route.Current()
			if fmt == 1 then
				assert.is_true(cur.lv >= 10, who[1] .. " level 12 starts at planned level " .. cur.lv)
			end
			-- the entry may be the travel step into the next zone (no quests): then its next quest step counts; in
			-- format 2 also another step without quests (a mark, the question about a dungeon)
			local first = cur
			if #cur.quests == 0 then
				if fmt == 1 then
					assert.are.equal("travel", cur.kind, cur.key)
				end
				first = nil
				for _, n in ipairs(ns.Route.Upcoming(10)) do
					if #n.quests > 0 then
						first = n
						break
					end
				end
				assert.is_table(first, "no quest step after " .. cur.key)
			end
			local open = false
			for _, q in ipairs(first.quests) do
				open = open or not done[q]
			end
			-- format 2: a step can hold quest parts and other counted parts (learn, train, ...); with its quests
			-- done it stays for those
			for _, el in ipairs(fmt == 2 and first.step or {}) do
				open = open or counted[el[1]] == true
			end
			assert.is_true(open, "every quest of " .. first.key .. " is done already")
			if fmt == 1 then
				ns = login({ faction = who[1], race = who[2], class = who[3], level = 25 })
				assert.is_true(ns.Route.Current().lv >= 20, who[1] .. " level 25 at " .. ns.Route.Current().lv)
			end
		end
	end)

	it("asks about an abandoned quest and offers to take it again or skip it", function()
		local ns = login()
		local R = ns.Route
		local asked = {}
		R.RegisterCallback("QuestAbandoned", "test", function(_, q)
			asked[#asked + 1] = q
		end)
		play(R.Current().step) -- accept 783
		play(R.Current().step) -- turn in 783, accept 7
		play(R.Current().step) -- accept 33
		local cur = R.Current().key
		assert.are.equal("a-speed-start-elwynn/c7", cur)
		for i, e in ipairs(wow.world.questLog) do -- abandon 33
			if e.questID == 33 then
				table.remove(wow.world.questLog, i)
				break
			end
		end
		wow.fire("QUEST_REMOVED", 33, false)
		wow.advance(1.5)
		assert.are.same({ 33 }, asked)
		assert.are.equal(33, R.Pending())
		assert.are.equal(cur, R.Current().key, "nothing moves before the answer")
		assert.is_true(R.ResolveAbandon("reaccept"))
		assert.are.equal("a-speed-start-elwynn/a33", R.Current().key)
		assert.is_true(R.Undo())
		assert.is_true(R.ResolveAbandon("skip"))
		assert.are.equal("skipped", R.StepState("a-speed-start-elwynn/c33"))
	end)

	it("skips a chain of three quests from the real prerequisites", function()
		local ns = login()
		local rt = ns.Route.Runtime()
		-- Find q -> f -> g in this route (each one needs the one before).
		local chain
		for i, s in ipairs(rt.steps) do
			for _, q in ipairs(s.quests) do
				for _, f in ipairs(rt.dependents[q] or {}) do
					for _, g in ipairs(rt.dependents[f] or {}) do
						if rt.accepts[q] == i and rt.accepts[f] and rt.accepts[g] and not chain then
							chain = { q, f, g }
						end
					end
				end
			end
		end
		assert.is_table(chain, "no chain of three quests in the route")
		local key = rt.steps[rt.accepts[chain[1]]].key
		assert.is_true(ns.Route.Skip(key))
		for _, q in ipairs(chain) do
			assert.is_true(rt:Blocked()[q] == true, "not skipped: " .. q)
			assert.are.equal("skipped", ns.Route.StepState(rt.steps[rt.accepts[q]].key), "step of " .. q)
		end
	end)

	it("sends step changes, recalculations and the XP balance to listeners; a broken one stops none", function()
		local ns = login({ xp = 100, xpMax = 400 })
		local R = ns.Route
		local got = {}
		R.RegisterCallback("StepChanged", "broken", function()
			error("listener failed")
		end)
		R.RegisterCallback("StepChanged", "ui", function(owner, cur, prev)
			got[#got + 1] = { owner, cur.id, prev.id }
		end)
		R.RegisterCallback("RouteRecalculated", "ui", function(_, reason)
			got[#got + 1] = { "recalc", reason }
		end)
		R.RegisterCallback("XPBalance", "ui", function(_, b)
			got[#got + 1] = { "xp", b.toLevel }
		end)
		R.Check()
		assert.are.same({ "ui", "t783", "a783" }, got[1])
		R.Skip()
		assert.are.same({ "recalc", "skip" }, got[#got])
		wow.world.player.xp = 250
		wow.fire("PLAYER_XP_UPDATE", "player")
		wow.advance(0.5)
		assert.are.same({ "xp", 150 }, got[#got])
		assert.are.equal(150, R.LastGain().xp)
		assert.are.equal("on", ns.Modules.state.route)
		assert.matches("listener failed", ns.Guard:Report(), 1, true)
		R.UnregisterCallback("StepChanged", "ui")
		local n = #got
		R.Check()
		assert.are.equal(n, #got)
	end)

	it("reports a missing route instead of failing for an unknown race", function()
		local ns = login({ race = 99, class = 1 }) -- new races are announced (brain chapter 14 §1)
		assert.is_nil(ns.Route.Current())
		assert.matches("no route for Alliance 99/1", ns.CurrentStep(), 1, true)
		assert.are.equal("on", ns.Modules.state.route)
	end)
end)
