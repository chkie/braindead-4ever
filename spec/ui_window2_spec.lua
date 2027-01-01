-- SPDX-License-Identifier: GPL-3.0-or-later
-- Step window, arrow, map and quest item buttons with a route in format 2 (docs/ROUTE-RUNTIME.md): companion
-- steps with their own check box (pinned first), the dungeon question in the banner, menu answers as buttons,
-- the line for grey group quests, waypoints, round trips and map percent for the arrow, extra pins and paths
-- on the map, up to three quest item buttons. Each rule has its good case and a counter case. Invented IDs
-- from 900001; the map is Elwynn Forest (1429), whose frame the stand-ins know.
local wow = require("spec.helpers.wow")
local S = require("spec.helpers.uisession")

local A, B, C, D = 900001, 900002, 900003, 900004
local SRC = 32
local MAP = 1429

local function acc(q)
	return { 1, q, SRC, 0 }
end
local function comp(q)
	return { 2, q, SRC, 0 }
end
local function go(west, north, r, via)
	return { 5, MAP, west, north, r, SRC, 0, via = via or nil }
end
local function use(item)
	return { 14, item, SRC, 0 }
end

local function data(steps, texts, levels)
	return {
		format = 2,
		faction = "Horde",
		compose = { speed = { starts = { { key = "m1" } }, inserts = {}, core = {} } },
		modules = {
			m1 = {
				kind = "start",
				mode = "speed",
				levels = levels or { 1, 60 },
				label = "",
				version = 1,
				steps = steps,
			},
		},
		quests = {},
		maps = { [MAP] = 0 },
		texts = texts or {},
	}
end

