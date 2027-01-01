-- SPDX-License-Identifier: GPL-3.0-or-later
-- Routes/Runtime2.lua: the route runtime for format 2 (docs/ROUTE-RUNTIME.md §Format 2). Pure Lua with
-- made-up modules (quest IDs 900001 and up) and a fake world. Every building block has a good case and a
-- prepared fault that the rule must catch.
local wow = require("spec.helpers.wow")

local function load()
	wow.reset({})
	return wow.loadFiles({
		"Braindead4Ever/Routes/Routes.lua",
		"Braindead4Ever/Routes/XP.lua",
		"Braindead4Ever/Routes/Runtime2.lua",
	})
end

local A, B, C, D, E, F = 900001, 900002, 900003, 900004, 900005, 900006
local SRC = 32 -- source bit "route"

-- Elements (compiled form 2).
local function acc(q)
	return { 1, q, SRC, 0 }
end
local function comp(q, obj)
	return { 2, q, SRC, 0, obj = obj }
end
local function tin(q, nowait)
	return { 3, q, SRC, 0, nowait = nowait }
end
local function go(west, north, r, via)
	return { 5, 1429, west, north, r or 10, SRC, 0, 1, via = via }
end
local function learn(spell)
	return { 13, spell, SRC, 0 }
end
local function abandon(q)
	return { 18, q, SRC, 0 }
end
local function hint(key)
	return { 30, key, SRC, 0 }
end
local function jump(id)
	return { 36, id, SRC, 0 }
end
local function choose(...)
	return { 37, { ... }, SRC, 0 }
end
local function fp(node)
	return { 9, SRC, 0, node = node }
end
local function travel(map)
	return { 6, 0, map, SRC, 0 }
end
-- Conditions.
local function log(...)
	return { 1, { ... } }
end
local function done(...)
	return { 2, { ... } }
end
local function cpl(...)
	return { 3, { ... } }
end
local function level(op, n)
	return { 5, op, n }
end
local function dungeon(area)
	return { 16, area }
end
local function play(what)
	return { 19, what }
end
local function phase(a, b)
	return { 20, a, b }
end
local function picked(id, n)
	return { 22, id, n }
end
local function neg(c)
	c.neg = true
	return c
end

local function step(id, opts, ...)
	local s = { id = id, ... }
	for k, v in pairs(opts or {}) do
		s[k] = v
	end
	return s
end

-- A route of one or more modules: { { key, levels, steps }, ... } -> steps list, modules.
local function route(mods)
	local steps, modules = {}, {}
	for _, m in ipairs(mods) do
		modules[m[1]] = { kind = "core", levels = m[2], steps = m[3] }
		for _, st in ipairs(m[3]) do
			steps[#steps + 1] = { module = m[1], step = st }
		end
	end
	return steps, modules
end

local function newWorld()
	local w = { flagged = {}, log = {}, level = 1, xp = 0, xpMax = 1000, map = 1429, spells = {}, items = {} }
	w.api = {
		IsFlagged = function(q)
			return w.flagged[q] == true
		end,
		InLog = function(q)
			return w.log[q] ~= nil
		end,
		IsComplete = function(q)
			return w.log[q] ~= nil and w.log[q].complete == true
		end,
		Objective = function(q, n)
			return w.log[q] ~= nil and w.log[q][n] == true
		end,
		Level = function()
			return w.level
		end,
		XP = function()
			return w.xp, w.xpMax, 0
		end,
		Map = function()
			return w.map
		end,
		Position = function()
			if not w.pos then
				return nil
			end
			return w.pos[1], w.pos[2], w.pos[3] or 0
		end,
		SpellKnown = function(id)
			return w.spells[id] == true
		end,
		ItemCount = function(id)
			return w.items[id] or 0
		end,
		Trivial = function(q)
			return w.trivial and w.trivial[q] == true
		end,
	}
	return w
end

local function new(mods, opts)
	local ns = load()
	local steps, modules = route(mods)
	local w = newWorld()
	if opts and opts.world then
		opts.world(w)
	end
	local saved = opts and opts.saved or {}
	local rt = ns.Runtime2.New(steps, opts and opts.quests or {}, w.api, saved, {
		race = 2,
		class = 1,
		modules = modules,
		all = opts and opts.net and (function()
			-- modules of the faction outside this route (other races' steps): the arrival reads its ways there too
			local all = {}
			for k, m in pairs(modules) do
				all[k] = m
			end
			for k, list in pairs(opts.net) do
				all[k] = { kind = "core", steps = list }
			end
			return all
		end)(),
		maps = opts and opts.maps or { [1429] = 0 },
		legs = opts and opts.legs,
		nodes = opts and opts.nodes,
	})
	rt:Evaluate()
	return rt, w, saved, ns
end

local function cur(rt)
	local c = rt:Current()
	return c and c.id
end

local function companions(rt)
	local out = {}
	for _, c in ipairs(rt:Current().companions) do
		out[#out + 1] = c.id
	end
	return table.concat(out, ",")
end

describe("Runtime2 conditions", function()
	it("passes a step whose condition does not hold where the route reaches it", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", nil, acc(A)),
					step("s2", { when = { log(B) } }, acc(C)), -- B not in the log: passed
					step("s3", nil, acc(D)),
				},
			},
		})
		assert.are.equal("s1", cur(rt))
		w.log[A] = {}
		rt:Evaluate()
		assert.are.equal("s3", cur(rt))
	end)

	it("fault: the same step with its condition met is shown", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{ step("s1", nil, acc(A)), step("s2", { when = { log(B) } }, acc(C)), step("s3", nil, acc(D)) },
			},
		}, {
			world = function(w)
				w.log[B] = {}
			end,
		})
		w.log[A] = {}
		rt:Evaluate()
		assert.are.equal("s2", cur(rt))
	end)

	it("unless level and level with points into it", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", { when = { neg(level(5, 7)) } }, acc(A)),
					step("s2", { when = { { 5, 5, 7, 3960 } } }, acc(B)),
					step("s3", nil, acc(C)),
				},
			},
		}, {
			world = function(w)
				w.level, w.xp = 8, 0
			end,
		})
		-- level 8: "unless level >7" fails, "level >7+3960" holds
		assert.are.equal("s2", cur(rt))
		assert.is_not_nil(w)
	end)

	it("the fixed values of version 1: auction house on, self-found and group off, phase from 4", function()
		local rt = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", { when = { play(2) } }, acc(A)), -- self-found: passed
					step("s2", { when = { play(3) } }, acc(B)), -- group version: passed
					step("s3", { when = { phase(2, 3) } }, acc(C)), -- phases 2 to 3: passed
					step("s4", { when = { play(1), phase(4, 6) } }, acc(D)),
				},
			},
		})
		assert.are.equal("s4", cur(rt))
	end)

	it("a condition with its own filter holds for the characters it does not name", function()
		local rt = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", { when = { { 1, { B }, c = { 5 } } } }, acc(A)), -- only priests need B in the log
					step("s2", nil, acc(C)),
				},
			},
		})
		assert.are.equal("s1", cur(rt)) -- the warrior (class 1) sees it
	end)

	it("fault: the same filter naming the character applies", function()
		local rt = new({
			{
				"m",
				{ 1, 10 },
				{ step("s1", { when = { { 1, { B }, c = { 1 } } } }, acc(A)), step("s2", nil, acc(C)) },
			},
		})
		assert.are.equal("s2", cur(rt))
	end)

	-- The window, the pins, the arrow and the item button read the step from Info: before 04.11.2026 it gave the
	-- compiled step unfiltered, and letters of other classes showed up in the window.
	it("Info gives the step without the elements of other classes and races", function()
		local mine, place = acc(A), go(1, 2)
		local otherClass = acc(B)
		otherClass.c = { 5 }
		local otherRace = hint("x")
		otherRace.r = { 5 }
		local rt = new({ { "m", { 1, 10 }, { step("s1", nil, mine, otherClass, otherRace, place) } } })
		local view = rt:Info(1).step
		assert.are.equal(2, #view)
		assert.are.equal(mine, view[1])
		assert.are.equal(place, view[2])
		assert.are.equal("s1", view.id)
	end)

	it("counterpart: elements the character's class and race name stay in the step", function()
		local own = acc(B)
		own.c = { 1 }
		own.r = { 2 }
		local rt = new({ { "m", { 1, 10 }, { step("s1", nil, acc(A), own) } } })
		assert.are.equal(2, #rt:Info(1).step)
	end)

	-- a flight, and the walk for characters without the flight point
	local function flightRoute()
		return {
			{
				"m",
				{ 1, 10 },
				{
					step("s1", { when = { { 23, 10 } } }, acc(A)),
					step("s2", { when = { neg({ 23, 10 }) } }, acc(B)),
					step("s3", nil, acc(C)),
				},
			},
		}
	end

	it("flight: a point the client reports undiscovered sends the character the walk", function()
		local rt = new(flightRoute(), {
			world = function(w)
				w.api.FlightKnown = function()
					return false
				end
			end,
		})
		assert.are.equal("s2", cur(rt))
	end)

	it("fault: flight known, or the client cannot tell, keeps the flight", function()
		for _, v in ipairs({ true, "nil" }) do
			local rt = new(flightRoute(), {
				world = function(w)
					w.api.FlightKnown = function()
						if v == "nil" then
							return nil
						end
						return v
					end
				end,
			})
			assert.are.equal("s1", cur(rt))
		end
		local rt, w = new(flightRoute()) -- no FlightKnown at all
		assert.are.equal("s1", cur(rt))
		-- the point recorded unknown (SeeFlights) counts over the client's answer
		local rt2 = new(flightRoute(), { saved = { flights = { [10] = false } } })
		assert.are.equal("s2", cur(rt2))
		assert.is_not_nil(w)
	end)
end)

describe("Runtime2 shown parts", function()
	local function ids(list)
		local out = {}
		for _, el in ipairs(list) do
			out[#out + 1] = tostring(el[1]) .. ":" .. tostring(el[2])
		end
		return table.concat(out, ",")
	end

	-- Discord 23.12.2026, h-v1-08-1434 s37: "accept 194, 185, 190" with two of them in the log named all three
	it("the window names only the accepts still to take", function()
		local rt = new({ { "m", { 1, 10 }, { step("s1", nil, acc(A), acc(B), acc(C)), step("s2", nil, acc(D)) } } }, {
			world = function(w)
				w.log[A], w.log[B] = {}, {}
			end,
		})
		local c = rt:Current()
		assert.are.equal("s1", c.id)
		assert.are.equal("1:" .. C, ids(c.shown))
		assert.are.equal(3, #c.step)
	end)

	it("fault: with none of them in the log all three stay", function()
		local rt = new({ { "m", { 1, 10 }, { step("s1", nil, acc(A), acc(B), acc(C)), step("s2", nil, acc(D)) } } })
		local c = rt:Current()
		assert.are.equal("1:" .. A .. ",1:" .. B .. ",1:" .. C, ids(c.shown))
	end)

	it("a done objective leaves the text, the open one stays", function()
		local rt = new({ { "m", { 1, 10 }, { step("s1", nil, comp(A, 1), comp(A, 2)), step("s2", nil, tin(A)) } } }, {
			world = function(w)
				w.log[A] = { [1] = true }
			end,
		})
		local c = rt:Current()
		assert.are.equal(1, #c.shown)
		assert.are.equal(2, c.shown[1].obj)
	end)

	it("the preview keeps the objective of a quest the route accepts before it", function()
		local rt =
			new({ { "m", { 1, 10 }, { step("s1", nil, acc(A)), step("s2", nil, comp(A)), step("s3", nil, tin(A)) } } })
		assert.are.equal("s1", cur(rt))
		local next = rt:Upcoming(2)
		assert.are.equal("s2", next[1].id)
		assert.are.equal("2:" .. A, ids(next[1].shown))
	end)
end)

describe("Runtime2 quest parts", function()
	it("a turn-in of a quest not in the log falls away, and with it the step", function()
		local rt =
			new({ { "m", { 1, 10 }, { step("s1", nil, tin(A)), step("s2", nil, acc(B)), step("s3", nil, acc(A)) } } })
		assert.are.equal("s2", cur(rt))
	end)

	it("fault: the quest in the log keeps the turn-in", function()
		local rt = new(
			{ { "m", { 1, 10 }, { step("s1", nil, tin(A)), step("s2", nil, acc(B)), step("s3", nil, acc(A)) } } },
			{
				world = function(w)
					w.log[A] = {}
				end,
			}
		)
		assert.are.equal("s1", cur(rt))
	end)

	it("a step falls away only when all its parts do: the open accept stays", function()
		local rt = new({ { "m", { 1, 10 }, { step("s1", nil, tin(A), acc(B)), step("s2", nil, acc(C)) } } })
		assert.are.equal("s1", cur(rt))
	end)

	-- "turnin 2479, accept 2480" for a rogue without 2479; A is accepted later in the route, so
	-- its turn-in at s1 falls away
	local function b1()
		return {
			{ "m", { 1, 10 }, { step("s1", nil, tin(A), acc(B)), step("s2", nil, acc(C)), step("s3", nil, acc(A)) } },
		}
	end

	it("an accept falls away while a prerequisite the route hands in before is not handed in", function()
		local quests = { [B] = { 5, 100, { { A } } } }
		local rt = new(b1(), { quests = quests })
		assert.are.equal("s2", cur(rt))
	end)

	it("fault: with the prerequisite handed in the accept stays", function()
		local quests = { [B] = { 5, 100, { { A } } } }
		local rt = new(b1(), {
			quests = quests,
			world = function(w)
				w.flagged[A] = true
			end,
		})
		assert.are.equal("s1", cur(rt))
	end)

	it("a prerequisite the route hands in only later does not hold the accept back (501 before 499)", function()
		local quests = { [B] = { 5, 100, { { A } } } }
		local rt = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", nil, acc(B)),
					step("s2", nil, acc(A)),
					step("s3", nil, tin(A)),
				},
			},
		}, { quests = quests })
		assert.are.equal("s1", cur(rt))
	end)

	it("a prerequisite the route never hands in does not hold the accept back (788 without 787)", function()
		local quests = { [B] = { 5, 100, { { A } } } }
		local rt = new(
			{ { "m", { 1, 10 }, { step("s1", nil, acc(B)), step("s2", nil, acc(C)) } } },
			{ quests = quests }
		)
		assert.are.equal("s1", cur(rt))
	end)

	it("a quest the route never accepts begins at its turn-in (case 7)", function()
		local rt, w = new({ { "m", { 1, 10 }, { step("s1", nil, tin(E)), step("s2", nil, acc(C)) } } })
		assert.are.equal("s1", cur(rt))
		w.flagged[E] = true
		rt:Evaluate()
		assert.are.equal("s2", cur(rt))
	end)

	it("fault: once the route accepts it somewhere, the turn-in without the quest falls away", function()
		local rt = new({
			{
				"m",
				{ 1, 10 },
				{ step("s1", nil, tin(E)), step("s2", nil, acc(C)), step("s3", nil, acc(E)) },
			},
		})
		assert.are.equal("s2", cur(rt))
	end)

	it("a turn-in with nowait does not hold the step", function()
		local rt = new({ { "m", { 1, 10 }, { step("s1", nil, acc(A), tin(B, true)), step("s2", nil, acc(C)) } } }, {
			world = function(w)
				w.log[A], w.log[B] = {}, {}
			end,
		})
		assert.are.equal("s2", cur(rt))
	end)

	-- Owner 27.12.2026 (TM-1227): a turn-in with nowait shows in the step window; it holds the step while its quest is in
	-- the log and complete, otherwise the step does not wait for it.
	it("a turn-in with nowait of a quest in the log that is not complete shows and does not hold the step", function()
		local rt, w = new(
			{ { "m", { 1, 10 }, { step("s1", nil, comp(A, 1), tin(B, true)), step("s2", nil, acc(C)) } } },
			{
				world = function(w)
					w.log[A], w.log[B] = {}, {}
				end,
			}
		)
		local c = rt:Current()
		assert.are.equal("s1", c.id)
		local shown = {}
		for _, el in ipairs(c.shown) do
			shown[#shown + 1] = el[1] .. ":" .. el[2]
		end
		assert.are.equal("2:" .. A .. ",3:" .. B, table.concat(shown, ","))
		assert.is_true(rt:DialogQuests(1).turnin[B]) -- the automation hands it in once it is complete
		w.log[A] = { [1] = true }
		rt:Evaluate()
		assert.are.equal("s2", cur(rt)) -- B not complete: the step does not wait for it
	end)

	it("a turn-in with nowait of a complete quest in the log holds the step until it is handed in", function()
		local rt, w = new(
			{ { "m", { 1, 10 }, { step("s1", nil, comp(A, 1), tin(B, true)), step("s2", nil, acc(C)) } } },
			{
				world = function(w)
					w.log[A], w.log[B] = {}, { complete = true }
				end,
			}
		)
		w.log[A] = { [1] = true }
		rt:Evaluate()
		assert.are.equal("s1", cur(rt))
		w.log[B], w.flagged[B] = nil, true
		rt:Evaluate()
		assert.are.equal("s2", cur(rt))
	end)

	it("a step of nowait turn-ins only: complete ones hold it, without them it ends at its goal", function()
		local mods = {
			{
				"m",
				{ 1, 10 },
				{ step("s1", nil, go(50, 50, 10), tin(A, true), tin(B, true)), step("s2", nil, acc(C)) },
			},
		}
		local rt, w = new(mods, {
			world = function(w)
				w.log[A], w.log[B] = { complete = true }, {}
				w.pos = { 50, 50 }
			end,
		})
		assert.are.equal("s1", cur(rt)) -- at the goal, A complete: the step waits for A
		w.log[A], w.flagged[A] = nil, true
		rt:Evaluate()
		assert.are.equal("s2", cur(rt)) -- A handed in, B not complete: nothing left to wait for
		local rt2 = new(mods, {
			world = function(w2)
				w2.log[A], w2.log[B] = {}, {}
				w2.pos = { 50, 50 }
			end,
		})
		assert.are.equal("s2", cur(rt2)) -- neither complete: the arrival ends the step
	end)

	it("a companion with a complete nowait turn-in stays until the turn-in", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", { till = "s3" }, tin(A, true), go(50, 50, 10)),
					step("s2", nil, comp(C, 1)),
					step("s3", nil, acc(D)),
				},
			},
		}, {
			world = function(w)
				w.log[A], w.log[C] = { complete = true }, {}
				w.pos = { 50, 50 }
			end,
		})
		assert.are.equal("s2", cur(rt))
		assert.are.equal(1, #rt:Companions(true))
		w.log[A], w.flagged[A] = nil, true
		rt:Evaluate()
		assert.are.equal(0, #rt:Companions(true))
	end)

	it("fault: the same turn-in without nowait holds the step", function()
		local rt, w = new({ { "m", { 1, 10 }, { step("s1", nil, comp(A, 1), tin(B)), step("s2", nil, acc(C)) } } }, {
			world = function(w)
				w.log[A], w.log[B] = {}, { complete = true }
			end,
		})
		w.log[A] = { [1] = true }
		rt:Evaluate()
		assert.are.equal("s1", cur(rt))
	end)
end)

