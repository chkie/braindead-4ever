-- SPDX-License-Identifier: GPL-3.0-or-later
-- Routes/Runtime2.lua: the route runtime for format 2 (docs/ROUTE-RUNTIME.md §Format 2). Pure Lua with
-- made-up modules (quest IDs 900001 and up) and a fake world. Every building block has a good case and a
-- prepared fault that the rule must catch.
local wow = require("spec.helpers.wow")

local function load()
	wow.reset({})
	return wow.loadFiles({
		"Braindead4Ever/Routes/Routes.lua",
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
			return w.pos[1], w.pos[2], 0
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
		maps = { [1429] = 0 },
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
				w.level, w.flagged[C] = 12, true
			end,
		})
		-- C is handed in at c2 (planned 20 to 30, more than one level above 12): no move
		assert.are.equal("b1", cur(rt))
		local rt2 = new(mods(), {
			world = function(w)
				w.level, w.flagged[C] = 19, true
			end,
		})
		assert.are.equal("d1", cur(rt2)) -- c2 is done, so the route goes on after it
	end)

	it("fault: a saved anchor keeps its place", function()
		local rt = new(mods(), {
			saved = { anchor = "a/a1" },
			world = function(w)
				w.level = 21
			end,
		})
		assert.are.equal("a1", cur(rt))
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

	it("counts the merchant step done by arriving at it (h-v1-18-1434 s94)", function()
		local rt, w = new({
			{ "m", { 1, 10 }, { step("s94", nil, go(100, 100), vendor(), target(2848)), step("s95", nil, acc(A)) } },
		})
		assert.are.equal("s94", cur(rt))
		w.pos = { 100, 100 } -- at the merchant: the step is done before the merchant window opens
		rt:Evaluate()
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