-- An Orc Warrior on the given steps. opts: log (quest IDs in the log at the login), bag (item -> count),
-- trivial (quest -> true), texts, before(world).
local function login(steps, opts)
	opts = opts or {}
	local d = data(steps, opts.texts, opts.levels)
	return S.login({
		char = opts.char,
		locale = opts.locale,
		before = function(W)
			W.player.faction = { "Horde", "" }
			W.player.race = { "-", "-", 2 }
			W.player.class = { "-", "-", 1 }
			W.titles[A], W.titles[B], W.titles[C], W.titles[D] = "Alpha", "Bravo", "Charlie", "Delta"
			for _, q in ipairs(opts.log or {}) do
				W.questLog[#W.questLog + 1] = { questID = q, objectives = (opts.objectives or {})[q] or {} }
			end
			W.bag = opts.bag or {}
			W.trivialQ = opts.trivial or {}
			_G.C_Item.GetItemCount = function(id)
				return W.bag[id] or 0
			end
			_G.C_Item.GetItemIconByID = function(id)
				return 100000 + id
			end
			_G.C_Item.IsItemInRange = function()
				return true
			end
			_G.C_Container = {
				GetItemCooldown = function()
					return 0, 0, 1
				end,
			}
			_G.C_QuestLog.IsQuestTrivial = function(q)
				return W.trivialQ[q] == true
			end
			if opts.before then
				opts.before(W)
			end
		end,
		loaded = function(ns)
			ns.RouteData.Horde = function()
				return d
			end
		end,
	})
end

local function shown(f)
	return rawget(f, "shown") == true
end

local function cur(ns)
	local c = ns.Route.Current()
	return c and c.id
end

local function topOf(region)
	local _, _, _, _, y = region:GetPoint(1)
	return -(y or 0)
end

describe("Step window with a route in format 2", function()
	it("shows companion steps below the current step, pinned first, each with its own check box", function()
		local ns = login({
			{ id = "s1", till = "s4", comp(A) },
			{ id = "s2", pin = true, comp(B) },
			{ id = "s3", till = "s4", hide = true, comp(C) },
			{ id = "s4", acc(D) },
		}, { log = { A, B, C } })
		local W = ns.StepFrame.frame
		assert.are.equal("s4", cur(ns))
		assert.is_true(shown(W.comp[1].text))
		assert.matches("Bravo", W.comp[1].text.text, 1, true) -- pinned first
		assert.matches("Alpha", W.comp[2].text.text, 1, true)
		assert.is_true(W.comp[3] == nil or not shown(W.comp[3].text)) -- hidden step: no row
		assert.is_true(topOf(W.comp[1].text) > topOf(W.step))
		assert.is_true(topOf(W.comp[2].text) > topOf(W.comp[1].text))
		assert.is_true(shown(W.comp[2].box))
		W.comp[2].box.scripts.OnClick(W.comp[2].box) -- checks s1 only
		wow.advance(0.2)
		assert.are.equal("s4", cur(ns))
		assert.matches("Bravo", W.comp[1].text.text, 1, true)
		assert.is_false(shown(W.comp[2].text))
		assert.are.equal("c", _G.BraindeadForeverCharDB.route.speed.marks["m1/s1"])
		assert.are.same({}, wow.errors)
	end)

	it("counter case: a companion the player may not check has no box, and its text still shows", function()
		local ns = login(
			{ { id = "s1", till = "s2", nocheck = true, comp(A) }, { id = "s2", acc(D) } },
			{ log = { A } }
		)
		local W = ns.StepFrame.frame
		assert.are.equal("s2", cur(ns))
		assert.is_true(shown(W.comp[1].text))
		assert.is_false(shown(W.comp[1].box))
	end)

	it("asks the dungeon question in the banner with the area name from the client and follows the answer", function()
		local ns = login({
			{ id = "s1", acc(A) },
			{ id = "s2", when = { { 16, 1581 } }, acc(B) },
			{ id = "s3", when = { { 16, 1581, neg = true } }, acc(C) },
			{ id = "s4", acc(D) },
		}, { log = { A }, levels = { 1, 9 } })
		local W = ns.StepFrame.frame
		assert.are.equal("s2", cur(ns))
		assert.are.equal(ns.L.DUNGEON_ASK:format("The Deadmines"), W.banner.text)
		assert.are.equal(ns.L.DUNGEON_WITH, W.btnYes.text)
		assert.are.equal(ns.L.DUNGEON_WITHOUT, W.btnNo.text)
		assert.is_true(shown(W.btnYes) and shown(W.btnNo))
		W.btnNo.scripts.OnClick(W.btnNo)
		wow.advance(0.2)
		assert.are.equal("s3", cur(ns))
		assert.is_false(shown(W.banner))
		assert.is_false(shown(W.btnYes))
		ns.StepFrame.Undo()
		wow.advance(0.2)
		assert.are.equal("s2", cur(ns))
		W.btnYes.scripts.OnClick(W.btnYes)
		wow.advance(0.2)
		assert.are.equal("s2", cur(ns)) -- with the dungeon: its step stays and asks no more
		assert.is_false(shown(W.banner))
	end)

	it("shows the level notice in the banner until the next completed step, then never again in the module", function()
		-- a character already on the route: in the module of the entry no notice comes (Runtime2 rule E2)
		local ns = login({ { id = "s1", acc(A) }, { id = "s2", acc(B) }, { id = "s3", acc(C) } }, {
			levels = { 26, 28 },
			char = { route = { mode = "speed", speed = { v = 2, race = 2, class = 1, anchor = "m1/s1" } } },
			before = function(W)
				W.player.level = 23
			end,
		})
		local W = ns.StepFrame.frame
		assert.are.equal("s1", cur(ns))
		assert.are.equal(ns.L.LEVEL_BEHIND:format(23, 26), W.banner.text)
		W.box.scripts.OnClick(W.box)
		wow.advance(0.2)
		assert.are.equal("s2", cur(ns))
		assert.is_false(shown(W.banner))
		assert.is_true(_G.BraindeadForeverCharDB.route.speed.gap["m1:behind"])
		assert.are.same({}, wow.errors)
	end)

	it("names the gap to the planned level in the dungeon question", function()
		local ns = login({ { id = "s1", when = { { 16, 1581 } }, acc(A) }, { id = "s2", acc(B) } }, {
			levels = { 20, 20 },
			before = function(W)
				W.player.level = 16
			end,
		})
		assert.are.equal(ns.L.DUNGEON_ASK_BEHIND:format("The Deadmines", 4), ns.StepFrame.frame.banner.text)
	end)

	it("counter case: inside the level band the banner stays empty", function()
		local ns = login({ { id = "s1", acc(A) }, { id = "s2", acc(B) } }, {
			levels = { 26, 28 },
			before = function(W)
				W.player.level = 24
			end,
		})
		assert.is_false(shown(ns.StepFrame.frame.banner))
	end)

	it("offers the answers of a menu step as buttons; an answer is remembered and the route goes on", function()
		local ns = login({ { id = "s1", { 37, { "left-way", "right-way" }, SRC, 0 } }, { id = "s2", acc(B) } }, {
			texts = { enUS = { ["left-way"] = "Over the hills", ["right-way"] = "Along the river" } },
		})
		local W = ns.StepFrame.frame
		assert.are.equal("s1", cur(ns))
		assert.are.equal(ns.L.STEP_CHOOSE, W.step.text)
		assert.are.equal("Over the hills", W.choose[1].text)
		assert.are.equal("Along the river", W.choose[2].text)
		assert.is_true(shown(W.choose[1]) and shown(W.choose[2]))
		assert.is_true(topOf(W.choose[1]) > topOf(W.step))
		W.choose[2].scripts.OnClick(W.choose[2])
		wow.advance(0.2)
		assert.are.equal("s2", cur(ns))
		assert.are.equal(2, _G.BraindeadForeverCharDB.route.speed.picked["m1/s1"])
		assert.is_false(shown(W.choose[1]))
	end)

	it("names group quests that turned grey; counter case: one still green gets no line", function()
		local steps = { { id = "s1", acc(A), { 30, "gruppe-spaeter", SRC, 0 } }, { id = "s2", acc(B) } }
		local ns = login(steps, { log = { A }, trivial = { [A] = true } })
		local W = ns.StepFrame.frame
		assert.are.equal("s2", cur(ns))
		assert.are.equal(ns.L.TRIVIAL_1:format(ns.StepText.Quest(A)), W.trivial.text)
		assert.is_true(shown(W.trivial))
		ns = login(steps, { log = { A } })
		assert.is_false(shown(ns.StepFrame.frame.trivial))
	end)
end)

describe("Step lines of the elements of format 2", function()
	it("names spells, NPCs, skills, factions and areas from the client, with a fallback while it has none", function()
		local ns = login({ { id = "s1", acc(A) } }, {
			before = function(W)
				W.creatures[3150] = "Hin Denburg"
				W.creatures[3934] = "Innkeeper Boorand"
				W.areas[215] = "Mulgore"
				W.areas[380] = "The Crossroads"
				_G.C_Spell = {
					GetSpellName = function(id)
						return id == 33388 and "Apprentice Riding" or nil
					end,
				}
				_G.C_SkillInfo = {
					GetSkillLineInfoByID = function(id)
						return id == 762 and { skillID = 762, name = "Riding", rank = 0 } or nil
					end,
				}
				_G.C_Reputation = {
					GetFactionDataByID = function(id)
						return id == 76 and { factionID = 76, name = "Orgrimmar", reaction = 4 } or nil
					end,
				}
				_G.FACTION_STANDING_LABEL5 = "Friendly"
			end,
		})
		local L = ns.L
		local function line(el)
			return (ns.StepText.Step({ key = "x", step = { el } }, false))
		end
		assert.are.equal(L.STEP_LEARN:format("Apprentice Riding"), line({ 13, 33388, SRC, 0 }))
		assert.are.equal(L.STEP_LEARN:format(L.SPELL_FALLBACK:format(99)), line({ 13, 99, SRC, 0 }))
		assert.are.equal(L.STEP_VENDOR_AT:format("Hin Denburg"), line({ 16, 3150, SRC, 0 }))
		assert.are.equal(L.STEP_VENDOR, line({ 16, 0, SRC, 0 }))
		assert.are.equal(L.STEP_KILL:format(L.MOB_FALLBACK), line({ 25, 4, SRC, 0 }))
		assert.are.equal(L.STEP_SCAN:format(L.NPC_FALLBACK), line({ 26, 4, SRC, 0 }))
		-- a target has no line: button and arrow carry it (owner 23.12.2026)
		assert.are.equal("", line({ 24, 4, SRC, 0 }))
		assert.are.equal(L.STEP_SKILL:format("Riding", 75), line({ 34, 762, 75, SRC, 0 }))
		assert.are.equal(L.STEP_SKILL:format(L.SKILL_FALLBACK:format(9), 1), line({ 34, 9, 1, SRC, 0 }))
		assert.are.equal(L.STEP_REP:format("Orgrimmar", "Friendly"), line({ 35, 76, 5, SRC, 0 }))
		assert.are.equal(L.STEP_REP:format(L.FACTION_FALLBACK:format(8), "Friendly"), line({ 35, 8, 5, SRC, 0 }))
		assert.are.equal(L.STEP_AREA:format("Mulgore"), line({ 32, 215, SRC, 0 }))
		assert.are.equal(L.STEP_TIMER:format(30), line({ 29, 30, SRC, 0 }))
		assert.are.equal(L.STEP_FLY, line({ 33, 10, SRC, 0 }))
		-- flight points by name where the client lists them (owner 23.12.2026: "flieg nach Ashenvale" in Ashenvale)
		local names = { [10] = "Splintertree Post, Ashenvale", [11] = "Orgrimmar, Durotar" }
		ns.Route.FlightName = function(node)
			return names[node]
		end
		assert.are.equal(L.STEP_FLY_TO:format("Splintertree Post"), line({ 33, 10, SRC, 0 }))
		assert.are.equal(L.STEP_FLY, line({ 33, 12, SRC, 0 }))
		local function arrive(origin)
			local step = { { 5, 1454, 10, 10, 10, SRC, 0, 1 }, { 6, 2, 1440, SRC, 0, arrive = "fly" } }
			local info = { key = "x", step = step, arrival = { kind = "fly", map = 1440, node = 10, origin = origin } }
			return (ns.StepText.Step(info, false))
		end
		-- innkeeper, flight master and trainer by name and place (owner 23.12.2026: "go to the inn, to NPC XY")
		local function step(...)
			return (ns.StepText.Step({ key = "x", step = { ... } }, false))
		end
		local inn = { 24, 3934, SRC, 0 }
		assert.are.equal(
			L.STEP_PLACE:format(L.STEP_SETHOME_AT:format("Innkeeper Boorand"), "The Crossroads"),
			step({ 8, SRC, 0, area = 380 }, inn)
		)
		assert.are.equal(L.STEP_PLACE:format(L.STEP_SETHOME, "The Crossroads"), step({ 8, SRC, 0, area = 380 }))
		assert.are.equal(L.STEP_SETHOME, step({ 8, SRC, 0 }))
		local master = { 24, 3150, SRC, 0 }
		assert.are.equal(
			L.STEP_FP_AT:format("Splintertree Post", "Hin Denburg"),
			step({ 9, SRC, 0, node = 10 }, master)
		)
		assert.are.equal(L.STEP_FP_NODE:format("Splintertree Post"), step({ 9, SRC, 0, node = 10 }))
		assert.are.equal(L.STEP_FP, step({ 9, SRC, 0, node = 12 }))
		assert.are.equal(L.STEP_TRAIN_AT:format("Hin Denburg"), step({ 10, SRC, 0 }, master))
		assert.are.equal(L.STEP_TRAIN, step({ 10, SRC, 0 }))
		assert.is_truthy(arrive(11):find(L.ARRIVE_FLY_FROM:format("Orgrimmar", "Splintertree Post"), 1, true))
		assert.is_truthy(arrive(99):find(L.ARRIVE_FLY_TO:format("Splintertree Post"), 1, true))
		names = {}
		assert.is_falsy(arrive(11):find("Splintertree", 1, true))
		assert.are.equal(L.STEP_XP_PTS:format(12, 3000), line({ 11, 12, SRC, 0, pts = 3000 }))
		-- path, pin and link have no line of their own; a step of only those says nothing
		assert.are.equal("", line({ 27, MAP, { 40, 40, 45, 45 }, SRC, 0 }))
		assert.are.equal("", line({ 31, "https://example.org", SRC, 0 }))
	end)
end)

describe("Arrow and map with a route in format 2", function()
	-- The player stands at -136.5 west, -8933.5 north (spec/helpers/ui.lua).
	local P1, P2, GOAL = { -136.5, -8900 }, { -100, -8900 }, { -100, -8850 }

	local function target(ns)
		local t = ns.StepFrame.View().target
		return t and { t.wx, t.wy }
	end

	it("leads along the waypoints one after the other to the goal; a shortcut skips the points before", function()
		local steps = {
			{ id = "s1", go(P1[1], P1[2], 10, true), go(P2[1], P2[2], 10, true), go(GOAL[1], GOAL[2], 10), acc(A) },
		}
		local ns = login(steps)
		assert.are.same(P1, target(ns))
		S.place(P1[1], P1[2] + 3)
		ns.StepFrame.Tick(0.6) -- the window's OnUpdate
		assert.are.same(P2, target(ns))
		S.place(P2[1], P2[2])
		ns.StepFrame.Tick(0.6) -- the window's OnUpdate
		assert.are.same(GOAL, target(ns))
		S.place(GOAL[1], GOAL[2])
		ns.StepFrame.Tick(0.6) -- the window's OnUpdate
		assert.are.same(GOAL, target(ns)) -- the goal is no waypoint: the arrow stays on it
		-- shortcut: straight to the second waypoint
		ns = login(steps)
		S.place(P2[1] + 2, P2[2])
		ns.StepFrame.Tick(0.6) -- the window's OnUpdate
		assert.are.same(GOAL, target(ns))
	end)

	it(
		"counter cases: off the waypoint nothing moves on; after the last waypoint without a goal the arrow goes",
		function()
			local ns = login({ { id = "s1", go(P1[1], P1[2], 10, true), go(P2[1], P2[2], 10, true), acc(A) } })
			S.place(P1[1], P1[2] + 30)
			ns.StepFrame.Tick(0.6) -- the window's OnUpdate
			assert.are.same(P1, target(ns))
			S.place(P1[1], P1[2])
			ns.StepFrame.Tick(0.6) -- the window's OnUpdate
			S.place(P2[1], P2[2])
			ns.StepFrame.Tick(0.6) -- the window's OnUpdate
			assert.is_nil(target(ns))
		end
	)

	it("a round trip starts again at its first waypoint; its plain goto does not count", function()
		local ns = login({
			{
				id = "s1",
				loop = true,
				go(P1[1], P1[2], 0),
				go(P2[1], P2[2], 10, true),
				go(GOAL[1], GOAL[2], 10, true),
				comp(A),
			},
		}, { log = { A } })
		assert.are.same(P2, target(ns))
		S.place(P2[1], P2[2])
		ns.StepFrame.Tick(0.6) -- the window's OnUpdate
		assert.are.same(GOAL, target(ns))
		S.place(GOAL[1], GOAL[2])
		ns.StepFrame.Tick(0.6) -- the window's OnUpdate
		assert.are.same(P2, target(ns))
	end)

	-- Rule F9 (Discord 23.12.2026): at the turn-in of a quest in the log that is not complete, its hunt the route
	-- passed comes back beside the step, and arrow, map pin and minimap path lead there; the window keeps the turn-in.
	it(
		"leads to the hunt brought back beside an open turn-in; counter case: the quest complete leads to the turn-in",
		function()
			local steps = {
				{
					id = "s1",
					till = "s2",
					loop = true,
					go(P1[1], P1[2], 0),
					go(P2[1], P2[2], 10, true),
					go(GOAL[1], GOAL[2], 10, true),
					comp(A),
				},
				{ id = "s2", acc(B) },
				{ id = "s3", go(-200, -8800, 10), { 3, A, SRC, 0 } },
			}
			local ns = login(steps, { log = { A, B } })
			local c = ns.Route.Current()
			assert.are.equal("s3", c.id)
			assert.are.equal("m1/s1", c.lead.key)
			assert.are.same(P2, target(ns)) -- the round trip of s1 from its first waypoint
			local pins = {}
			for _, p in ipairs(ns.MapPins.Collect()) do
				pins[p.kind] = { p.wx, p.wy }
			end
			assert.are.same(P2, pins.pin)
			local way = ns.MapPins.WayPoints()
			assert.are.equal(2, #way)
			assert.are.same(P2, { way[1].wx, way[1].wy })
			-- the hunt done in the same session: the quest log update brings arrow and map back to the turn-in
			wow.world.questLog[1].complete = true
			wow.fire("QUEST_LOG_UPDATE")
			wow.advance(1)
			assert.is_nil(ns.Route.Current().lead)
			assert.are.same({ -200, -8800 }, target(ns))
			pins = {}
			for _, p in ipairs(ns.MapPins.Points()) do
				pins[p.kind] = { p.wx, p.wy }
			end
			assert.are.same({ -200, -8800 }, pins.pin)
			local done = login(steps, {
				log = { A, B },
				before = function(W)
					W.questLog[1].complete = true
				end,
			})
			assert.is_nil(done.Route.Current().lead)
			assert.are.same({ -200, -8800 }, target(done))
		end
	)

	it("places a goto in map percent through the client's map frame", function()
		local ns = login({ { id = "s1", { 5, MAP, 48.17, 42.94, 10, SRC, 0, pct = true }, acc(A) } })
		local t = ns.StepFrame.View().target
		assert.is_true(math.abs(t.wx - -136.5) < 1 and math.abs(t.wy - -8933.5) < 1)
		assert.are.equal(0, t.inst)
	end)

	it("draws the extra pins and paths of the step; a step ahead shows its symbol at its goal", function()
		local ns = login({
			{
				id = "s1",
				go(P1[1], P1[2], 10),
				acc(A),
				{ 28, MAP, -120, -8920, SRC, 0 },
				{ 27, MAP, { 40, 40, 45, 45, 50, 40 }, SRC, 0 },
			},
			{ id = "s2", go(P2[1], P2[2], 10, true), go(GOAL[1], GOAL[2], 10), acc(B) },
		})
		local MP = ns.MapPins
		local kinds = {}
		for _, p in ipairs(MP.Collect()) do
			kinds[p.kind] = { p.wx, p.wy }
		end
		assert.are.same({ -120, -8920 }, kinds.mark)
		assert.are.same(P1, kinds.pin)
		assert.are.same(GOAL, kinds.giver) -- the goal of the step ahead, not its waypoint
		local map = _G.WorldMapFrame
		assert.are.equal(2, MP.DrawLines(map, MAP))
		local canvas = map:GetCanvas()
		local w, h = canvas:GetWidth(), canvas:GetHeight()
		local drawn = {}
		for _, f in ipairs(wow.frames) do
			if f.type == "Line" and shown(f) then
				drawn[#drawn + 1] = f
			end
		end
		assert.are.equal(2, #drawn)
		assert.are.same({ "TOPLEFT", 0.40 * w, -0.40 * h }, { drawn[1].start[1], drawn[1].start[3], drawn[1].start[4] })
		assert.are.same({ 0.45 * w, -0.45 * h }, { drawn[1].stop[3], drawn[1].stop[4] })
		-- counter case: a map the path does not fall on draws nothing
		assert.are.equal(0, MP.DrawLines(map, 1436))
	end)
end)

describe("Quest item buttons with a route in format 2", function()
	local function btn(i)
		return _G["BraindeadForeverQuestItemButton" .. (i == 1 and "" or i)]
	end

	local function items()
		local out = {}
		for i = 1, 3 do
			local b = btn(i)
			out[i] = shown(b) and b:GetAttribute("item") or false
		end
		return out
	end

	local STEPS = {
		{ id = "s1", till = "s3", comp(A), use(5001) },
		{ id = "s2", till = "s3", comp(B), use(5002), use(5003) },
		{ id = "s3", comp(C), use(5004), use(6948) },
	}
	local BAG = { [5001] = 1, [5002] = 1, [5003] = 1, [5004] = 2, [6948] = 1 }

	it("up to three: the current step's first, then the companions' in the order of their rows", function()
		local ns = login(STEPS, { log = { A, B, C }, bag = BAG })
		local W = ns.StepFrame.frame
		assert.are.equal("s3", cur(ns))
		assert.are.same({ "item:5004", "item:5001", "item:5002" }, items()) -- 5003 would be the fourth
		assert.are.equal(_G.BraindeadForeverQuestItemButton, ns.QuestItem.button) -- the key binding's button
		assert.are.equal(2, btn(1).count.text) -- bag count of a use item
		assert.are.equal(105004, btn(1).icon.file)
		-- each button at its row
		local function rowTop(b)
			local _, rel, _, _, y = b:GetPoint(1)
			assert.are.equal(W, rel)
			return -y
		end
		assert.are.equal(topOf(W.step) + 1, rowTop(btn(1)))
		assert.are.equal(topOf(W.comp[1].text) + 1, rowTop(btn(2)))
		assert.are.equal(topOf(W.comp[2].text) + 1, rowTop(btn(3)))
		-- the rows leave room for their buttons
		assert.are.equal(W.step:GetWidth(), W.comp[1].text:GetWidth())
	end)

	it("counter cases: no button without the item in the bags, for the hearthstone or an equipment step", function()
		local bag = { [5001] = 1, [5002] = 1, [6948] = 1 }
		login(STEPS, { log = { A, B, C }, bag = bag })
		assert.are.same({ "item:5001", "item:5002", false }, items())
		local equip = {
			{ id = "s1", acc(A), use(5001), { 20, 5001, 16, SRC, 0 } },
			{ id = "s2", when = { { 9, 16, 3, ">=", 2 } }, acc(B), use(5002) },
		}
		local ns = login(equip, { bag = bag })
		assert.are.equal("s1", cur(ns))
		assert.are.same({ false, false, false }, items())
		local info = ns.Route.Runtime():Info(2) -- gear condition
		assert.is_true(info.gear)
		assert.are.same({}, ns.QuestItem.Items(info))
		info.gear = nil
		assert.are.equal(5002, ns.QuestItem.Items(info)[1].id)
	end)

	it("in a fight the buttons stay as they were when it began", function()
		local ns = login(STEPS, { log = { A, B, C }, bag = BAG })
		S.combat(true)
		wow.world.bag[5004] = nil
		ns.StepFrame.Refresh()
		wow.advance(0.2)
		assert.are.same({ "item:5004", "item:5001", "item:5002" }, items())
		for _, name in ipairs(wow.blocked) do
			assert.is_nil(name:find("^Protected:"))
		end
		S.combat(false)
		wow.advance(0.2)
		assert.are.same({ "item:5001", "item:5002", "item:5003" }, items())
	end)
end)

-- Our step text (owner 26.12.2026): in the German client it takes the place of the line the elements build, the quest
-- counter stays; English clients keep the line of the elements as in beta 2.
describe("Our step text in format 2", function()
	local function text(key, extra)
		local el = { 39, key, SRC, 0 }
		for k, v in pairs(extra or {}) do
			el[k] = v
		end
		return el
	end
	local TEXTS = {
		deDE = {
			["s1-1"] = "Sprich mit {npc|Kaltunk}.",
			["s1-2"] = "Nimm {quest:900001} an.",
			["s1-3"] = "{warn}Töte {mob:4|Gesprenkelter Eber} und plündere {item:5001}.{/warn}",
		},
	}
	local STEPS = { { id = "s1", acc(A), comp(B), text("s1-1"), text("s1-2", { quests = { A } }), text("s1-3") } }
	local OBJ = { [B] = { { text = "Eberfleisch: 2/5", numFulfilled = 2, numRequired = 5, finished = false } } }

	it("stands in the German client in place of the line the elements build, the counter at the objective", function()
		local ns = login(STEPS, { locale = "deDE", log = { B }, objectives = OBJ, texts = TEXTS })
		local W = ns.StepFrame.frame
		local t = W.step.text
		assert.matches("^Sprich mit Kaltunk%.\nNimm „Alpha“ an%.\n", t)
		assert.matches("Töte Gesprenkelter Eber und plündere", t, 1, true) -- label of a creature the client does not know
		assert.matches("\nEberfleisch.*2/5", t)
		assert.is_nil(t:find(ns.L.STEP_ACCEPT:format("„Alpha“"), 1, true))
		assert.are.same({}, wow.errors)
	end)

	it("counter case: the English client keeps the line of the elements", function()
		local ns = login(STEPS, { log = { B }, objectives = OBJ, texts = TEXTS })
		local t = ns.StepFrame.frame.step.text
		assert.is_nil(t:find("Nimm", 1, true))
		assert.is_nil(t:find("Sprich", 1, true))
		assert.is_truthy(t:find("Alpha", 1, true))
		assert.are.same({}, wow.errors)
	end)

	it("drops a line to accept once the quest is in the log, keeps the others", function()
		local ns = login(STEPS, { locale = "deDE", log = { A, B }, objectives = OBJ, texts = TEXTS })
		local t = ns.StepFrame.frame.step.text
		assert.is_nil(t:find("Nimm", 1, true))
		assert.is_truthy(t:find("Sprich mit Kaltunk.", 1, true))
		assert.are.same({}, wow.errors)
	end)

	it("keeps the line of the elements in the preview list and when the client language has no text", function()
		local ns =
			login(STEPS, { locale = "deDE", log = { B }, objectives = OBJ, texts = { deDE = { ["s1-1"] = "x" } } })
		local t = ns.StepFrame.frame.step.text
		assert.is_nil(t:find("x\n", 1, true)) -- s1-2 has no German text: the whole step keeps the line of its elements
		local info = ns.Route.Current()
		assert.is_nil(ns.StepText.Step(info, false):find("Sprich", 1, true))
	end)

	it("puts the companions above the current step where our text stands, below it in the English client", function()
		-- owner 26.12.2026: a companion stands above the step, in route order
		local steps = {
			{ id = "s0", till = "s2", comp(C), text("s0-1") },
			{ id = "s1", acc(A), comp(B), text("s1-1"), text("s1-2", { quests = { A } }), text("s1-3") },
		}
		local texts = {
			deDE = {
				["s0-1"] = "Plündere bis 10 Kupfer.",
				["s1-1"] = "Sprich mit {npc|Kaltunk}.",
				["s1-2"] = "Nimm {quest:900001} an.",
				["s1-3"] = "Töte Eber.",
			},
		}
		local ns = login(steps, { locale = "deDE", log = { B, C }, objectives = OBJ, texts = texts })
		local W = ns.StepFrame.frame
		assert.are.equal("s1", cur(ns))
		assert.matches("Plündere bis 10 Kupfer", W.comp[1].text.text, 1, true)
		assert.is_true(topOf(W.comp[1].text) < topOf(W.step))
		local _, _, _, _, boxY = W.box:GetPoint(1)
		assert.are.equal(topOf(W.step) + 1, -boxY) -- the check box moves with the step
		assert.are.equal(topOf(W.step), ns.StepFrame.ItemTops()[ns.Route.Current().key])
		assert.are.same({}, wow.errors)
		ns = login(steps, { log = { B, C }, objectives = OBJ, texts = texts })
		W = ns.StepFrame.frame
		assert.is_true(topOf(W.comp[1].text) > topOf(W.step))
		assert.are.same({}, wow.errors)
	end)

	it("resolves the placeholders in the client's language and adds the flight time to a flight line", function()
		local ns = login({ { id = "s1", acc(A) } }, { locale = "deDE" })
		local ST = ns.StepText
		_G.C_Item.GetItemNameByID = function(id)
			return id == 5001 and "Eberfleisch" or nil
		end
		_G.C_Map.GetAreaInfo = function(id)
			return id == 215 and "Mulgore" or nil
		end
		_G.C_Spell = {
			GetSpellName = function(id)
				return id == 3908 and "Schneiderei" or nil
			end,
		}
		assert.are.equal("Kauf Eberfleisch.", ST.Resolve("Kauf {item:5001}."))
		assert.are.equal("Lerne Schneiderei.", ST.Resolve("Lerne {spell:3908}."))
		assert.are.equal("Lauf zu Mulgore.", ST.Resolve("Lauf zu {area:215}."))
		assert.are.equal("Plündere Wetzsteine.", ST.Resolve("Plündere {item|Wetzsteine}."))
		assert.are.equal("Benutz Kiste.", ST.Resolve("Benutz {obj|Kiste}."))
		assert.are.equal("Lauf zu " .. ns.L.ZONE_FALLBACK .. ".", ST.Resolve("Lauf zu {area:9}."))
		ns.FlightTime = {
			Seconds = function()
				return 95
			end,
		}
		local own = ST.Own({ key = "m1/s1" }, { { 33, 10, SRC, 0 }, text("f", { flytime = true }) })
		assert.is_nil(own) -- no text for "f" in this client
		ns.Connect.Text = function()
			return "Flieg nach {area:215}."
		end
		own = ST.Own({ key = "m1/s1" }, { { 33, 10, SRC, 0 }, text("f", { flytime = true }) })
		assert.are.equal(ns.L.STEP_FLY_TIME:format("Flieg nach Mulgore.", ST.Duration(95)), own[1])
	end)
end)