describe("Runtime2 completion", function()
	it("objective n of a quest", function()
		local rt, w = new({ { "m", { 1, 10 }, { step("s1", nil, comp(A, 2)), step("s2", nil, acc(B)) } } }, {
			world = function(w)
				w.log[A] = { [1] = true }
			end,
		})
		assert.are.equal("s1", cur(rt))
		w.log[A][2] = true
		rt:Evaluate()
		assert.are.equal("s2", cur(rt))
	end)

	it("a step without counted parts is done at its last goal that is not a waypoint", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{ step("s1", nil, go(100, 100, 10, true), go(200, 200, 10)), step("s2", nil, acc(B)) },
			},
		})
		w.pos = { 100, 100 } -- at the waypoint only
		rt:Evaluate()
		assert.are.equal("s1", cur(rt))
		w.pos = { 205, 205 }
		rt:Evaluate()
		assert.are.equal("s2", cur(rt))
	end)

	it("a step with nothing to detect waits for the player's check; nocheck refuses it", function()
		local rt = new({
			{
				"m",
				{ 1, 10 },
				{ step("s1", nil, hint("x")), step("s2", { nocheck = true }, hint("y")), step("s3", nil, acc(B)) },
			},
		})
		assert.are.equal("s1", cur(rt))
		assert.is_true(rt:Check())
		assert.are.equal("s2", cur(rt))
		assert.is_false(rt:Check())
	end)

	it("learn: the spell known", function()
		local rt, w = new({ { "m", { 1, 10 }, { step("s1", nil, learn(5)), step("s2", nil, acc(B)) } } })
		assert.are.equal("s1", cur(rt))
		w.spells[5] = true
		rt:Evaluate()
		assert.are.equal("s2", cur(rt))
	end)
end)

describe("Runtime2 turn-in that either of two NPCs may take", function()
	-- Azshara s56/s57 (mages): A stands for Magecraft, B for Meeting with the Master, C for Magic Dust. The companion
	-- at the first NPC carries the turn-in of A as well; the second NPC's step keeps it as in the guide.
	local function azshara(first)
		return {
			{
				"m",
				{ 50, 52 },
				{
					step("s56", { till = "" }, unpack(first)),
					step("s57", nil, tin(A), acc(C)),
					step("s58", nil, acc(D)),
				},
			},
		}
	end
	local function world(w)
		w.log[A], w.log[B] = { complete = true }, { complete = true }
	end
	local function turnIn(rt, w, q)
		w.log[q], w.flagged[q] = nil, true
		rt:Evaluate()
	end

	it("the first NPC takes it: the second step only accepts", function()
		local rt, w = new(azshara({ tin(B), tin(A) }), { world = world })
		assert.are.equal("s57", cur(rt))
		assert.are.equal("s56", companions(rt))
		turnIn(rt, w, B)
		turnIn(rt, w, A)
		assert.are.equal("s57", cur(rt))
		assert.are.equal("", companions(rt))
		w.log[C] = {}
		rt:Evaluate()
		assert.are.equal("s58", cur(rt))
	end)

	it("only the second NPC takes it: the first step stays beside it until then", function()
		local rt, w = new(azshara({ tin(B), tin(A) }), { world = world })
		turnIn(rt, w, B)
		assert.are.equal("s57", cur(rt))
		assert.are.equal("s56", companions(rt)) -- A is still in the log: the line at the first NPC stays
		turnIn(rt, w, A)
		assert.are.equal("", companions(rt))
		w.log[C] = {}
		rt:Evaluate()
		assert.are.equal("s58", cur(rt))
	end)

	it("fault: without the turn-in at the first NPC nothing points back there while A waits", function()
		local rt, w = new(azshara({ tin(B) }), { world = world })
		turnIn(rt, w, B)
		assert.are.equal("s57", cur(rt))
		assert.are.equal("", companions(rt))
	end)
end)

describe("Runtime2 companion steps", function()
	it("until=<id> runs beside the steps up to its target and never holds them", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", { till = "s3" }, comp(A)),
					step("s2", nil, acc(B)),
					step("s3", nil, acc(C)),
					step("s4", nil, acc(D)),
				},
			},
		}, {
			world = function(w)
				w.log[A] = {}
			end,
		})
		assert.are.equal("s2", cur(rt))
		assert.are.equal("s1", companions(rt))
		w.log[B] = {}
		rt:Evaluate()
		assert.are.equal("s3", cur(rt))
		assert.are.equal("s1", companions(rt))
		w.log[C] = {}
		rt:Evaluate()
		assert.are.equal("s4", cur(rt))
		assert.are.equal("", companions(rt)) -- target passed
	end)

	it("a companion ends with its own parts", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{ step("s1", { till = "s3" }, comp(A)), step("s2", nil, acc(B)), step("s3", nil, acc(C)) },
			},
		}, {
			world = function(w)
				w.log[A] = {}
			end,
		})
		w.log[A].complete = true
		rt:Evaluate()
		assert.are.equal("", companions(rt))
	end)

	it("fault: without until the step holds the route", function()
		local rt = new({
			{
				"m",
				{ 1, 10 },
				{ step("s1", nil, comp(A)), step("s2", nil, acc(B)), step("s3", nil, acc(C)) },
			},
		}, {
			world = function(w)
				w.log[A] = {}
			end,
		})
		assert.are.equal("s1", cur(rt))
	end)

	it("until=next and until=end", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", { till = "" }, comp(A)),
					step("s2", { till = "*" }, comp(B)),
					step("s3", nil, acc(C)),
					step("s4", nil, acc(D)),
				},
			},
			{ "n", { 10, 12 }, { step("t1", nil, acc(E)) } },
		}, {
			world = function(w)
				w.log[A], w.log[B] = {}, {}
			end,
		})
		assert.are.equal("s3", cur(rt))
		assert.are.equal("s1,s2", companions(rt)) -- s1 runs until the next step s2, which is a companion too
		w.log[C] = {}
		rt:Evaluate()
		assert.are.equal("s4", cur(rt))
		assert.are.equal("s1,s2", companions(rt)) -- s1 waits for s2, which runs to the end of the module
		w.log[D] = {}
		rt:Evaluate()
		assert.are.equal("t1", cur(rt))
		assert.are.equal("", companions(rt)) -- until=end: the module is over
	end)

	it("two companions that name each other end by their parts; after= waits for the first", function()
		-- s80 opt until=s84 (accept), s84 until=s80 (buy), s85 after=s80
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s80", { opt = true, till = "s84" }, acc(A)),
					step("s84", { till = "s80" }, { 4, 77, 20, SRC, 0 }),
					step("s85", { after = "s80" }, go(0, 0, 10)),
					step("s86", nil, acc(B)),
				},
			},
		})
		assert.are.equal("s85", cur(rt))
		assert.are.equal("wait", rt:State(3))
		assert.are.equal("s80,s84", companions(rt))
		w.log[A] = {}
		w.pos = { 300, 300 }
		rt:Evaluate()
		assert.are.equal("open", rt:State(3)) -- s80 done: s85 no longer waits
		assert.are.equal("", companions(rt)) -- s84 ends with s80
	end)

	it("pin stays on top; hidden is not shown", function()
		local rt = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", { till = "s4" }, comp(A)),
					step("s2", { pin = true }, comp(B)),
					step("s3", { till = "s4", hide = true }, comp(C)),
					step("s4", nil, acc(D)),
				},
			},
		}, {
			world = function(w)
				w.log[A], w.log[B], w.log[C] = {}, {}, {}
			end,
		})
		assert.are.equal("s4", cur(rt))
		assert.are.equal("s2,s1", companions(rt))
		assert.are.equal(3, #rt:Companions(true))
	end)

	it("an optional step without counted parts runs beside the next step", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{ step("s1", { opt = true }, hint("x")), step("s2", nil, acc(B)), step("s3", nil, acc(C)) },
			},
		})
		assert.are.equal("s2", cur(rt))
		assert.are.equal("s1", companions(rt))
		w.log[B] = {}
		rt:Evaluate()
		assert.are.equal("", companions(rt))
	end)
end)

describe("Runtime2 dungeon question", function()
	local function dmods()
		return {
			{
				"m",
				{ 1, 10 },
				{
					step("s1", nil, acc(A)),
					step("s2", { when = { dungeon(209) } }, acc(B)),
					step("s3", { when = { neg(dungeon(209)) } }, acc(C)),
					step("s4", nil, acc(D)),
				},
			},
		}
	end

	it("asks at the first step with a dungeon condition and follows the answer", function()
		local rt, w = new(dmods())
		w.log[A] = {}
		rt:Evaluate()
		local c = rt:Current()
		assert.are.equal("s2", c.id)
		assert.are.same({ kind = "dungeon", key = "209", area = 209, step = "m/s2" }, c.question)
		assert.is_true(rt:AnswerDungeon(false))
		assert.are.equal("s3", cur(rt))
		assert.is_true(rt:Undo())
		assert.is_true(rt:AnswerDungeon(true))
		assert.are.equal("s2", cur(rt))
	end)

	it("fault: no question when every part of the step falls away anyway", function()
		local rt, w = new(dmods(), {
			world = function(w)
				w.flagged[B] = true -- the dungeon quest is handed in
			end,
		})
		w.log[A] = {}
		rt:Evaluate()
		-- s2 falls away, s3 still asks (its accept is open)
		assert.are.equal("s3", cur(rt))
		assert.is_not_nil(rt:Current().question)
	end)
end)

describe("Runtime2 jumps and the menu", function()
	it("a jump with a level condition skips a section", function()
		local rt = new({
			{
				"m",
				{ 20, 30 },
				{
					step("s1", { opt = true, when = { level(5, 27) } }, jump("s4")),
					step("s2", nil, acc(A)),
					step("s3", nil, acc(B)),
					step("s4", nil, acc(C)),
				},
			},
		}, {
			world = function(w)
				w.level = 28
			end,
		})
		assert.are.equal("s4", cur(rt))
	end)

	it("fault: below the level the section is played", function()
		local rt = new({
			{
				"m",
				{ 20, 30 },
				{
					step("s1", { opt = true, when = { level(5, 27) } }, jump("s4")),
					step("s2", nil, acc(A)),
					step("s3", nil, acc(B)),
					step("s4", nil, acc(C)),
				},
			},
		}, {
			world = function(w)
				w.level = 25
			end,
		})
		assert.are.equal("s2", cur(rt))
	end)

	it("choose remembers the answer, jumps by it and a jump back clears the answers after its target", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s6", nil, choose("a", "b", "c")),
					step("s6j1", { hide = true, when = { picked("s6", 1) } }, jump("s9")),
					step("s7", nil, acc(A)),
					step("s8", nil, choose("again", "end")),
					step("s8j1", { hide = true, when = { picked("s8", 1) } }, jump("s6")),
					step("s9", nil, acc(B)),
				},
			},
		})
		local c = rt:Current()
		assert.are.equal("s6", c.id)
		assert.are.same({ keys = { "a", "b", "c" } }, c.choose)
		assert.is_true(rt:Choose(2))
		assert.are.equal("s7", cur(rt))
		w.log[A] = {}
		rt:Evaluate()
		assert.are.equal("s8", cur(rt))
		assert.is_true(rt:Choose(1)) -- again: back to s6, its answer cleared
		assert.are.equal("s6", cur(rt))
		assert.is_nil(rt:Current().choose.picked)
		assert.is_true(rt:Choose(1))
		assert.are.equal("s9", cur(rt))
	end)
end)

describe("Runtime2 entry on any level", function()
	local function mods()
		return {
			{ "a", { 1, 10 }, { step("a1", nil, acc(A)), step("a2", nil, tin(A)) } },
			{ "b", { 10, 20 }, { step("b1", nil, acc(B)), step("b2", nil, tin(B)) } },
			{ "c", { 20, 30 }, { step("c1", nil, acc(C)), step("c2", nil, tin(C)) } },
			{ "d", { 30, 40 }, { step("d1", nil, acc(D)), step("d2", nil, tin(D)) } },
		}
	end

	it("starts at the first module whose level band reaches the character", function()
		local rt = new(mods(), {
			world = function(w)
				w.level = 21
			end,
		})
		assert.are.equal("c1", cur(rt))
	end)

	it("a quest handed in further along moves the entry there", function()
		local rt = new(mods(), {
			world = function(w)
				w.level, w.flagged[C] = 19, true
			end,
		})
		-- C is handed in at c2 (planned 20 to 30, above 19): no move
		assert.are.equal("b1", cur(rt))
		local rt2 = new(mods(), {
			world = function(w)
				w.level, w.flagged[C] = 20, true
			end,
		})
		assert.are.equal("d1", cur(rt2)) -- c2 is done, so the route goes on after it
	end)

	-- Owner 01.01.2027 (SP-0101): at login and level-up the guide neither jumps past a quest still in the log nor into a
	-- module planned above the character's level.
	describe("played without the route meanwhile (login, level-up)", function()
		local function at(anchor, lv, set)
			local rt, w = new(mods(), {
				saved = { anchor = anchor },
				world = function(w)
					w.level = lv
					set(w)
				end,
			})
			rt:Recheck()
			rt:Evaluate()
			return cur(rt), rt, w
		end

		it("good case: most of the stretch handed in and nothing in the log moves the route forward", function()
			assert.are.equal("d1", (at("a/a1", 20, function(w)
				w.flagged[A], w.flagged[C] = true, true
			end)))
		end)

		it("one quest handed in early moves nothing", function()
			assert.are.equal("a1", (at("a/a1", 20, function(w)
				w.flagged[C] = true
			end)))
		end)

		it("stops at the first step that still serves a quest in the log", function()
			local key, rt, w = at("a/a1", 20, function(w)
				w.flagged[A], w.flagged[C], w.log[B] = true, true, {}
			end)
			assert.are.equal("b2", key) -- the turn-in of B
			w.log[B], w.flagged[B] = nil, true
			rt:Recheck()
			rt:Evaluate()
			assert.are.equal("d1", cur(rt)) -- B is handed in: nothing holds the route any more
		end)

		it("a quest in the log the route serves only later does not hold it", function()
			assert.are.equal("d2", (at("a/a1", 30, function(w)
				w.flagged[A], w.flagged[C], w.log[D] = true, true, { complete = true }
			end)))
		end)

		it("never leads into a module planned above the character's level", function()
			local function early(w)
				w.flagged[B], w.flagged[D] = true, true -- two of the three turn-ins up to d2
			end
			assert.are.equal("c1", (at("b/b1", 29, early)))
			assert.are_not.equal("c1", (at("b/b1", 30, early)))
		end)
	end)
end)

-- Reports of 01.01.2027 in the released route: at login or a level-up the guide jumped to the first turn-in of a quest
-- handed in further along (SP-0101).
describe("Runtime2 jump at login in the Horde route", function()
	local ns
	-- the character stands at `anchor`, followed the route up to there and handed in `early` beside it
	local function real(race, class, lv, anchor, early, inLog)
		if not ns then
			wow.reset({})
			ns = wow.loadFiles({
				"Braindead4Ever/Routes/Routes.lua",
				"Braindead4Ever/Routes/XP.lua",
				"Braindead4Ever/Routes/Runtime2.lua",
				"Braindead4Ever/Routes/Data_Horde.lua",
			})
		end
		local data, w = ns.Routes.Load("Horde"), newWorld()
		w.level = lv
		for _, q in ipairs(inLog) do
			w.log[q] = {}
		end
		local rt = ns.Runtime2.New(
			ns.Routes.Steps("Horde", "speed", race, class),
			data.quests,
			w.api,
			{ anchor = anchor },
			{
				race = race,
				class = class,
				modules = data.modules,
				all = data.modules,
				maps = data.maps,
			}
		)
		local stop = assert(rt.index[anchor], anchor)
		for q, i in pairs(rt.firstTurnin) do
			if i < stop and not w.log[q] then
				w.flagged[q] = true
			end
		end
		for _, q in ipairs(early) do
			w.flagged[q] = true
		end
		rt:Evaluate()
		local before = rt.steps[rt.cur].key
		rt:Recheck()
		rt:Evaluate()
		return rt.steps[rt.cur].key, before
	end

	it(
		"Orc warlock, level 10: 828 handed in, Winds in the Desert (834) in the log: the guide stays with 834",
		function()
			local key, before = real(2, 9, 10, "h-v1-s02-1411/s212", { 828 }, { 834 })
			assert.are.equal("h-v1-s02-1411/s212", before) -- a trainer step right before 834 (s220)
			assert.are.equal(before, key) -- before the fix h-v1-s03-1411/s17
		end
	)

	it("Undead paladin, level 44 and 45: Stranglethorn quests handed in early do not skip Feralas", function()
		for _, lv in ipairs({ 44, 45 }) do
			for _, early in ipairs({ { 573 }, { 589 }, { 208 }, { 1420 }, { 573, 589, 208, 1420 } }) do
				local key, before = real(5, 2, lv, "h-v1-17-1444/s1", early, {})
				assert.are.equal(before, key)
				assert.matches("^h%-v1%-17%-1444/", key)
			end
		end
	end)

	it("good case: the whole of Feralas played without the guide moves it on to Stranglethorn", function()
		local played = {}
		for _, st in ipairs(ns.Routes.Load("Horde").modules["h-v1-17-1444"].steps) do
			for _, el in ipairs(st) do
				if el[1] == ns.Routes.VERB.TURNIN then
					played[#played + 1] = el[2]
				end
			end
		end
		played[#played + 1] = 573
		local key = real(5, 2, 45, "h-v1-17-1444/s1", played, {})
		assert.matches("^h%-v1%-18%-1434/", key)
	end)
end)

describe("Runtime2 player actions", function()
	it("skip, back and undo", function()
		local rt =
			new({ { "m", { 1, 10 }, { step("s1", nil, acc(A)), step("s2", nil, acc(B)), step("s3", nil, acc(C)) } } })
		assert.is_true(rt:Skip())
		assert.are.equal("s2", cur(rt))
		assert.is_true(rt:Back())
		assert.are.equal("s1", cur(rt))
		assert.is_true(rt:Undo())
		assert.are.equal("s2", cur(rt))
		assert.are.same({ kind = "skip", key = "m/s1", quest = A }, rt:LastAction())
	end)

	it("an abandon hint can be skipped; the kept quest is handed in only when complete (case 11)", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", { opt = true }, abandon(A)),
					step("s2", nil, acc(B)),
					step("s3", nil, tin(A)),
					step("s4", nil, acc(C)),
				},
			},
		}, {
			world = function(w)
				w.log[A] = {}
			end,
		})
		assert.are.equal("s1", cur(rt))
		assert.is_true(rt:Current().hintAbandon[A])
		rt:Skip()
		w.log[B] = {}
		rt:Evaluate()
		assert.are.equal("s4", cur(rt)) -- A is not complete: its turn-in falls away
	end)

	it("fault: an abandon the route takes back later is a work step", function()
		local rt = new({ {
			"m",
			{ 1, 10 },
			{ step("s1", nil, abandon(A)), step("s2", nil, acc(A)) },
		} }, {
			world = function(w)
				w.log[A] = {}
			end,
		})
		assert.is_nil(rt:Current().hintAbandon)
	end)

	it("events mark the current step or one of the next open ones", function()
		local rt, _, _, ns =
			new({ { "m", { 1, 10 }, { step("s1", nil, acc(A)), step("s2", nil, fp(10)), step("s3", nil, acc(C)) } } })
		assert.is_true(rt:MarkEvent(ns.Routes.VERB.FP, 10))
		assert.are.equal("done", rt:State(2))
		assert.is_false(rt:MarkEvent(ns.Routes.VERB.FP, 11))
	end)

	it("travel: done in the target zone", function()
		local rt, w = new({ { "m", { 1, 10 }, { step("s1", nil, travel(1411)), step("s2", nil, acc(B)) } } })
		assert.are.equal("s1", cur(rt))
		w.map = 1411
		rt:Evaluate()
		assert.are.equal("s2", cur(rt))
	end)
end)

describe("Runtime2 dialog quests and group quests", function()
	it("the current part of the route without parts that fall away", function()
		local rt = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", nil, acc(A), tin(F)), -- F not in the log
					step("s2", nil, acc(B)),
					step("s3", nil, tin(A)),
					step("s4", nil, acc(D)),
					step("s5", nil, acc(E)),
					step("s6", nil, acc(F)),
				},
			},
		})
		local dq = rt:DialogQuests(2)
		assert.is_true(dq.accept[A])
		assert.is_true(dq.accept[B])
		assert.is_nil(dq.turnin[F])
		assert.is_nil(dq.accept[E]) -- beyond the current step and the next two
	end)

	-- Owner 27.12.2026: a quest the route marks `accept … manual` the addon never accepts itself.
	it("a manual accept is never under accept, also at another accept of the same quest; its turn-in stays", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", nil, acc(B), { 1, A, SRC, 0, manual = true }),
					step("s2", nil, acc(A)), -- the same quest without manual
					step("s3", nil, tin(A)),
				},
			},
		})
		local dq = rt:DialogQuests(3)
		assert.is_true(dq.accept[B])
		assert.is_nil(dq.accept[A])
		w.log[B], w.log[A] = {}, { complete = true }
		rt:Evaluate()
		assert.is_true(rt:DialogQuests(3).turnin[A])
	end)

	it("a manual accept in a module of another character keeps the quest out too", function()
		local rt = new({ { "m", { 1, 10 }, { step("s1", nil, acc(A)), step("s2", nil, acc(B)) } } }, {
			net = { other = { step("x1", nil, { 1, A, SRC, 0, manual = true }) } },
		})
		local dq = rt:DialogQuests(2)
		assert.is_nil(dq.accept[A])
		assert.is_true(dq.accept[B])
	end)

	it("fault: without manual the automation takes the quest", function()
		local rt = new({ { "m", { 1, 10 }, { step("s1", nil, acc(B), acc(A)), step("s2", nil, acc(A)) } } })
		assert.is_true(rt:DialogQuests(2).accept[A])
	end)

	it("a case 2 quest in the log that turned grey is offered to abandon", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{ step("s1", nil, acc(A), hint("gruppe-spaeter")), step("s2", nil, acc(B)) },
			},
		})
		w.log[A] = {}
		rt:Evaluate()
		assert.is_nil(rt:Current().trivial)
		w.trivial = { [A] = true }
		assert.are.same({ A }, rt:Current().trivial)
	end)
end)

-- Rules found by the comparison with the gang model over the route 1 to 60 (plan E.3). Each with a case the
-- rule handles and its counterpart.
describe("Runtime2 window over the real route", function()
	local function collect(item, n, q)
		return { 4, item, n, SRC, 0, quest = q }
	end
	local function ids(list, rt)
		local out = {}
		for _, k in ipairs(list) do
			out[#out + 1] = rt.steps[k].id
		end
		table.sort(out)
		return table.concat(out, ",")
	end

	it("an item that starts the quest the step accepts counts once the quest is taken", function()
		local rt = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", nil, collect(800001, 1, A), acc(A)),
					step("s2", nil, acc(B)),
				},
			},
		}, {
			world = function(w)
				w.log[A] = {}
			end,
		})
		assert.are.equal("s2", cur(rt))
	end)

	it("counterpart: an item for a quest the step does not accept still counts", function()
		local rt = new(
			{ { "m", { 1, 10 }, {
				step("s1", nil, collect(800001, 1, A)),
				step("s2", nil, acc(B)),
			} } },
			{
				world = function(w)
					w.log[A] = {}
				end,
			}
		)
		assert.are.equal("s1", cur(rt))
	end)

	it("an item for a quest the route accepts later counts before the accept", function()
		local rt = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", nil, collect(800001, 15, A)),
					step("s2", nil, acc(A)),
					step("s3", nil, tin(A)),
				},
			},
		})
		assert.are.equal("s1", cur(rt))
	end)

	it("counterpart: an item for a quest the route does not accept again falls away", function()
		local rt = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", nil, acc(A)),
					step("s2", nil, acc(B)),
					step("s3", nil, collect(800001, 15, A)),
					step("s4", nil, acc(C)),
				},
			},
		})
		assert.is_true(rt:Away(rt.steps[3].els[1], rt.steps[3]))
	end)

	it("counterpart: an item for a quest handed in falls away", function()
		local rt = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", nil, collect(800001, 15, A)),
					step("s2", nil, acc(A)),
					step("s3", nil, acc(B)),
				},
			},
		}, {
			world = function(w)
				w.flagged[A] = true
			end,
		})
		assert.are.equal("s3", cur(rt))
		assert.is_true(rt:Away(rt.steps[1].els[1], rt.steps[1]))
	end)

	it("counterpart: an item for a quest locked by a predecessor the character passed falls away", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", nil, tin(D)),
					step("s2", nil, collect(800001, 15, A)),
					step("s3", nil, acc(A)),
					step("s4", nil, acc(B)),
				},
			},
		}, {
			quests = { [A] = { 5, 100, { { D } } } },
		})
		assert.is_true(rt:Away(rt.steps[2].els[1], rt.steps[2]))
		w.flagged[D] = true
		assert.is_false(rt:Away(rt.steps[2].els[1], rt.steps[2]))
	end)

	it("an item for a quest the route never accepts nor hands in counts like one without a quest", function()
		local rt = new({
			{ "m", { 1, 10 }, {
				step("s1", nil, collect(800001, 1, E)),
				step("s2", nil, acc(B)),
			} },
		})
		assert.are.equal("s1", cur(rt))
		assert.is_nil(rt:Away(rt.steps[1].els[1], rt.steps[1]))
	end)

	it("an until= target that fell away hands its end to the next step the character does", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", { till = "s2" }, comp(A)),
					step("s2", { when = { done(F) } }, acc(C)),
					step("s3", nil, acc(B)),
					step("s4", nil, acc(D)),
				},
			},
		}, {
			saved = { open = { ["m/s1"] = true } }, -- shown before: not held as fresh
			world = function(w)
				w.log[A] = {}
			end,
		})
		assert.are.equal("s3", cur(rt))
		assert.are.equal("s1", companions(rt)) -- s2 fell away: s1 stays beside s3
		w.log[B] = {}
		rt:Evaluate()
		assert.are.equal("", companions(rt))
	end)

	it("counterpart: an until= target the player did ends the companion", function()
		local rt = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", { till = "s2" }, comp(A)),
					step("s2", nil, acc(C)),
					step("s3", nil, acc(B)),
				},
			},
		}, {
			world = function(w)
				w.log[A] = {}
				w.log[C] = {}
			end,
		})
		assert.are.equal("s3", cur(rt))
		assert.are.equal("s1", companions(rt)) -- opened in this walk: shown once with s3
		rt.saved.open["m/s1"] = true -- shown: the next evaluation ends it
		rt:Evaluate()
		assert.are.equal("", companions(rt))
	end)

	it("after= is met when its target fell away", function()
		local rt = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", { till = "s3", when = { done(F) } }, comp(A)),
					step("s2", { after = "s1" }, acc(B)),
					step("s3", nil, acc(C)),
				},
			},
		})
		assert.are.equal("s2", cur(rt))
		assert.are.equal("open", rt:State(2))
	end)

	it("counterpart: after= waits for an open companion", function()
		local rt = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", { till = "s3" }, comp(A)),
					step("s2", { after = "s1" }, acc(B)),
					step("s3", nil, acc(C)),
				},
			},
		}, {
			world = function(w)
				w.log[A] = {}
			end,
		})
		assert.are.equal("wait", rt:State(2))
	end)

	it("a hidden step with nothing to detect does not hold the route", function()
		local rt = new({ { "m", { 1, 10 }, { step("s1", { hide = true }, hint("x")), step("s2", nil, acc(B)) } } })
		assert.are.equal("s2", cur(rt))
	end)

	it("counterpart: a hidden jump still jumps", function()
		local rt = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", { hide = true }, jump("s3")),
					step("s2", nil, acc(B)),
					step("s3", nil, acc(C)),
				},
			},
		})
		assert.are.equal("s3", cur(rt))
	end)

	it("a companion whose span is over when the walk opens it is shown once with the step it stops at", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", { till = "" }, hint("x")),
					step("s2", nil, acc(B)),
					step("s3", nil, acc(C)),
					step("s4", nil, acc(D)),
				},
			},
		}, {
			world = function(w)
				w.log[B] = {}
			end,
		})
		assert.are.equal("s3", cur(rt))
		assert.are.equal("s1", companions(rt))
		w.log[C] = {}
		rt:Evaluate()
		assert.are.equal("s4", cur(rt))
		assert.are.equal("", companions(rt))
	end)

	it("counterpart: a companion the window showed ends with its span", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", { till = "" }, hint("x")),
					step("s2", nil, acc(B)),
					step("s3", nil, acc(C)),
				},
			},
		})
		assert.are.equal("s2", cur(rt))
		assert.are.equal("s1", companions(rt))
		w.log[B] = {}
		rt:Evaluate()
		assert.are.equal("", companions(rt))
	end)

	it("a companion without counted parts ends at its point and does not come back", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", { till = "s3" }, go(100, 100, 20)),
					step("s2", { after = "s1" }, acc(B)),
					step("s3", nil, acc(C)),
				},
			},
		})
		assert.are.equal("wait", rt:State(2)) -- counterpart: before arrival s2 waits
		w.pos = { 100, 100 }
		rt:Evaluate()
		assert.are.equal("open", rt:State(2))
		w.pos = { 500, 500 }
		rt:Evaluate()
		assert.are.equal("", companions(rt))
		assert.are.equal("open", rt:State(2))
	end)

	it("a companion that ended does not come back when the walk looks back for passed companions", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", { till = "s4" }, acc(A), acc(D)),
					step("s2", { till = "s4", when = { log(A) } }, go(100, 100, 20)),
					step("s3", nil, acc(B)),
					step("s4", nil, acc(C)),
				},
			},
		})
		assert.are.equal("s3", cur(rt))
		w.log[A] = {}
		rt:Evaluate()
		assert.is_truthy(ids(rt:Companions(true), rt):find("s2")) -- fed by s1: comes
		w.pos = { 100, 100 }
		rt:Evaluate()
		rt:Evaluate()
		assert.is_falsy(ids(rt:Companions(true), rt):find("s2")) -- ended at its point
		w.pos = { 500, 500 }
		rt:Evaluate()
		assert.is_falsy(ids(rt:Companions(true), rt):find("s2"))
	end)

	it("an until= span ends when the route passes its end, not when the end's parts are done early", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", { till = "s3" }, comp(A)),
					step("s2", nil, acc(B)),
					step("s3", nil, comp(C)),
					step("s4", nil, acc(D)),
				},
			},
		}, {
			saved = { open = { ["m/s1"] = true } }, -- shown before: not held as fresh
			world = function(w)
				w.log[A] = {}
				w.log[C] = { complete = true } -- s3 done before the route gets there
			end,
		})
		assert.are.equal("s2", cur(rt))
		assert.are.equal("s1", companions(rt))
		w.log[B] = {} -- counterpart: the route passes s3, the span ends
		rt:Evaluate()
		assert.are.equal("s4", cur(rt))
		assert.are.equal("", companions(rt))
	end)

	it("an event marks every step on screen that names it", function()
		local rt, _, _, ns = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", { till = "s3", hide = true }, fp(5)),
					step("s2", { after = "s1" }, fp(5)),
					step("s3", nil, acc(C)),
				},
			},
		})
		assert.are.equal("s2", cur(rt))
		assert.is_true(rt:MarkEvent(ns.Routes.VERB.FP, 5))
		assert.are.equal("s3", cur(rt))
	end)

	it("counterpart: an event on screen does not mark a later step", function()
		local rt, w, _, ns = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", nil, fp(5)),
					step("s2", nil, acc(B)),
					step("s3", nil, fp(5)),
				},
			},
		})
		assert.is_true(rt:MarkEvent(ns.Routes.VERB.FP, 5))
		assert.are.equal("s2", cur(rt))
		w.log[B] = {}
		rt:Evaluate()
		assert.are.equal("s3", cur(rt))
	end)

	it("a passed companion comes when an earlier companion beside it did its quest part (s47, s49)", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", { till = "s4" }, acc(A)),
					step("s2", { till = "s4", when = { log(A) } }, comp(A)),
					step("s3", nil, acc(B)),
					step("s4", nil, acc(C)),
				},
			},
		})
		assert.are.equal("s3", cur(rt))
		assert.are.equal("s1", companions(rt))
		w.log[A] = {}
		rt:Evaluate()
		assert.are.equal("s2", ids(rt:Companions(true), rt))
	end)

	it("counterpart: a passed companion stays passed when the main step did the part (s228, s231)", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", { till = "s4" }, acc(A)),
					step("s2", { till = "s4", when = { log(D) } }, hint("x")),
					step("s3", nil, acc(D)),
					step("s4", nil, acc(C)),
				},
			},
		})
		assert.are.equal("s3", cur(rt))
		w.log[D] = {}
		rt:Evaluate()
		assert.are.equal("s4", cur(rt))
		assert.are.equal("s1", ids(rt:Companions(true), rt))
	end)
end)

describe("Runtime2 condition quest complete", function()
	it("holds when the quest in the log is complete (counterpart: in the log, not complete)", function()
		local rt, w = new(
			{ { "m", { 1, 10 }, {
				step("s1", { when = { cpl(A) } }, tin(A)),
				step("s2", nil, acc(B)),
			} } },
			{
				world = function(w)
					w.log[A] = {}
				end,
			}
		)
		assert.are.equal("away", rt:State(1))
		w.log[A] = { complete = true }
		assert.are.equal("open", rt:State(1))
	end)
end)

describe("Runtime2 level notice", function()
	-- A character already on the route (saved anchor): the entry by level does not move it.
	local function at(lv, band, saved, anchor, steps)
		saved = saved or {}
		saved.anchor = anchor or saved.anchor or "m/s1"
		return new({
			{ "m", band or { 26, 28 }, steps or { step("s1", nil, acc(A)), step("s2", nil, acc(B)) } },
		}, {
			world = function(w)
				w.level = lv
			end,
			saved = saved,
		})
	end

	it("behind: GAP_BEHIND levels under the planned level (counter case: one level less behind)", function()
		local g = at(23):Current().levelGap
		assert.are.same({ kind = "behind", level = 23, planned = 26, module = "m" }, g)
		assert.is_nil(at(24):Current().levelGap)
	end)

	it("ahead: GAP_AHEAD levels over the planned level (counter case: one level less ahead)", function()
		local g = at(29):Current().levelGap
		assert.are.equal("ahead", g.kind)
		assert.are.equal(26, g.planned)
		assert.is_nil(at(28):Current().levelGap)
		assert.is_nil(at(26):Current().levelGap)
	end)

	it("the planned level runs through the band by the step's place in the module", function()
		local five = {}
		for j = 1, 5 do
			five[j] = step("s" .. j, nil, acc(900100 + j))
		end
		-- band 20 to 30 over 5 steps: s1 plans 20, s5 plans 28
		assert.is_nil(at(22, { 20, 30 }, nil, "m/s1", five):Current().levelGap)
		local g = at(22, { 20, 30 }, nil, "m/s5", five):Current().levelGap
		assert.are.equal("behind", g.kind)
		assert.are.equal(28, g.planned)
	end)

	it("comes once per module and direction, also after a new start with the same save", function()
		local saved = {}
		local rt = at(29, nil, saved)
		assert.is_true(rt:LevelGapSeen("m", "ahead"))
		assert.is_nil(rt:Current().levelGap)
		assert.is_nil(at(29, nil, saved):Current().levelGap)
		local back = at(23, nil, saved):Current().levelGap -- the other direction still comes
		assert.are.equal("behind", back.kind)
	end)

	it("comes again in the next module (counter case: seen in the first module only)", function()
		local rt, w = new({
			{ "m1", { 20, 22 }, { step("s1", nil, acc(A)) } },
			{ "m2", { 22, 24 }, { step("s2", nil, acc(B)) } },
		}, {
			world = function(w)
				w.level = 27
			end,
			saved = { anchor = "m1/s1" },
		})
		assert.are.equal("m1", rt:Current().levelGap.module)
		rt:LevelGapSeen("m1", "ahead")
		assert.is_nil(rt:Current().levelGap)
		w.log[A] = {}
		rt:Evaluate()
		assert.are.equal("s2", cur(rt))
		assert.are.equal("m2", rt:Current().levelGap.module)
	end)

	it("says nothing in a start area, at the level cap and in a module without a band", function()
		assert.is_nil(at(20, { 1, 9 }):Current().levelGap) -- plans level 1: start area
		assert.are.equal("ahead", at(20, { 10, 12 }):Current().levelGap.kind) -- counter case: plans level 10
		assert.is_nil(at(60, { 56, 57 }):Current().levelGap)
		assert.are.equal("ahead", at(59, { 56, 57 }):Current().levelGap.kind) -- counter case: under the cap
		local rt = new({ { "m", nil, { step("s1", nil, acc(A)) } } }, {
			world = function(w)
				w.level = 40
			end,
			saved = { anchor = "m/s1" },
		})
		assert.is_nil(rt:Current().levelGap)
		assert.is_false(rt:LevelGapSeen("m", "sideways"))
		assert.is_false(rt:LevelGapSeen(nil, "ahead"))
	end)

	it("a dungeon's steps give no notice; its question names the gap (counter case: inside the plan)", function()
		local steps = { step("s1", { when = { dungeon(1581) } }, acc(A)), step("s2", nil, acc(B)) }
		local rt = at(30, nil, nil, "m/s1", steps)
		local c = rt:Current()
		assert.are.equal("dungeon", c.question.kind)
		assert.are.same({ kind = "ahead", levels = 4 }, c.question.gap)
		assert.is_nil(c.levelGap)
		rt:AnswerDungeon(true)
		rt:Evaluate()
		assert.are.equal("s1", cur(rt))
		assert.is_nil(rt:Current().levelGap) -- the dungeon was chosen
		assert.is_nil(at(27, nil, nil, "m/s1", steps):Current().question.gap)
	end)
end)

describe("Runtime2 entry quests (rule E1)", function()
	local function goto2(map, west, north, r)
		return { 5, map, west, north, r or 10, SRC, 0, 1 }
	end
	assert.is_not_nil(goto2)
	-- level 20, band 14 to 22: the entry is the module's first step
	local function at(steps, quests, setup)
		return new({ { "m", { 14, 22 }, steps } }, {
			quests = quests,
			world = function(w)
				w.level = 20
				if setup then
					setup(w)
				end
			end,
		})
	end

	it("a quest the game shows grey at the character's level falls away, a green one stays", function()
		-- level 20: grey up to quest level 13; A: level 10, grey; B: level 16
		local rt, _, saved = at(
			{ step("s1", nil, acc(A)), step("s2", nil, acc(B)), step("s3", nil, tin(A)), step("s4", nil, tin(B)) },
			{ [A] = { 10, 500 }, [B] = { 16, 800 } }
		)
		assert.are.equal("s2", cur(rt))
		assert.is_true(saved.dropped[A])
		assert.is_nil(saved.dropped[B])
	end)

	it("fault: green stays (level 14 at 20), and so does a quest without a level", function()
		local rt = at({ step("s1", nil, acc(A)), step("s2", nil, acc(B)) }, { [A] = { 14, 500 } })
		assert.are.equal("s1", cur(rt))
		local rt2 = at({ step("s1", nil, acc(A)), step("s2", nil, acc(B)) }, {})
		assert.are.equal("s1", cur(rt2))
	end)

	it("a class quest stays (counter case: a filter that leaves out one class)", function()
		local q = { [A] = { 10, 500 } }
		local rt = at({ step("s1", { c = { 1 } }, acc(A)), step("s2", nil, acc(B)) }, q)
		assert.are.equal("s1", cur(rt))
		local rt2 = at({ step("s1", { c = { 1, 2, 3, 4, 5, 7, 8, 9 } }, acc(A)), step("s2", nil, acc(B)) }, q)
		assert.are.equal("s2", cur(rt2))
	end)

	it("a quest that a quest that stays needs stays (counter case: no quest needs it)", function()
		local steps = { step("s1", nil, acc(A)), step("s2", nil, tin(A)), step("s3", nil, acc(B)) }
		local rt = at(steps, { [A] = { 10, 500 }, [B] = { 18, 900, { { A } } } })
		assert.are.equal("s1", cur(rt))
		local rt2 = at(steps, { [A] = { 10, 500 }, [B] = { 18, 900 } })
		assert.are.equal("s3", cur(rt2))
	end)

	it("grey by the game's colours: at 38 level 30 falls, level 31 stays; at 12 level 6 falls", function()
		local function run(lv, ql)
			return new({ { "m", { lv - 2, lv + 2 }, { step("s1", nil, acc(A)), step("s2", nil, acc(B)) } } }, {
				quests = { [A] = { ql, 500 } },
				world = function(w)
					w.level = lv
				end,
			})
		end
		assert.are.equal("s2", cur(run(38, 30)))
		assert.are.equal("s1", cur(run(38, 31)))
		assert.are.equal("s2", cur(run(12, 6)))
		assert.are.equal("s1", cur(run(12, 7)))
		assert.are.equal("s2", cur(run(55, 43)))
		assert.are.equal("s1", cur(run(55, 44)))
	end)

	it("a quest the accept step of a quest that stays names in a condition stays (counter case: none)", function()
		-- the route takes B only after A (when quest done A); the quest facts do not know it
		local steps = { step("s1", nil, acc(A)), step("s2", nil, tin(A)), step("s3", { when = { done(A) } }, acc(B)) }
		local rt = at(steps, { [A] = { 10, 500 }, [B] = { 18, 900 } })
		assert.are.equal("s1", cur(rt))
		local rt2 = at({ step("s1", nil, acc(A)), step("s2", nil, tin(A)), step("s3", nil, acc(B)) }, {
			[A] = { 10, 500 },
			[B] = { 18, 900 },
		})
		assert.are.equal("s3", cur(rt2))
	end)

	it("class variants of a step for every class are no class quest (counter case: two classes)", function()
		local q = { [A] = { 10, 500 } }
		local all = { { c = { 1, 4 } }, { c = { 2 } }, { c = { 5 } }, { c = { 8, 9 } }, { c = { 11 } }, { c = { 7 } } }
		local rt = at({ step("s1", { alt = all }, acc(A)), step("s2", nil, acc(B)) }, q)
		assert.are.equal("s2", cur(rt))
		local rt2 = at({ step("s1", { alt = { { c = { 1 } }, { c = { 2 } } } }, acc(A)), step("s2", nil, acc(B)) }, q)
		assert.are.equal("s1", cur(rt2))
	end)

	it("a quest in the log or handed in is not touched; a saved anchor gives no new entry", function()
		local q = { [A] = { 10, 500 } }
		local rt, _, saved = at({ step("s1", nil, tin(A)), step("s2", nil, acc(B)) }, q, function(w)
			w.log[A] = {}
		end)
		assert.are.equal("s1", cur(rt))
		assert.is_nil(saved.dropped[A])
		local rt2 = new({ { "m", { 14, 22 }, { step("s1", nil, acc(A)), step("s2", nil, acc(B)) } } }, {
			quests = q,
			saved = { anchor = "m/s1" },
			world = function(w)
				w.level = 20
			end,
		})
		assert.are.equal("s1", cur(rt2))
	end)
end)

describe("Runtime2 no level notice where the character starts (rule E2)", function()
	local function mods()
		return {
			{ "m1", { 20, 30 }, { step("s1", nil, acc(A)), step("s2", nil, acc(B)) } },
			{ "m2", { 20, 22 }, { step("s3", nil, acc(C)) } },
		}
	end

	it("the entry module gives no notice; the next one does", function()
		local rt, w = new(mods(), {
			world = function(w)
				w.level = 26
			end,
		})
		assert.are.equal("s1", cur(rt))
		assert.is_nil(rt:Current().levelGap)
		w.log[A], w.log[B] = {}, {}
		rt:Evaluate()
		assert.are.equal("s3", cur(rt))
		assert.are.equal("ahead", rt:Current().levelGap.kind)
	end)

	it("fault: a character already on the route (saved anchor) gets the notice in the same module", function()
		local rt = new(mods(), {
			saved = { anchor = "m1/s1" },
			world = function(w)
				w.level = 26
			end,
		})
		assert.are.equal("ahead", rt:Current().levelGap.kind)
	end)
end)

describe("Runtime2 arrival (rule E3)", function()
	local function goto2(map, west, north, r)
		return { 5, map, west, north, r or 10, SRC, 0, 1 }
	end
	local function travel2(map)
		return { 6, 0, map, SRC, 0 }
	end
	-- flight points 1 at (0, 0) and 2 at (5000, 0), both on map 1429 (instance 0), 100 seconds apart
	local NET = {
		net = {
			step("p1", nil, goto2(1429, 0, 0), fp(1)),
			step("p2", nil, goto2(1429, 5000, 0), fp(2)),
		},
	}
	local LEGS = { ["1>2"] = 100, ["2>1"] = 100 }
	local function far(pos, opts)
		opts = opts or {}
		return new({ { "m", { 18, 22 }, { step("s1", nil, goto2(1429, 5100, 0), acc(A)) } } }, {
			net = opts.net or NET,
			legs = opts.legs or LEGS,
			saved = opts.saved,
			maps = opts.maps,
			world = function(w)
				w.level, w.pos = 20, pos
			end,
		})
	end

	it("far from the start: walk to the flight master, fly to the point nearest the start", function()
		local rt = far({ 0, 50, 0 })
		local c = rt:Current()
		assert.are.equal("_anreise", c.key)
		assert.are.same({ kind = "fly", map = 1429, node = 2, origin = 1 }, c.arrival)
		assert.are.equal(2, c.step[2][2]) -- travel by air
		assert.are.equal(0, c.step[1][3]) -- to flight point 1
		assert.are.same({ 2 }, rt:Flights())
		assert.is_true(rt:WantsPosition())
		local up = rt:Upcoming(1)
		assert.are.equal("s1", up[1].id) -- the step the arrival leads to comes next
	end)

	it("fault: near the start, or the flight map showed the point unknown, the route's step shows", function()
		local rt, _, saved = far({ 4990, 0, 0 })
		assert.are.equal("s1", cur(rt))
		assert.is_nil(saved.arrive) -- walking is quickest: the arrival is over
		local rt2 = far({ 0, 50, 0 }, { saved = { flights = { [2] = false } } })
		assert.are.equal("s1", cur(rt2))
	end)

	it("the flight map the character opens settles a point: known flies, unknown walks", function()
		local rt, w = far({ 0, 50, 0 })
		rt:SeeFlights({ [2] = true })
		assert.are.equal("_anreise", rt:Current().key)
		rt:SeeFlights({ [2] = false })
		assert.are.equal("s1", cur(rt))
		assert.is_not_nil(w)
	end)

	it("landing near the start ends the arrival; it does not come back on the same continent", function()
		local rt, w, saved = far({ 0, 50, 0 })
		w.pos = { 5000, 0, 0 }
		rt:Evaluate()
		assert.are.equal("s1", cur(rt))
		assert.is_nil(saved.arrive)
		w.pos = { 0, 50, 0 }
		rt:Evaluate()
		assert.are.equal("s1", cur(rt))
	end)

	it("another continent: to the place where the route changes continent, also later on the route", function()
		local net = {
			net = {
				step("t1", nil, goto2(1429, 0, 0, 40), travel2(1430)),
				step("t2", nil, goto2(1430, 100, 100)),
			},
		}
		local rt = new({ { "m", { 18, 22 }, { step("s1", nil, goto2(1430, 200, 200), acc(A)) } } }, {
			net = net,
			maps = { [1429] = 0, [1430] = 1 },
			saved = { anchor = "m/s1" },
			world = function(w)
				w.level, w.pos = 20, { 300, 300, 0 }
			end,
		})
		local c = rt:Current()
		assert.are.equal("_anreise", c.key)
		assert.are.equal("cross", c.arrival.kind)
		assert.are.equal(1430, c.step[2][3])
		assert.are.equal("cross", c.step[2].arrive)
		-- counter case: no crossing in the route, the window shows the step (and says the goal is elsewhere)
		local rt2 = new({ { "m", { 18, 22 }, { step("s1", nil, goto2(1430, 200, 200), acc(A)) } } }, {
			maps = { [1429] = 0, [1430] = 1 },
			saved = { anchor = "m/s1" },
			world = function(w)
				w.level, w.pos = 20, { 300, 300, 0 }
			end,
		})
		assert.are.equal("s1", cur(rt2))
	end)

	it("check or skip during the arrival ends it without touching the step", function()
		local rt, _, saved = far({ 0, 50, 0 })
		assert.is_true(rt:Check())
		assert.are.equal("s1", cur(rt))
		assert.is_nil(saved.marks["m/s1"])
		assert.are.equal("m/s1", saved.arriveOff)
		local rt2 = far({ 0, 50, 0 })
		assert.is_true(rt2:Skip("_anreise"))
		assert.are.equal("s1", cur(rt2))
		assert.is_false(rt2:Skip("_anreise")) -- over
	end)

	it(
		"a crossing whose module goes on elsewhere lands where the way back starts (counter case: no way back)",
		function()
			local function run(net)
				return new({ { "m", { 18, 22 }, { step("s1", nil, goto2(1429, 50, 50), acc(A)) } } }, {
					net = net,
					maps = { [1429] = 0, [1430] = 1 },
					saved = { anchor = "m/s1" },
					world = function(w)
						w.level, w.pos = 20, { 300, 300, 1 }
					end,
				})
			end
			local back = {
				a = { step("t1", nil, goto2(1429, 0, 0, 40), travel2(1430)), step("t2", nil, goto2(1430, 100, 100)) },
				b = { step("u1", nil, goto2(1430, 100, 100, 40), travel2(1429)) },
			}
			local rt = run(back)
			local c = rt:Current()
			assert.are.equal("cross", c.arrival.kind)
			assert.are.equal(1429, c.step[2][3])
			assert.are.equal(100, c.step[1][3]) -- from the tower on this side
			local rt2 = run({ b = back.b })
			assert.are.equal("s1", cur(rt2))
		end
	)

	it("a hearthstone step stays the route's own way (counter case: the goto after it alone)", function()
		local net = {
			net = {
				step("t1", nil, goto2(1429, 0, 0, 40), travel2(1430)),
				step("t2", nil, goto2(1430, 100, 100)),
			},
		}
		local function run(steps)
			return new({ { "m", { 18, 22 }, steps } }, {
				net = net,
				maps = { [1429] = 0, [1430] = 1 },
				world = function(w)
					w.level, w.pos = 20, { 300, 300, 0 }
				end,
			})
		end
		local rt = run({ step("s1", nil, { 7, SRC, 0 }), step("s2", nil, goto2(1430, 200, 200), acc(A)) })
		assert.are.equal("s1", cur(rt))
		local rt2 = run({ step("s2", nil, goto2(1430, 200, 200), acc(A)) })
		assert.are.equal("_anreise", rt2:Current().key)
	end)

	it("a hearthstone or teleport beside the step stays the route's way (counter case: another spell)", function()
		local net = {
			net = {
				step("t1", nil, goto2(1429, 0, 0, 40), travel2(1430)),
				step("t2", nil, goto2(1430, 100, 100)),
			},
		}
		local function run(el)
			return new({
				{ "m", { 18, 22 }, { step("s1", { till = "" }, el), step("s2", nil, goto2(1430, 200, 200), acc(A)) } },
			}, {
				net = net,
				maps = { [1429] = 0, [1430] = 1 },
				saved = { anchor = "m/s1" },
				world = function(w)
					w.level, w.pos = 20, { 300, 300, 0 }
				end,
			})
		end
		local rt = run({ 7, SRC, 0 }) -- hs until=next
		assert.are.equal("s2", cur(rt))
		assert.are.equal("s1", companions(rt))
		local rt2 = run({ 15, 18960, SRC, 0 }) -- Teleport: Moonglade until=next
		assert.are.equal("s2", cur(rt2))
		local rt3 = run({ 15, 688, SRC, 0 }) -- Summon Imp: no way of its own
		assert.are.equal("_anreise", rt3:Current().key)
	end)

	it("a ride the route takes on the same continent (counter case: a zone change on foot)", function()
		local function run(landing)
			return new({ { "m", { 18, 22 }, { step("s1", nil, goto2(1431, 9100, 0), acc(A)) } } }, {
				net = {
					net = {
						step("t1", nil, goto2(1429, 0, 0, 30), travel2(1431)),
						step("t2", nil, goto2(1431, landing, 0)),
					},
				},
				maps = { [1429] = 0, [1431] = 0 },
				world = function(w)
					w.level, w.pos = 20, { 100, 0, 0 }
				end,
			})
		end
		local c = run(9000):Current()
		assert.are.equal("_anreise", c.key)
		assert.are.equal("cross", c.arrival.kind)
		assert.are.equal(1431, c.step[2][3])
		assert.are.equal("s1", cur(run(3000))) -- 3,000 yards: walking into the next zone, no ride
	end)

	it("in an instance (no position) the arrival waits and the step shows", function()
		local rt, w, saved = far(nil)
		assert.are.equal("s1", cur(rt))
		assert.is_true(saved.arrive)
		w.pos = { 0, 50, 0 }
		rt:Evaluate()
		assert.are.equal("_anreise", rt:Current().key)
	end)
end)

describe("Runtime2 flight map", function()
	it("a point the map shows as known is saved as known and its condition holds", function()
		local function flight(node)
			return { 23, node }
		end
		local rt, _, saved = new({
			{ "m", { 1, 10 }, { step("s1", { when = { flight(10) } }, acc(A)), step("s2", nil, acc(B)) } },
		}, { saved = { anchor = "m/s1", flights = { [10] = false } } })
		assert.are.equal("s2", cur(rt))
		rt:SeeFlights({ [10] = true })
		assert.is_true(saved.flights[10])
		saved.anchor = "m/s1"
		rt:Evaluate()
		assert.are.equal("s1", cur(rt))
	end)
end)

describe("Runtime2 flights for the automation", function()
	local function fly(node)
		return { 33, node, SRC, 0 }
	end

	it("names the flight of the current step", function()
		local rt = new({ { "m", { 1, 10 }, { step("s1", nil, fly(56)), step("s2", nil, acc(A)) } } })
		assert.are.equal("s1", cur(rt))
		assert.are.same({ 56 }, rt:Flights())
	end)

	it("names it also with an open companion before it (h-v1-27-1448 s6 and s8)", function()
		local rt = new({
			{
				"m",
				{ 1, 10 },
				{ step("s6", { opt = true, till = "s9" }, acc(A)), step("s8", nil, fly(56)), step("s9", nil, acc(B)) },
			},
		})
		assert.are.equal("s8", cur(rt))
		assert.are.equal("s6", companions(rt))
		assert.are.same({ 56 }, rt:Flights())
	end)

	it("names the flight of a companion beside the current step (s32 beside s35)", function()
		local rt = new({
			{ "m", { 1, 10 }, { step("s32", { till = "s35" }, fly(79)), step("s35", nil, acc(A)) } },
		})
		assert.are.equal("s35", cur(rt))
		assert.are.same({ 79 }, rt:Flights())
	end)

	it("counter case: a flight further ahead, a flight that landed and a waiting question name none", function()
		local rt, w = new({ { "m", { 1, 10 }, { step("s1", nil, acc(A)), step("s2", nil, fly(56)) } } })
		assert.are.same({}, rt:Flights()) -- s1 is still open
		w.log[A] = {}
		rt:Evaluate()
		assert.are.same({ 56 }, rt:Flights())
		assert.is_true(rt:MarkEvent(33, 56)) -- landed
		rt:Evaluate()
		assert.are.same({}, rt:Flights())
		local rq =
			new({ { "m", { 1, 10 }, { step("s1", { when = { dungeon(209) } }, fly(56)), step("s2", nil, acc(B)) } } })
		assert.is_not_nil(rq:Current().question)
		assert.are.same({}, rq:Flights())
	end)
end)

describe("Runtime2 merchant and innkeeper for the automation", function()
	local function vendor(npc)
		return { 16, npc or 0, SRC, 0 }
	end
	local function target(npc)
		return { 24, npc, SRC, 0 }
	end
	local function sethome(area)
		return { 8, SRC, 0, area = area }
	end

	it("names the merchant of the current step, its vendor NPC before its target", function()
		local rt = new({
			{ "m", { 1, 10 }, { step("s1", nil, go(500, 500), vendor(), target(2848)), step("s2", nil, acc(A)) } },
		})
		assert.are.equal("s1", cur(rt))
		assert.are.same({ vendor = { npcs = { [2848] = true } } }, rt:Services())
		local rv = new({
			{
				"m",
				{ 1, 10 },
				{ step("s1", nil, go(500, 500), vendor(271465), target(2848)), step("s2", nil, acc(A)) },
			},
		})
		assert.are.same({ vendor = { npcs = { [271465] = true } } }, rv:Services())
		local ra = new({ { "m", { 1, 10 }, { step("s1", nil, go(500, 500), vendor()), step("s2", nil, acc(A)) } } })
		assert.are.same({ vendor = { any = true } }, ra:Services())
	end)

	it("names the merchant of the merchant step just done (h-v1-18-1434 s94)", function()
		local rt, w = new({
			{ "m", { 1, 10 }, { step("s94", nil, go(100, 100), vendor(), target(2848)), step("s95", nil, acc(A)) } },
		})
		assert.are.equal("s94", cur(rt))
		w.pos = { 100, 100 }
		rt:MarkEvent(16) -- the merchant window opens
		assert.are.equal("s95", cur(rt))
		assert.are.same({ vendor = { npcs = { [2848] = true } } }, rt:Services())
	end)

	it("counter case: a merchant step behind a step with a counted part names none", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", nil, go(100, 100), vendor(), target(2848)),
					step("s2", nil, acc(A)),
					step("s3", nil, acc(B)),
				},
			},
		})
		w.pos = { 100, 100 }
		rt:MarkEvent(16)
		w.log[A] = {}
		rt:Evaluate()
		assert.are.equal("s3", cur(rt))
		assert.are.same({}, rt:Services())
	end)

	it("names the innkeeper and area of the open hearthstone step, none once it is set", function()
		local home
		local rt, _, saved = new({
			{
				"m",
				{ 1, 10 },
				{ step("s29", nil, go(500, 500), sethome(380), target(3934)), step("s30", nil, acc(A)) },
			},
		}, {
			world = function(w)
				w.api.Home = function(area)
					return home == area
				end
			end,
		})
		assert.are.equal("s29", cur(rt))
		assert.are.same({ home = { area = 380, npcs = { [3934] = true } } }, rt:Services())
		home = 380
		rt:Evaluate()
		assert.are.equal("s30", cur(rt))
		assert.are.same({}, rt:Services())
		assert.is_table(saved)
	end)

	it("counter case: a hearthstone step further ahead and a waiting question name none", function()
		local rt = new({
			{ "m", { 1, 10 }, { step("s1", nil, acc(A)), step("s2", nil, go(500, 500), sethome(380), target(3934)) } },
		})
		assert.are.same({}, rt:Services())
		local rq = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", { when = { dungeon(209) } }, go(500, 500), vendor(), target(2848)),
					step("s2", nil, acc(B)),
				},
			},
		})
		assert.is_not_nil(rq:Current().question)
		assert.are.same({}, rq:Services())
	end)
end)

describe("Runtime2 merchant step ends at the merchant window (owner 27.12.2026, HF-1227)", function()
	local function vendor(npc)
		return { 16, npc or 0, SRC, 0 }
	end
	local function target(npc)
		return { 24, npc, SRC, 0 }
	end
	local function sethome(area)
		return { 8, SRC, 0, area = area }
	end

	it("arriving does not end the merchant step, the merchant window does", function()
		local rt, w = new({
			{ "m", { 1, 10 }, { step("s1", nil, go(100, 100), vendor(), target(2848)), step("s2", nil, acc(A)) } },
		})
		w.pos = { 100, 100 }
		rt:Evaluate()
		assert.are.equal("s1", cur(rt))
		assert.is_true(rt:MarkEvent(16))
		assert.are.equal("s2", cur(rt))
	end)

	it("a merchant within reach of the step before shows after it (Tirisfal s15 beside s12)", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s12", nil, go(100, 100), acc(A)),
					step("s15", nil, go(106.5, 100), vendor(), target(5749)),
					step("s16", nil, go(300, 300), acc(B)),
				},
			},
		})
		w.pos = { 100, 100 } -- at s12, 6.5 yards from the merchant of s15
		rt:Evaluate()
		assert.are.equal("s12", cur(rt))
		w.log[A] = {}
		rt:Evaluate()
		assert.are.equal("s15", cur(rt))
		rt:MarkEvent(16)
		assert.are.equal("s16", cur(rt))
	end)

	it("a merchant companion stays on screen until the merchant window opens", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", { opt = true }, go(100, 100), vendor(), target(2848)),
					step("s2", nil, go(102, 100), acc(A)),
					step("s3", nil, acc(B)),
				},
			},
		})
		w.pos = { 100, 100 }
		rt:Evaluate()
		assert.are.equal("s2", cur(rt))
		assert.are.equal("s1", companions(rt))
		rt:MarkEvent(16, 2848)
		assert.are.equal("", companions(rt))
		assert.are.equal("s2", cur(rt))
	end)

	it(
		"counter case: a companion does not end at another merchant's window (Barrens s53 beside the innkeeper)",
		function()
			local function scan(npc)
				return { 26, npc, SRC, 0 }
			end
			local rt = new({
				{
					"m",
					{ 1, 10 },
					{
						step("s53", { pin = true, till = "s58" }, go(100, 100, 0), vendor(), scan(3658)),
						step("s54", nil, go(120, 100), vendor(), target(3934)),
						step("s55", nil, acc(A)),
						step("s58", nil, acc(B)),
					},
				},
			})
			assert.are.equal("s54", cur(rt))
			assert.are.equal("s53", companions(rt))
			rt:MerchantOpen(3934) -- the innkeeper's window: ends s54, Lizzarik's hint stays
			rt:MerchantClosed()
			assert.are.equal("s55", cur(rt))
			assert.are.equal("s53", companions(rt))
			rt:MerchantOpen(3658)
			assert.are.equal("", companions(rt))
		end
	)

	it("a merchant step that comes on screen while the window is open ends (Skyborne s288 after s287)", function()
		local function collect(item, n)
			return { 4, item, n, SRC, 0 }
		end
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s287", nil, go(100, 100), collect(2495, 1), target(257421)),
					step("s288", nil, go(100, 100), vendor(257421)),
					step("s289", nil, acc(A)),
				},
			},
		})
		w.pos = { 100, 100 }
		assert.are.equal("s287", cur(rt))
		rt:MerchantOpen(257421)
		assert.are.equal("s287", cur(rt))
		w.items[2495] = 1 -- bought, the window still open
		rt:Evaluate()
		assert.are.equal("s289", cur(rt))
	end)

	it(
		"counter case: a merchant step at another merchant that comes on screen while the window is open waits (h-v1-09-1435 s60, s67)",
		function()
			local rt, w = new({
				{
					"m",
					{ 1, 10 },
					{
						step("s60", nil, go(100, 100), vendor(0), target(2848)),
						step("s67", nil, go(300, 300), vendor(0), target(5611)),
						step("s68", nil, acc(A)),
					},
				},
			})
			w.pos = { 100, 100 }
			rt:MerchantOpen(2848)
			assert.are.equal("s67", cur(rt))
			w.pos = { 300, 300 }
			rt:Evaluate()
			assert.are.equal("s67", cur(rt))
			rt:MerchantClosed()
			rt:MerchantOpen(5611)
			assert.are.equal("s68", cur(rt))
		end
	)

	it("counter case: after the window closed a merchant step that comes on screen waits", function()
		local function collect(item, n)
			return { 4, item, n, SRC, 0 }
		end
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s287", nil, go(100, 100), collect(2495, 1), target(257421)),
					step("s288", nil, go(100, 100), vendor(257421)),
					step("s289", nil, acc(A)),
				},
			},
		})
		w.pos = { 100, 100 }
		rt:MerchantOpen(257421)
		rt:MerchantClosed()
		w.items[2495] = 1
		rt:Evaluate()
		assert.are.equal("s288", cur(rt))
	end)

	it("counter case: the merchant window does not end a step with another counted part", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{ step("s1", nil, go(100, 100), sethome(380), vendor(), target(3934)), step("s2", nil, acc(A)) },
			},
		}, {
			world = function(wd)
				wd.api.Home = function()
					return false
				end
			end,
		})
		w.pos = { 100, 100 }
		assert.is_false(rt:MarkEvent(16))
		assert.are.equal("s1", cur(rt))
		rt:MarkEvent(8) -- the hearthstone is set
		assert.are.equal("s2", cur(rt))
	end)

	it("counter case: the merchant window marks no merchant step further ahead", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", nil, acc(A)),
					step("s2", nil, go(500, 500), vendor(), target(2848)),
					step("s3", nil, acc(B)),
				},
			},
		})
		assert.are.equal("s1", cur(rt))
		assert.is_false(rt:MarkEvent(16)) -- a merchant window at s1: s2 is not on screen
		w.log[A] = {}
		rt:Evaluate()
		assert.are.equal("s2", cur(rt))
	end)

	it("counter case: a merchant step whose quest is handed in already falls away (Durotar s137)", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s136", nil, go(100, 100), vendor(), tin(A), target(6928)),
					step("s137", { opt = true }, go(100, 100), vendor(), tin(A), target(6928)),
					step("s138", nil, acc(B)),
				},
			},
		}, {
			world = function(wd)
				wd.log[A] = { complete = true }
			end,
		})
		assert.are.equal("s136", cur(rt))
		w.log[A] = nil
		w.flagged[A] = true -- handed in at s136
		rt:Evaluate()
		assert.are.equal("s138", cur(rt))
		assert.are.equal("", companions(rt))
	end)

	it("real route: the merchant steps Tirisfal s15 and Barrens s139 wait for the merchant window", function()
		wow.reset({})
		local ns = wow.loadFiles({
			"Braindead4Ever/Routes/Routes.lua",
			"Braindead4Ever/Routes/XP.lua",
			"Braindead4Ever/Routes/Runtime2.lua",
			"Braindead4Ever/Routes/Data_Horde.lua",
		})
		local R = ns.Routes
		local data = R.Load("Horde")
		for _, case in ipairs({ { 5, 9, "h-v1-s05-1420", "s15" }, { 2, 1, "h-v1-02-1413", "s139" } }) do
			local steps = R.Steps("Horde", "speed", case[1], case[2])
			local w = newWorld()
			local rt = ns.Runtime2.New(steps, data.quests, w.api, {}, {
				race = case[1],
				class = case[2],
				modules = data.modules,
				all = data.modules,
				maps = data.maps,
			})
			local i
			for k, s in ipairs(rt.steps) do
				if s.key == case[3] .. "/" .. case[4] then
					i = k
				end
			end
			assert(i, case[4])
			local s = rt.steps[i]
			assert.is_true(s.sells, case[4])
			local g = s.goal
			w.pos = { g[3], g[4], rt.maps[g[2]] } -- standing at the merchant
			w.map = g[2]
			rt.Cond = function()
				return true
			end
			assert.are.equal("open", rt:State(i), case[4])
		end
	end)
end)

describe("Runtime2 bank step for the automation", function()
	local function bank(what, items)
		return { 19, what, items, SRC, 0 }
	end

	it("names the open bank element of the current step until its items are where it wants them", function()
		local rt, w = new({
			{ "m", { 1, 10 }, { step("s68", nil, bank(2, { 2725, 2728 })), step("s69", nil, acc(A)) } },
		}, {
			world = function(wd)
				wd.api.BagCount = function(item)
					return wd.items[item] or 0
				end
				wd.items[2725], wd.items[2728] = 1, 1
			end,
		})
		assert.are.equal("s68", cur(rt))
		assert.are.same({ bank = { what = 2, items = { 2725, 2728 }, key = "m/s68" } }, rt:Services())
		w.items[2725], w.items[2728] = 0, 0 -- stored
		rt:Evaluate()
		assert.are.equal("s69", cur(rt))
		assert.are.same({}, rt:Services())
	end)

	it("counter case: a bank step further ahead names none", function()
		local rt = new({ { "m", { 1, 10 }, { step("s1", nil, acc(A)), step("s2", nil, bank(1, { 5075 })) } } })
		assert.are.same({}, rt:Services())
	end)
end)

-- Faults the code review after the mutation test found (22.12.2026); every case fails on the code before the fix.
describe("Runtime2 fault hunt", function()
	local VB = { HS = 7, FP = 9, FLY = 33, DEATHSKIP = 22 }
	local function hs()
		return { VB.HS, SRC, 0 }
	end
	local function fly(node)
		return { VB.FLY, node, SRC, 0 }
	end
	local function zone(map)
		return { 6, map }
	end
	local function goto2(map, west, north, r)
		return { 5, map, west, north, r or 10, SRC, 0, 1 }
	end
	local function travel2(map)
		return { 6, 0, map, SRC, 0 }
	end

	it("the steps after a hearthstone are decided where it lands (counter case: no move, time runs out)", function()
		local steps = { step("s1", nil, hs()), step("s2", { when = { zone(1411) } }, acc(A)), step("s3", nil, acc(B)) }
		local rt, w = new({ { "m", { 1, 10 }, steps } }, {
			world = function(w)
				w.pos, w.time = { 0, 0, 0 }, 100
				w.api.Time = function()
					return w.time
				end
			end,
		})
		assert.are.equal("s1", cur(rt))
		assert.is_true(rt:MarkEvent(VB.HS))
		assert.are.equal("s1", cur(rt)) -- the cast ended, the character still stands at the old place
		assert.is_true(rt:WantsPosition())
		w.map, w.pos = 1411, { 5000, 5000, 0 }
		rt:Evaluate()
		assert.are.equal("s2", cur(rt))
		local rt2, w2 = new({ { "m", { 1, 10 }, steps } }, {
			world = function(ww)
				ww.pos, ww.time = { 0, 0, 0 }, 100
				ww.api.Time = function()
					return ww.time
				end
			end,
		})
		rt2:MarkEvent(VB.HS)
		w2.time = 116
		rt2:Evaluate()
		assert.are.equal("s3", cur(rt2))
	end)

	it("an event at the end of the route marks nothing (counter case: an event on the route)", function()
		local rt, w = new({ { "m", { 1, 10 }, { step("s1", nil, acc(A)) } } })
		w.log[A] = {}
		rt:Evaluate()
		assert.is_nil(rt:Current())
		assert.is_false(rt:MarkEvent(VB.HS))
		assert.is_false(rt:MarkEvent(VB.FP, 10))
		local rt2 = new({ { "m", { 1, 10 }, { step("s1", nil, hs()), step("s2", nil, acc(A)) } } })
		assert.is_true(rt2:MarkEvent(VB.HS))
	end)

	it("the flight point of a step does not finish its flight (counter case: the landing does)", function()
		local rt = new({ { "m", { 1, 10 }, { step("s1", nil, fp(10), fly(20)), step("s2", nil, acc(B)) } } })
		assert.is_true(rt:MarkEvent(VB.FP, 10))
		assert.are.equal("s1", cur(rt))
		assert.are.same({ 20 }, rt:Flights())
		assert.is_true(rt:MarkEvent(VB.FLY, 20))
		assert.are.equal("s2", cur(rt))
		local rt2 = new({ { "m", { 1, 10 }, { step("s1", nil, fp(10)), step("s2", nil, acc(B)) } } })
		assert.is_true(rt2:MarkEvent(VB.FP, 10))
		assert.are.equal("s2", cur(rt2))
	end)

	it(
		"a flight point the client calls discovered is no known point (counter case: the flight map showed it)",
		function()
			local steps = { step("s1", nil, fp(10)), step("s2", nil, acc(B)) }
			local function world(w)
				w.api.FlightKnown = function()
					return true -- Forever reports every node as discovered
				end
			end
			local rt = new({ { "m", { 1, 10 }, steps } }, { world = world })
			assert.are.equal("s1", cur(rt))
			local rt2 = new({ { "m", { 1, 10 }, steps } }, { world = world, saved = { flights = { [10] = true } } })
			assert.are.equal("s2", cur(rt2))
		end
	)

	it("an open death skip beside the step holds the arrival like a hearthstone (counter case: done)", function()
		local net = {
			net = {
				step("t1", nil, goto2(1429, 0, 0, 40), travel2(1430)),
				step("t2", nil, goto2(1430, 100, 100)),
			},
		}
		local function run(saved)
			return new({
				{
					"m",
					{ 18, 22 },
					{
						-- die here, where the character stands: the graveyard is the route's way on
						step("s1", { till = "" }, goto2(1429, 310, 310), { VB.DEATHSKIP, SRC, 0 }),
						step("s2", nil, goto2(1430, 200, 200), acc(A)),
					},
				},
			}, {
				net = net,
				maps = { [1429] = 0, [1430] = 1 },
				saved = saved,
				world = function(w)
					w.level, w.pos = 20, { 300, 300, 0 }
				end,
			})
		end
		local rt = run({ anchor = "m/s1" })
		assert.are.equal("s2", cur(rt))
		assert.are.equal("s1", companions(rt))
		local rt2 = run({ anchor = "m/s1", marks = { ["m/s1"] = "c" } })
		assert.are.equal("_anreise", rt2:Current().key)
	end)

	it("a death skip on another continent is no way there (counter case: on its continent)", function()
		local net = {
			net = {
				step("t1", nil, goto2(1429, 0, 0, 40), travel2(1430)),
				step("t2", nil, goto2(1430, 100, 100)),
			},
		}
		local function run(pos)
			return new({
				{
					"m",
					{ 18, 22 },
					{
						step("s1", { till = "" }, goto2(1430, 150, 150), { VB.DEATHSKIP, SRC, 0 }),
						step("s2", nil, goto2(1430, 200, 200), acc(A)),
					},
				},
			}, {
				net = net,
				maps = { [1429] = 0, [1430] = 1 },
				saved = { anchor = "m/s1" },
				world = function(w)
					w.level, w.pos = 20, pos
				end,
			})
		end
		assert.are.equal("_anreise", run({ 300, 300, 0 }):Current().key) -- on the other continent: the way there
		assert.are.equal("s2", cur(run({ 5000, 5000, 1 })))
	end)

	it("a companion whose end went to a later step stays after a reload (counter case: that step done)", function()
		local mods = {
			{
				"m",
				{ 1, 10 },
				{
					step("s1", { till = "s2" }, comp(A)),
					step("s2", { when = { done(F) } }, acc(C)),
					step("s3", nil, acc(B)),
					step("s4", nil, acc(D)),
				},
			},
		}
		local function world(w)
			w.log[A] = {}
		end
		local rt, _, saved = new(mods, { saved = { open = { ["m/s1"] = true } }, world = world })
		assert.are.equal("s3", cur(rt))
		assert.are.equal("s1", companions(rt))
		local again = new(mods, { saved = saved, world = world }) -- /reload: the same saved table, a new runtime
		assert.are.equal("s3", cur(again))
		assert.are.equal("s1", companions(again))
		local done3 = new(mods, {
			saved = saved,
			world = function(w)
				w.log[A], w.log[B] = {}, {}
			end,
		})
		assert.are.equal("", companions(done3))
	end)

	it("rule E1: a quest the route splits by class is no class quest (counter case: one class only)", function()
		local q = { [A] = { 10, 500 } }
		local steps = { step("s1", { c = { 7 } }, acc(A)), step("s2", nil, acc(B)) }
		local function run(net)
			return new({ { "m", { 14, 22 }, steps } }, {
				quests = q,
				net = net,
				world = function(w)
					w.level = 20
				end,
			})
		end
		-- the other classes take A in their own step: the shaman's step is a split, A is grey for him too
		local rt = run({ other = { step("o1", { c = { 1, 2, 3, 4, 5, 8, 9, 11 } }, acc(A)) } })
		assert.are.equal("s2", cur(rt))
		local rt2 = run({ other = { step("o1", nil, acc(B)) } })
		assert.are.equal("s1", cur(rt2))
	end)

	it("a zone condition holds while the client names no map (counter case: another map)", function()
		local steps = { step("s1", { when = { zone(1411) } }, acc(A)), step("s2", nil, acc(B)) }
		local rt = new({ { "m", { 1, 10 }, steps } }, {
			world = function(w)
				w.map = nil
			end,
		})
		assert.are.equal("s1", cur(rt))
		local rt2 = new({ { "m", { 1, 10 }, steps } })
		assert.are.equal("s2", cur(rt2))
	end)

	it("the quest automation hands in a turn-in the step does not wait for (counter case: it stays open)", function()
		local rt = new({
			{ "m", { 1, 10 }, { step("s1", nil, acc(A), tin(F, true)), step("s2", nil, acc(B)) } },
		}, {
			world = function(w)
				w.log[F] = { complete = true }
			end,
		})
		local dq = rt:DialogQuests(2)
		assert.is_true(dq.turnin[F])
		assert.are.equal("s1", cur(rt)) -- A is not taken yet; the turn-in of F does not hold the step
	end)

	it("phases of version 1: 4, 4 to 6 and 6 hold, 1 to 3 falls away", function()
		local steps = {
			step("s1", { when = { phase(1, 3) } }, acc(A)),
			step("s2", { when = { phase(6, 6) } }, acc(B)),
			step("s3", { when = { phase(4, 6) } }, acc(C)),
		}
		local rt = new({ { "m", { 1, 10 }, steps } })
		assert.are.equal("away", rt:State(1))
		assert.are.equal("open", rt:State(2))
		assert.are.equal("open", rt:State(3))
	end)
end)

-- Rule F9 (Discord 23.12.2026, Undead Paladin 34 in Stranglethorn: h-v1-08-1434 s127 led to the turn-in of 192 at
-- 0/10, its objective steps lay behind and never came again). The route stays where it stands; a turn-in of the
-- current step for a quest in the log that is not complete brings back the steps before it with an objective of that
-- quest still open, as companions, whatever their module and until= say. Each case fails on the code before the rule.
describe("Runtime2 goal steps beside an open turn-in (rule F9)", function()
	local function ids(rt)
		local out = {}
		for _, k in ipairs(rt:Companions(true)) do
			out[#out + 1] = rt.steps[k].key
		end
		return table.concat(out, ",")
	end
	local function lead(rt)
		local c = rt:Current()
		return c.lead and c.lead.key
	end
	-- m1: the hunt of A (a companion until s2 and a round trip), a flight point, an accept; m2: the turn-in of A
	local function mods()
		return {
			{
				"m1",
				{ 1, 10 },
				{
					step("s1", { till = "s2" }, go(10, 10), comp(A), comp(B)),
					step("s2", nil, acc(C)),
					step("s3", { loop = true }, go(20, 20), comp(A)),
					step("s4", nil, go(30, 30), fp(5)),
					step("s5", nil, acc(D)),
				},
			},
			{ "m2", { 10, 12 }, { step("t1", nil, go(40, 40), tin(A), acc(E)), step("t2", nil, acc(F)) } },
		}
	end
	local function at(opts)
		opts = opts or {}
		local saved = opts.saved or {}
		saved.anchor = saved.anchor or "m2/t1"
		return new(mods(), {
			saved = saved,
			world = function(w)
				w.log[A], w.log[C], w.log[D] = {}, {}, {}
				if opts.world then
					opts.world(w)
				end
			end,
		})
	end

	it("brings back the open objective steps of A from the module before, not the steps in between", function()
		-- s1 ended long ago (its until= target is passed): the quest, not until=, decides
		local rt = at({ saved = { open = { ["m1/s1"] = false } } })
		assert.are.equal("t1", cur(rt))
		assert.are.equal("m1/s1,m1/s3", ids(rt))
		assert.are.equal("m1/s3", lead(rt)) -- the round trip the route stops at before the step beside another
		assert.are.equal(rt.index["m2/t1"], rt.cur) -- the route stays at the turn-in
	end)

	it("counter case: A complete, handed in or abandoned brings back nothing", function()
		local rt, w = at()
		w.log[A] = { complete = true }
		rt:Evaluate()
		assert.are.equal("t1", cur(rt))
		assert.are.equal("", ids(rt))
		assert.is_nil(rt:Current().lead)
		w.log[A] = nil -- abandoned: the turn-in falls away, the accept of E holds the step
		rt:Evaluate()
		assert.are.equal("t1", cur(rt))
		assert.are.equal("", ids(rt))
	end)

	it("a step the player skipped or checked does not come back; a kept quest (case 11) brings back nothing", function()
		local rt = at({ saved = { marks = { ["m1/s3"] = "s" } } })
		assert.are.equal("m1/s1", ids(rt))
		assert.are.equal("m1/s1", lead(rt)) -- no step the route stops at: the companion with a place
		local rt2 = at({ saved = { marks = { ["m1/s1"] = "c", ["m1/s3"] = "s" } } })
		assert.are.equal("", ids(rt2))
		assert.is_nil(rt2:Current().lead)
		local rt3 = at({ saved = { kept = { [A] = true } } })
		assert.are.equal("", ids(rt3))
	end)

	it("an objective step whose part of A is done stays behind (counter case: it is open)", function()
		local rt, w = at()
		w.log[A] = { [1] = true } -- the objective of s3 and s1 counts by its number
		rt.steps[rt.index["m1/s3"]].els[2].obj = 1
		rt.steps[rt.index["m1/s1"]].els[2].obj = 2
		assert.are.equal("m1/s1", ids(rt))
	end)

	it(
		"companions name objectives and items only of quests in the log (counter case: the one in the log stays)",
		function()
			local rt = new({
				{
					"m",
					{ 1, 10 },
					{
						step("s0", nil, acc(B)),
						step("s1", { till = "s3" }, comp(A), comp(B), { 4, 800001, 5, SRC, 0, quest = B }),
						step("s2", nil, acc(C)),
						step("s3", nil, acc(D)),
					},
				},
			}, {
				saved = { marks = { ["m/s0"] = "s" } }, -- the player skipped B
				world = function(w)
					w.log[A] = {}
				end,
			})
			assert.are.equal("s2", cur(rt))
			local c = rt:Current().companions[1]
			assert.are.equal("s1", c.id)
			assert.are.equal(1, #c.shown) -- B is not in the log: its objective and its item go
			assert.are.equal(A, c.shown[1][2])
			assert.are.equal(3, #c.step)
		end
	)
end)

-- The same rule over the real Horde route of version 1, Undead Paladin (5/2), in the state of the report: every quest
-- the route hands in before the anchor is handed in, except the quests of the reporter's log; 187 and 195 handed in.
describe("Runtime2 rule F9 over the Horde route (Discord 23.12.2026)", function()
	local LOG = {
		188,
		189,
		192,
		196,
		201,
		213,
		338,
		339,
		570,
		575,
		577,
		582,
		600,
		605,
		629,
		642,
		742,
		1106,
		1115,
		1180,
		1184,
		1436,
		5762,
		5763,
		6382,
		79235,
		92519,
		97003,
		97985,
	}
	local ns
	local function real(anchor, opts)
		opts = opts or {}
		if not ns then
			wow.reset({})
			ns = wow.loadFiles({
				"Braindead4Ever/Routes/Routes.lua",
				"Braindead4Ever/Routes/XP.lua",
				"Braindead4Ever/Routes/Runtime2.lua",
				"Braindead4Ever/Routes/Data_Horde.lua",
			})
		end
		local R = ns.Routes
		local data = R.Load("Horde")
		local w = newWorld()
		w.level = opts.level or 34
		for _, q in ipairs(LOG) do
			w.log[q] = {}
		end
		local saved = { anchor = anchor, marks = opts.marks }
		local rt = ns.Runtime2.New(R.Steps("Horde", "speed", 5, 2), data.quests, w.api, saved, {
			race = 5,
			class = 2,
			modules = data.modules,
			all = data.modules,
			maps = data.maps,
		})
		local stop = assert(rt.index[anchor], anchor)
		for q, k in pairs(rt.firstTurnin) do
			if k < stop and not w.log[q] then
				w.flagged[q] = true
			end
		end
		w.flagged[187], w.flagged[195] = true, true
		if opts.world then
			opts.world(w)
		end
		rt:Recheck() -- login: the entry rule is checked again, the route only moves forward
		rt:Evaluate()
		return rt, w
	end
	local function keys(rt)
		local out = {}
		for _, k in ipairs(rt:Companions(true)) do
			out[#out + 1] = rt.steps[k].key
		end
		return table.concat(out, ",")
	end
	local function parts(info)
		local out = {}
		for _, el in ipairs(info.shown) do
			if el[1] == 2 or el[1] == 3 then
				out[#out + 1] = (el[1] == 2 and "complete " or "turnin ") .. el[2] .. (el.obj and ("." .. el.obj) or "")
			end
		end
		return table.concat(out, ", ")
	end
	local M = "h-v1-08-1434/"

	it("the report: at s127 with 192 at 0/10 the hunts of 192 come back beside it, the arrow leads to s116", function()
		local rt = real(M .. "s127")
		local c = rt:Current()
		assert.are.equal(M .. "s127", c.key)
		assert.are.equal("turnin 192", parts(c))
		assert.are.equal(M .. "s104," .. M .. "s116", keys(rt)) -- s104 too: its objective of 192 is open
		assert.are.equal(M .. "s116", c.lead.key)
		assert.are.equal("complete 570.1, complete 192.1", parts(c.lead))
	end)

	it("an earlier module: at h-v1-09-1435/s48 with 570 not done the hunts of 570 in 08-1434 come back", function()
		local rt = real("h-v1-09-1435/s48", {
			level = 38,
			world = function(w)
				w.log[192], w.flagged[192] = nil, true
			end,
		})
		local c = rt:Current()
		assert.are.equal("h-v1-09-1435/s48", c.key)
		assert.are.equal("turnin 570", parts(c))
		assert.are.equal(M .. "s104," .. M .. "s113," .. M .. "s116," .. M .. "s117", keys(rt))
		assert.are.equal(M .. "s116", c.lead.key)
		for _, x in ipairs(c.companions) do
			if x.key == M .. "s104" then
				assert.are.equal("complete 570.1, complete 570.2", parts(x)) -- 192 is handed in: its part goes
			end
		end
	end)

	it("good case: 192 complete brings back nothing, s127 stays as before", function()
		local rt = real(M .. "s127", {
			world = function(w)
				w.log[192] = { complete = true }
			end,
		})
		local c = rt:Current()
		assert.are.equal(M .. "s127", c.key)
		assert.are.equal("", keys(rt))
		assert.is_nil(c.lead)
	end)

	it("s116 skipped by the player does not come back; s104 with its open part of 192 does", function()
		local rt = real(M .. "s127", { marks = { [M .. "s116"] = "s" } })
		assert.are.equal(M .. "s104", keys(rt))
		assert.are.equal(M .. "s104", rt:Current().lead.key)
	end)

	it("570 not in the log: the companion s104 names only the objective of 192", function()
		local rt = real(M .. "s127", {
			world = function(w)
				w.log[570] = nil
			end,
		})
		local c = rt:Current()
		assert.are.equal(M .. "s104," .. M .. "s116", keys(rt))
		assert.are.equal("complete 192.1", parts(c.companions[1]))
		assert.are.equal("complete 192.1", parts(c.companions[2]))
	end)
end)

-- Rule F9, review B1 (23.12.2026): `collect X for=q` brings a step back only when X is an item objective of q at
-- Blizzard; ammunition, water and runes the route ties to a nearby quest are marked `supply` by the compiler and stay
-- behind. A character in the state of each counterexample: only q in the log and open, the bags as given, the anchor
-- at the turn-in. Each case fails on the code and on the data before the correction.
describe("Runtime2 rule F9: supplies stay behind (review B1)", function()
	local ns
	local function real(race, class, anchor, q, opts)
		opts = opts or {}
		if not ns then
			wow.reset({})
			ns = wow.loadFiles({
				"Braindead4Ever/Routes/Routes.lua",
				"Braindead4Ever/Routes/XP.lua",
				"Braindead4Ever/Routes/Runtime2.lua",
				"Braindead4Ever/Routes/Data_Horde.lua",
			})
		end
		local R = ns.Routes
		local data = R.Load("Horde")
		local w = newWorld()
		w.level, w.map, w.items = opts.level, opts.map, opts.items or {}
		w.log[q] = {}
		local rt = ns.Runtime2.New(R.Steps("Horde", "speed", race, class), data.quests, w.api, { anchor = anchor }, {
			race = race,
			class = class,
			modules = data.modules,
			all = data.modules,
			maps = data.maps,
		})
		rt:Evaluate()
		return rt
	end
	local function keys(rt)
		local out = {}
		for _, k in ipairs(rt:Companions(true)) do
			out[#out + 1] = rt.steps[k].key
		end
		return table.concat(out, ",")
	end
	local M = "h-v1-08-1434/"

	it("Orc Hunter at s49 with 700 arrows and 190 open: the arrow leads to the panthers (s40), not to s35", function()
		local rt = real(2, 3, M .. "s49", 190, { level = 32, map = 1434, items = { [3030] = 700 } })
		local c = rt:Current()
		assert.are.equal(M .. "s49", c.key)
		assert.are.equal(M .. "s40", keys(rt)) -- s35 buys 1800 arrows "for" 190, whose objective is creature 683
		assert.are.equal(M .. "s40", c.lead.key)
	end)

	it("Orc Hunter at 19-1446/s90 with 300 arrows and 10 open: the arrow leads to s81, not to s69", function()
		local rt = real(2, 3, "h-v1-19-1446/s90", 10, { level = 46, map = 1446, items = { [11285] = 300 } })
		local c = rt:Current()
		assert.are.equal("h-v1-19-1446/s90", c.key)
		assert.are.equal("h-v1-19-1446/s81", keys(rt)) -- the objective of 10 is item 8593, not the arrows of s69
		assert.are.equal("h-v1-19-1446/s81", c.lead.key)
	end)

	it("Undead Priest at s06-1420/s13 without water and 383 open: no water step comes back", function()
		local rt = real(5, 5, "h-v1-s06-1420/s13", 383, { level = 5, map = 1420 })
		local c = rt:Current()
		assert.are.equal("h-v1-s06-1420/s13", c.key)
		assert.are.equal("", keys(rt)) -- s05-1420 s11, s30, s31 buy water "for" 383, whose objective is item 2885
		assert.is_nil(c.lead)
		assert.is_nil(rt:Services().vendor) -- nor does the merchant automation act for them
	end)

	it("good case: Orc Warrior at s49 without arrows and 190 open, the arrow leads to s40", function()
		local rt = real(2, 1, M .. "s49", 190, { level = 32, map = 1434 })
		local c = rt:Current()
		assert.are.equal(M .. "s40", keys(rt))
		assert.are.equal(M .. "s40", c.lead.key)
	end)

	it("the compiler marks the arrows of s35 as a supply of 190 and keeps an item objective a goal", function()
		local function collect(rt, key, item)
			local s = rt.steps[assert(rt.index[key], key)]
			for _, el in ipairs(s.els) do
				if el[1] == ns.Routes.VERB.COLLECT and el[2] == item then
					return s, el
				end
			end
		end
		local hunter = real(2, 3, M .. "s49", 190, { level = 32, map = 1434 })
		local s, el = collect(hunter, M .. "s35", 3030)
		assert.is_true(el.supply)
		assert.is_nil(hunter:GoalQuest(s, el))
		local warrior = real(2, 1, M .. "s49", 190, { level = 32, map = 1434 })
		s, el = collect(warrior, M .. "s42", 3357) -- the warrior's self-found step: item 3357, objective of 1712
		assert.is_nil(el.supply)
		assert.are.equal(1712, warrior:GoalQuest(s, el))
	end)
end)

-- The quest number of a collect (owner 26.12.2026): the item
-- stays until the quest is done; it falls away once the quest is handed in, dropped at entry, or every accept of it
-- on the character's route lies behind without the quest taken. One case per state.
describe("Runtime2 collect with a quest number", function()
	local function collect(item, n, q)
		return { 4, item, n, SRC, 0, quest = q }
	end
	local function away(rt, i)
		return rt:Away(rt.steps[i].els[1], rt.steps[i])
	end

	it("in the log: the item stays", function()
		local rt = new({
			{
				"m",
				{ 1, 10 },
				{ step("s1", nil, acc(A)), step("s2", nil, collect(800001, 1, A)), step("s3", nil, tin(A)) },
			},
		}, {
			world = function(w)
				w.log[A] = {}
			end,
		})
		assert.is_false(away(rt, 2))
	end)

	it("handed in: the item falls away", function()
		local rt = new({
			{
				"m",
				{ 1, 10 },
				{ step("s1", nil, collect(800001, 1, A)), step("s2", nil, acc(A)), step("s3", nil, acc(B)) },
			},
		}, {
			world = function(w)
				w.flagged[A] = true
			end,
		})
		assert.is_true(away(rt, 1))
	end)

	it("dropped at entry: the item falls away, the same item without the drop stays", function()
		local mods = {
			{
				"m",
				{ 1, 10 },
				{ step("s1", nil, collect(800001, 1, A)), step("s2", nil, acc(A)), step("s3", nil, acc(B)) },
			},
		}
		local rt = new(mods)
		assert.is_false(away(rt, 1))
		rt.saved.dropped[A] = true -- set by RT:EntryDrop when the character enters past a quest it cannot take
		assert.is_true(away(rt, 1))
	end)

	it("every accept on the route passed without the quest: the item falls away", function()
		local rt = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", nil, acc(A)),
					step("s2", nil, acc(B)),
					step("s3", nil, collect(800001, 1, A)),
					step("s4", nil, acc(C)),
				},
			},
		})
		assert.is_true(away(rt, 3))
	end)

	it("an accept still ahead: the item stays", function()
		local rt = new({
			{
				"m",
				{ 1, 10 },
				{ step("s1", nil, collect(800001, 15, A)), step("s2", nil, acc(A)), step("s3", nil, tin(A)) },
			},
		})
		assert.is_false(away(rt, 1))
		assert.are.equal("s1", cur(rt))
	end)

	it("locked by a predecessor the character passed: the item falls away until the predecessor is done", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", nil, tin(D)),
					step("s2", nil, collect(800001, 1, A)),
					step("s3", nil, acc(A)),
					step("s4", nil, acc(B)),
				},
			},
		}, { quests = { [A] = { 5, 100, { { D } } } } })
		assert.is_true(away(rt, 2))
		w.flagged[D] = true
		assert.is_false(away(rt, 2))
	end)

	-- Fault of 26.12.2026 (Druidenwasser, Mulgore s32): another class accepts the quest, this character never does.
	-- Before the fix the item fell away although the quest is not done.
	it("fault: a quest another class accepts and this character never: the item stays", function()
		local otherClass = acc(A)
		otherClass.c = { 11 }
		local rt = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", nil, acc(C), otherClass),
					step("s2", nil, collect(800001, 1, A)),
					step("s3", nil, acc(B)),
				},
			},
		}, {
			world = function(w)
				w.flagged[C] = true
			end,
		})
		assert.is_nil(rt.collectOnly[A])
		assert.is_false(away(rt, 2))
		assert.are.equal("s2", cur(rt))
	end)

	it("counterpart: the same quest handed in by the character's group: the item falls away", function()
		local otherClass = acc(A)
		otherClass.c = { 11 }
		local rt = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", nil, acc(C), otherClass),
					step("s2", nil, collect(800001, 1, A)),
					step("s3", nil, acc(B)),
				},
			},
		}, {
			world = function(w)
				w.flagged[A] = true
				w.flagged[C] = true
			end,
		})
		assert.is_true(away(rt, 2))
		assert.are.equal("s3", cur(rt))
	end)
end)

-- Owner 26.12.2026: an objective or start item of the quest falls away once the quest is handed in, every other item
-- (a purchase, `supply` from the compiler) stays until it is collected (Blizzard objective).
describe("Runtime2 collect: objective falls away after the hand-in, a purchase stays", function()
	local function collect(item, n, q, supply)
		return { 4, item, n, SRC, 0, quest = q, supply = supply or nil }
	end
	local function away(rt, i)
		return rt:Away(rt.steps[i].els[1], rt.steps[i])
	end
	local function mods(first)
		return {
			{
				"m",
				{ 1, 10 },
				{ step("s1", nil, acc(A)), step("s2", nil, tin(A)), step("s3", nil, first), step("s4", nil, acc(B)) },
			},
		}
	end

	it("purchase after the hand-in: it stays and its step is current", function()
		local rt = new(mods(collect(800001, 1, A, true)), {
			world = function(w)
				w.flagged[A] = true
			end,
		})
		assert.is_nil(away(rt, 3))
		assert.is_false(rt:Done(rt.steps[3], rt.steps[3].els[1]))
		assert.are.equal("s3", cur(rt))
	end)

	it("purchase after the hand-in is done once the bags hold it", function()
		local rt = new(mods(collect(800001, 1, A, true)), {
			world = function(w)
				w.flagged[A] = true
				w.items[800001] = 1
			end,
		})
		assert.is_true(rt:Done(rt.steps[3], rt.steps[3].els[1]))
		assert.are.equal("s4", cur(rt))
	end)

	it("counterpart: the same item as an objective after the hand-in falls away", function()
		local rt = new(mods(collect(800001, 1, A)), {
			world = function(w)
				w.flagged[A] = true
			end,
		})
		assert.is_true(away(rt, 3))
		assert.are.equal("s4", cur(rt))
	end)

	it("purchase with the quest in the log: it stays", function()
		local rt = new(mods(collect(800001, 1, A, true)), {
			world = function(w)
				w.log[A] = {}
			end,
		})
		assert.is_nil(away(rt, 3))
	end)

	it("purchase for a quest dropped at entry: it stays", function()
		local rt = new(mods(collect(800001, 1, A, true)))
		rt.saved.dropped[A] = true
		assert.is_nil(away(rt, 3))
	end)

	it("purchase for a quest whose every accept the character passed: it stays", function()
		local rt = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", nil, acc(A)),
					step("s2", nil, acc(B)),
					step("s3", nil, collect(800001, 1, A, true)),
					step("s4", nil, acc(C)),
				},
			},
		})
		assert.is_nil(away(rt, 3))
		local plain = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", nil, acc(A)),
					step("s2", nil, acc(B)),
					step("s3", nil, collect(800001, 1, A)),
					step("s4", nil, acc(C)),
				},
			},
		})
		assert.is_true(away(plain, 3))
	end)

	-- Druid pendants (h-v1-05-1424 s183): the halves are no objective of 30 at Blizzard (the combined pendant is); they
	-- are consumed in the step, which must end once the quest is complete
	it("supply consumed in its step: done once the quest in the log is complete", function()
		local rt = new(mods(collect(800001, 1, A, true)), {
			world = function(w)
				w.log[A] = { complete = true }
			end,
		})
		assert.is_true(rt:Done(rt.steps[3], rt.steps[3].els[1]))
	end)

	it("start item after the hand-in falls away with its accept, also when it is a supply", function()
		local rt = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", nil, collect(800001, 1, A, true), acc(A)),
					step("s2", nil, tin(A)),
					step("s3", nil, acc(B)),
				},
			},
		}, {
			world = function(w)
				w.flagged[A] = true
			end,
		})
		assert.is_true(away(rt, 1))
		assert.are.equal("s3", cur(rt))
	end)
end)

-- Owner 27.12.2026 (TM-1227), finding B2 of the review: on the route data, at Donova Snowden (h-v1-29-2482 s95,
-- quests 5121, 5123 and 4842) the arrival ended the step though the three
-- quests were complete, and s96 (`accept 5128` when 5123 is handed in) was lost. A complete nowait turn-in now holds
-- the step; the fault case is the behavior before (the step does not wait), which these cases catch.
describe("Runtime2 nowait turn-ins on the route data (TM-1227)", function()
	local ns
	local M = "h-v1-29-2482/"
	local function real(complete)
		if not ns then
			wow.reset({})
			ns = wow.loadFiles({
				"Braindead4Ever/Routes/Routes.lua",
				"Braindead4Ever/Routes/XP.lua",
				"Braindead4Ever/Routes/Runtime2.lua",
				"Braindead4Ever/Routes/Data_Horde.lua",
			})
		end
		local R = ns.Routes
		local data = R.Load("Horde")
		local w = newWorld()
		w.level, w.map = 55, 1452
		w.pos = { -2536.8, 6395.6, data.maps[1452] }
		for _, q in ipairs({ 5121, 5123, 4842 }) do
			w.log[q] = { complete = complete }
		end
		local rt = ns.Runtime2.New(R.Steps("Horde", "speed", 5, 1), data.quests, w.api, { anchor = M .. "s95" }, {
			race = 5,
			class = 1,
			modules = data.modules,
			all = data.modules,
			maps = data.maps,
		})
		local stop = assert(rt.index[M .. "s95"])
		for q, k in pairs(rt.firstTurnin) do
			if k < stop and not w.log[q] then
				w.flagged[q] = true
			end
		end
		rt:Recheck()
		rt:Evaluate()
		return rt, w
	end

	it("at Donova with the three quests complete the step waits for the turn-ins, then s96 comes", function()
		local rt, w = real(true)
		assert.are.equal(M .. "s95", rt:Current().key)
		local want = rt:DialogQuests(1).turnin
		assert.is_true(want[5121] and want[5123] and want[4842])
		for _, q in ipairs({ 5121, 5123, 4842 }) do
			w.log[q], w.flagged[q] = nil, true
		end
		rt:Evaluate()
		assert.are.equal(M .. "s96", rt:Current().key)
	end)

	it("good case: with the quests in the log not complete the arrival ends the step", function()
		local rt = real(false)
		local key = rt:Current().key
		assert.are_not.equal(M .. "s95", key)
		assert.are_not.equal("_anreise", key)
		-- s95g, the abandon of 5121 when it is not complete
	end)
end)

-- Owner 27.12.2026: the steps of a hearthstone pair (`pair=<id>`) are one choice. While none is done, the hearthstone
-- step shows when the hearthstone is ready, else the other one; when the cooldown runs out the window changes to the
-- hearthstone step. Once one is done, checked or skipped the pair is over and the other side never comes. Each case
-- has its fault case: the same route without `pair` leaves the player without a step of the pair.
describe("Runtime2 hearthstone pairs", function()
	local VERB = { HS = 7, FP = 9 } -- Routes.VERB
	local function ns_verb(name)
		return VERB[name]
	end
	local function ready()
		return { 11, 1, 6948, 5, 0, neg = true }
	end
	local function cool()
		return { 11, 1, 6948, 5, 0 }
	end
	local function hs()
		return { 7, SRC, 0 }
	end
	local function area(id)
		return { 32, id, SRC, 0 }
	end
	local function world(cd)
		return function(w)
			w.cd = cd
			w.log[A], w.log[B] = {}, {}
			w.api.Cooldown = function(what, id)
				return (what == 1 and id == 6948) and w.cd or 0
			end
			w.api.InArea = function(a)
				return w.area == a
			end
		end
	end
	-- the steps of the pair the window shows: the current step and its companions
	local function shown(rt, ids)
		local want, out = {}, {}
		for _, id in ipairs(ids) do
			want[id] = true
		end
		local c = rt:Current()
		if c and want[c.id] then
			out[#out + 1] = c.id
		end
		for _, x in ipairs(c and c.companions or {}) do
			if want[x.id] then
				out[#out + 1] = x.id
			end
		end
		table.sort(out)
		return table.concat(out, ",")
	end
	local P = { "s2", "s3" }

	-- companions (h-v1-19-1446 s110/s111): s2 casts, s3 walks to the area
	local function companionPair(pair)
		local p = pair and "s2" or nil
		return {
			{
				"m",
				{ 1, 10 },
				{
					step("s1", nil, comp(A, 1)),
					step("s2", { till = "s5", pair = p, when = { ready() } }, hs()),
					step("s3", { till = "s5", pair = p, when = { cool() } }, area(976)),
					step("s4", nil, comp(B, 1)),
					step("s5", nil, acc(C)),
				},
			},
		}
	end

	it("companions: the cooldown runs out while the other step shows, the hearthstone step comes", function()
		local rt, w = new(companionPair(true), { world = world(1500) })
		w.log[A] = { [1] = true }
		rt:Evaluate()
		assert.are.equal("s3", shown(rt, P))
		w.cd = 0
		rt:Evaluate()
		assert.are.equal("s2", shown(rt, P))
		assert.is_true(rt:MarkEvent(ns_verb("HS")))
		w.cd = 3599
		rt:Evaluate()
		assert.are.equal("", shown(rt, P)) -- cast: the pair is over, s3 does not come back on the new cooldown
		assert.are.equal("s4", cur(rt))
	end)

	it("fault: companions without pair leave the player without a step of the pair", function()
		local rt, w = new(companionPair(false), { world = world(1500) })
		w.log[A] = { [1] = true }
		rt:Evaluate()
		assert.are.equal("s3", shown(rt, P))
		w.cd = 0
		rt:Evaluate()
		assert.are.equal("", shown(rt, P))
	end)

	it("companions: ready where the route comes, cast, the other step never comes", function()
		local rt, w = new(companionPair(true), { world = world(0) })
		w.log[A] = { [1] = true }
		rt:Evaluate()
		assert.are.equal("s2", shown(rt, P))
		assert.is_true(rt:MarkEvent(ns_verb("HS")))
		w.cd = 3599
		rt:Evaluate()
		assert.are.equal("", shown(rt, P))
	end)

	it("companions: the cooldown starts while the hearthstone step shows, the pair counts as cast", function()
		local rt, w = new(companionPair(true), { world = world(0) })
		w.log[A] = { [1] = true }
		rt:Evaluate()
		assert.are.equal("s2", shown(rt, P))
		w.cd = 3599 -- no cast event reached the step (the cooldown came first)
		rt:Evaluate()
		assert.are.equal("", shown(rt, P))
		w.cd = 0
		rt:Evaluate()
		assert.are.equal("", shown(rt, P)) -- over: the hearthstone step does not come again either
	end)

	it("companions: the other step done (area reached) ends the pair, the hearthstone step does not come", function()
		local rt, w = new(companionPair(true), { world = world(1500) })
		w.log[A] = { [1] = true }
		rt:Evaluate()
		w.area = 976
		rt:Evaluate()
		w.cd, w.area = 0, nil
		rt:Evaluate()
		assert.are.equal("", shown(rt, P))
	end)

	it("companions: the other step skipped or checked ends the pair", function()
		for _, act in ipairs({ "Skip", "Check" }) do
			local rt, w = new(companionPair(true), { world = world(1500) })
			w.log[A] = { [1] = true }
			rt:Evaluate()
			assert.is_true(rt[act](rt, "m/s3"))
			w.cd = 0
			rt:Evaluate()
			assert.are.equal("", shown(rt, P), act)
		end
	end)

	-- main steps (h-v1-10-1445 s64/s65): the route holds at the step of the pair
	local function mainPair(pair)
		local p = pair and "s2" or nil
		return {
			{
				"m",
				{ 1, 10 },
				{
					step("s1", nil, comp(A, 1)),
					step("s2", { pair = p, when = { ready() } }, hs()),
					step("s3", { pair = p, when = { cool() } }, area(976)),
					step("s4", nil, acc(C)),
				},
			},
		}
	end

	it("main steps: the cooldown runs out at the other step, the route goes back to the hearthstone step", function()
		local rt, w = new(mainPair(true), { world = world(1500) })
		w.log[A] = { [1] = true }
		rt:Evaluate()
		assert.are.equal("s3", cur(rt))
		w.cd = 0
		rt:Evaluate()
		assert.are.equal("s2", cur(rt))
		assert.is_true(rt:MarkEvent(ns_verb("HS")))
		w.cd = 3599
		rt:Evaluate()
		assert.are.equal("s4", cur(rt)) -- cast: s3 falls away although the cooldown runs again
	end)

	it("fault: main steps without pair pass both steps when the cooldown runs out", function()
		local rt, w = new(mainPair(false), { world = world(1500) })
		w.log[A] = { [1] = true }
		rt:Evaluate()
		assert.are.equal("s3", cur(rt))
		w.cd = 0
		rt:Evaluate()
		assert.are.equal("s4", cur(rt))
	end)

	-- a main hearthstone step and a companion beside the next step (h-v1-s13-1413 s188/s189)
	local function mixedPair(pair)
		local p = pair and "s2" or nil
		return {
			{
				"m",
				{ 1, 10 },
				{
					step("s1", nil, comp(A, 1)),
					step("s2", { pair = p, when = { ready() } }, hs()),
					step("s3", { till = "s4", pair = p, when = { cool() } }, area(976)),
					step("s4", nil, comp(B, 1)),
					step("s5", nil, acc(C)),
				},
			},
		}
	end

	it("mixed: the cooldown runs out beside the next step, the passed hearthstone step comes beside it", function()
		local rt, w = new(mixedPair(true), { world = world(1500) })
		w.log[A] = { [1] = true }
		rt:Evaluate()
		assert.are.equal("s4", cur(rt))
		assert.are.equal("s3", shown(rt, P))
		w.cd = 0
		rt:Evaluate()
		assert.are.equal("s2", shown(rt, P))
		w.log[B] = { [1] = true }
		rt:Evaluate()
		assert.are.equal("", shown(rt, P)) -- the pair's span ends with s4
	end)

	it("fault: mixed without pair loses both", function()
		local rt, w = new(mixedPair(false), { world = world(1500) })
		w.log[A] = { [1] = true }
		rt:Evaluate()
		w.cd = 0
		rt:Evaluate()
		assert.are.equal("", shown(rt, P))
	end)

	-- a side with two steps (h-v1-02-1413 s92 fly, s93 flight point, s94 hearthstone)
	it(
		"two steps on one side: the flight point decides the side, the hearthstone step stays, the flight never comes",
		function()
			local rt, w = new({
				{
					"m",
					{ 1, 10 },
					{
						step("s1", nil, comp(A, 1)),
						step("s2", { till = "s6", pair = "s2", when = { cool() } }, fp(55), area(976)),
						step("s3", { pair = "s2", when = { ready() } }, fp(55)),
						step("s4", { till = "s6", pair = "s2", when = { ready() } }, hs()),
						step("s5", nil, comp(B, 1)),
						step("s6", nil, acc(C)),
					},
				},
			}, { world = world(0) })
			w.log[A] = { [1] = true }
			rt:Evaluate()
			assert.are.equal("s3", cur(rt))
			assert.is_true(rt:MarkEvent(ns_verb("FP"), 55))
			rt:Evaluate()
			assert.are.equal("s5", cur(rt))
			assert.are.equal("s4", shown(rt, { "s2", "s3", "s4" }))
			w.cd = 1500
			rt:Evaluate()
			assert.are.equal("", shown(rt, { "s2", "s3", "s4" })) -- s2 stays away: the pair is decided
		end
	)

	it("two steps on one side: the flight map at the shown step does not decide the pair (review P1)", function()
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", nil, comp(A, 1)),
					step("s2", { till = "s6", pair = "s2", when = { cool() } }, fp(55), area(976)),
					step("s3", { pair = "s2", when = { ready() } }, fp(55)),
					step("s4", { till = "s6", pair = "s2", when = { ready() } }, hs()),
					step("s5", nil, comp(B, 1)),
					step("s6", nil, acc(C)),
				},
			},
		}, { world = world(1500) })
		w.log[A] = { [1] = true }
		rt:Evaluate()
		assert.are.equal("s2", shown(rt, { "s2", "s3", "s4" }))
		rt:SeeFlights({ [55] = true }) -- the map opens at s2: s3's flight point counts as known
		rt:Evaluate()
		assert.are.equal("s2", shown(rt, { "s2", "s3", "s4" }))
		w.cd = 0
		rt:Evaluate()
		assert.are.equal("s4", shown(rt, { "s2", "s3", "s4" }))
	end)

	-- the hearthstone ready, but bound somewhere else (review P2, h-v1-17-1444 s31/s32): the other step shows
	local function homePair(pair)
		local p = pair and "s2" or nil
		return {
			{
				"m",
				{ 1, 10 },
				{
					step("s1", nil, comp(A, 1)),
					step("s2", { till = "s5", pair = p, when = { ready(), { 13, 1099 } } }, hs()),
					step("s3", { till = "s5", pair = p, when = { cool() } }, area(1099)),
					step("s4", nil, comp(B, 1)),
					step("s5", nil, acc(C)),
				},
			},
		}
	end
	local function boundElsewhere(cd)
		local base = world(cd)
		return function(w)
			base(w)
			w.api.Home = function(a)
				return a == 976
			end
		end
	end

	it("stone ready but bound elsewhere: the other step shows, reaching its area ends the pair", function()
		local rt, w = new(homePair(true), { world = boundElsewhere(0) })
		w.log[A] = { [1] = true }
		rt:Evaluate()
		assert.are.equal("s3", shown(rt, P))
		w.area = 1099
		rt:Evaluate()
		w.area = nil
		rt:Evaluate()
		assert.are.equal("", shown(rt, P))
	end)

	it("stone bound here and ready: the hearthstone step shows as before", function()
		local rt, w = new(homePair(true), { world = world(0) })
		w.api.Home = function(a)
			return a == 1099
		end
		w.log[A] = { [1] = true }
		rt:Evaluate()
		assert.are.equal("s2", shown(rt, P))
	end)

	it("fault: bound elsewhere without pair shows neither step", function()
		local rt, w = new(homePair(false), { world = boundElsewhere(0) })
		w.log[A] = { [1] = true }
		rt:Evaluate()
		assert.are.equal("", shown(rt, P))
	end)

	it("a condition filtered to another class makes no pair: both steps show as before", function()
		local mage = { 11, 1, 6948, 5, 0, c = { 8 } }
		local rt, w = new({
			{
				"m",
				{ 1, 10 },
				{
					step("s1", nil, comp(A, 1)),
					step("s2", { till = "s4", pair = "s2", when = { ready() } }, hs()),
					step("s3", { till = "s4", pair = "s2", when = { mage } }, area(976)),
					step("s4", nil, comp(B, 1)),
					step("s5", nil, acc(C)),
				},
			},
		}, { world = world(0) })
		w.log[A] = { [1] = true }
		rt:Evaluate()
		assert.is_nil(next(rt.pairs))
		assert.are.equal("s2,s3", shown(rt, P))
	end)
end)

-- The 23 groups with both directions of the hearthstone condition on the route data (measured 27.12.2026), one
-- combination each that has both sides: where the route reaches the group with the hearthstone ready, on cooldown, and
-- on cooldown that then runs out, the window shows steps of one side and at least one. Conditions other than the
-- cooldown and the level hold here, so the walk reaches every group (the measurement's way). The 21 groups with
-- `pair` fail on the fault (runtime without pairs), the two without it (27-1448, 30-1451) reach the hearthstone step by
-- their own order.
describe("Runtime2 hearthstone pairs on the route data", function()
	local GROUPS = {
		{ "h-v1-02-1413", { s92 = "cool", s93 = "ready", s94 = "ready" } },
		{ "h-v1-08-1434", { s82 = "ready", s83 = "cool" } },
		{ "h-v1-09-1435", { s43 = "ready", s44 = "cool" } },
		{ "h-v1-10-1445", { s64 = "ready", s65 = "cool" } },
		{ "h-v1-10-1445", { s94 = "ready", s95 = "cool" } },
		{ "h-v1-15-1445", { s27 = "ready", s28 = "cool" } },
		{ "h-v1-15-1445", { s65 = "ready", s66 = "cool" } },
		{ "h-v1-17-1444", { s31 = "ready", s32 = "cool" } },
		{ "h-v1-17-1444", { s70 = "ready", s71 = "cool" } },
		{ "h-v1-19-1446", { s87 = "ready", s88 = "cool" } },
		{ "h-v1-19-1446", { s110 = "ready", s111 = "cool" } },
		{ "h-v1-20-1425", { s168 = "ready", s169 = "cool" } },
		{ "h-v1-27-1448", { s117 = "cool", s118 = "cool", s119 = "ready" } },
		{ "h-v1-29-2482", { s294 = "ready", s295 = "cool" } },
		{ "h-v1-30-1451", { s35 = "cool", s36 = "cool", s37 = "ready" } },
		{ "h-v1-s02-1411", { s256 = "ready", s257 = "cool" } },
		{ "h-v1-s06-1420", { s58 = "ready", s59 = "cool" } },
		{ "h-v1-s06-1420", { s119 = "ready", s120 = "cool" } },
		{ "h-v1-s06-1420", { s279 = "ready", s280 = "cool" } },
		{ "h-v1-s08-1412", { s210 = "ready", s211 = "cool" } },
		{ "h-v1-s12-1413", { s250 = "ready", s251 = "cool" } },
		{ "h-v1-s13-1413", { s188 = "ready", s189 = "cool" } },
		{ "h-v1-s13-1413", { s279 = "cool", s280 = "ready" } },
	}
	local COMBOS = {
		{ 2, 1 },
		{ 2, 3 },
		{ 2, 4 },
		{ 2, 7 },
		{ 2, 8 },
		{ 2, 9 },
		{ 5, 1 },
		{ 5, 2 },
		{ 5, 4 },
		{ 5, 5 },
		{ 5, 8 },
		{ 5, 9 },
		{ 6, 1 },
		{ 6, 3 },
		{ 6, 7 },
		{ 6, 11 },
		{ 8, 1 },
		{ 8, 3 },
		{ 8, 4 },
		{ 8, 5 },
		{ 8, 7 },
		{ 8, 8 },
		{ 8, 9 },
		{ 96, 1 },
		{ 96, 3 },
		{ 96, 4 },
		{ 96, 7 },
		{ 96, 11 },
	}
	local ns

	local function run(race, class, mod, sides, cd0, cd1)
		local R = ns.Routes
		local data = R.Load("Horde")
		local w = newWorld()
		w.level = data.modules[mod].levels[1]
		w.cd = cd0
		w.api.Cooldown = function(what, id)
			return (what == 1 and id == 6948) and w.cd or 0
		end
		local steps = R.Steps("Horde", "speed", race, class)
		local first
		for i, e in ipairs(steps) do
			if e.module == mod and sides[e.step.id] then
				first = first or i
			end
		end
		local saved = { anchor = mod .. "/" .. steps[first - 1].step.id }
		local rt = ns.Runtime2.New(steps, data.quests, w.api, saved, {
			race = race,
			class = class,
			modules = data.modules,
			all = data.modules,
			maps = data.maps,
		})
		local cond = rt.Cond
		rt.Cond = function(self, s, c)
			if c[1] == 11 or c[1] == 5 then
				return cond(self, s, c)
			end
			return true
		end
		rt:Recheck()
		rt:Evaluate()
		for _ = 1, 12 do
			local c = rt:Current()
			if not c or rt.cur >= first then
				break
			end
			rt:Check(c.key)
			rt:Evaluate()
		end
		local function seen()
			local out, c = {}, rt:Current()
			local function add(key)
				local id = key:match("^" .. mod:gsub("%-", "%%-") .. "/(.+)$")
				if id and sides[id] then
					out[#out + 1] = sides[id]
				end
			end
			if c then
				add(c.key)
				for _, x in ipairs(c.companions or {}) do
					add(x.key)
				end
			end
			return out
		end
		local a = seen()
		if cd1 then
			w.cd = cd1
			rt:Evaluate()
			return seen()
		end
		return a
	end

	local function oneSide(list, want)
		if #list == 0 then
			return false
		end
		for _, side in ipairs(list) do
			if side ~= (want or list[1]) then
				return false
			end
		end
		return true
	end

	it("every group shows one side where it is reached, and the hearthstone step once the cooldown runs out", function()
		wow.reset({})
		ns = wow.loadFiles({
			"Braindead4Ever/Routes/Routes.lua",
			"Braindead4Ever/Routes/XP.lua",
			"Braindead4Ever/Routes/Runtime2.lua",
			"Braindead4Ever/Routes/Data_Horde.lua",
		})
		local R = ns.Routes
		local tested = 0
		for _, g in ipairs(GROUPS) do
			local mod, sides = g[1], g[2]
			local combo
			for _, rc in ipairs(COMBOS) do
				local has = {}
				for _, e in ipairs(R.Steps("Horde", "speed", rc[1], rc[2])) do
					if e.module == mod and sides[e.step.id] then
						has[sides[e.step.id]] = true
					end
				end
				if has.ready and has.cool and not combo then
					combo = rc
				end
			end
			assert(combo, mod)
			local name = mod .. " " .. next(sides)
			assert.is_true(oneSide(run(combo[1], combo[2], mod, sides, 0), "ready"), name .. " ready")
			assert.is_true(oneSide(run(combo[1], combo[2], mod, sides, 1500), "cool"), name .. " cooldown")
			assert.is_true(oneSide(run(combo[1], combo[2], mod, sides, 1500, 0), "ready"), name .. " runs out")
			tested = tested + 1
		end
		assert.are.equal(23, tested)
	end)
end)

-- Report of 26.12.2026, point 5: the header showed "3/4976", the steps of the whole route.
describe("Runtime2 header counts per module", function()
	local function mods()
		return {
			{ "m1", { 1, 6 }, { step("s1", nil, acc(A)), step("s2", nil, acc(B)), step("s3", nil, acc(C)) } },
			{ "m2", { 6, 10 }, { step("s4", nil, acc(D)), step("s5", nil, acc(E)) } },
		}
	end

	it("gives the step's place among the steps of its module; index and total stay those of the route", function()
		local rt = new(mods())
		local first = rt:Info(2)
		assert.are.same({ 2, 3, 2, 5 }, { first.at, first.of, first.index, first.total })
		local second = rt:Info(4)
		assert.are.same({ 1, 2, 4, 5 }, { second.at, second.of, second.index, second.total })
		assert.are.same({ 2, 2 }, { rt:Info(5).at, rt:Info(5).of })
		assert.is_nil(rt:Info(6))
	end)

	it("counts the arrival as the current step of its module", function()
		local rt, w = new(mods())
		w.log[A], w.log[B], w.log[C] = {}, {}, {}
		rt:Evaluate()
		assert.are.equal("s4", cur(rt))
		local a = rt:ArrivalInfo({ view = {}, kind = "fly", goalMap = 1429 })
		assert.are.same({ 1, 2 }, { a.at, a.of })
	end)
end)
