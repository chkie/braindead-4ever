-- SPDX-License-Identifier: GPL-3.0-or-later
-- Compiled route data (Braindead4Ever/Routes/Data_*.lua) and the composer (Routes/Routes.lua):
-- a route for every one of the 56 race and class combinations, in both modes, and a run
-- through the Elwynn Forest start route with quest-log bookkeeping.
local wow = require("spec.helpers.wow")

local FILES = {
	"Braindead4Ever/Routes/Routes.lua",
	"Braindead4Ever/Routes/Data_Alliance.lua",
	"Braindead4Ever/Routes/Data_Horde.lua",
}

-- 56 combinations from the client table CharBaseInfo (wowf 1.60.1.70707), brain chapter 14 §1.
-- Kept here on purpose, independent of the route data under test.
local COMBOS = {
	Alliance = {
		[1] = { 1, 2, 3, 4, 5, 8, 9 }, -- Human
		[3] = { 1, 2, 3, 4, 5, 7 }, -- Dwarf
		[7] = { 1, 4, 5, 8, 9 }, -- Gnome
		[4] = { 1, 3, 4, 5, 11 }, -- Night Elf
		[95] = { 1, 3, 4, 8, 11 }, -- Skyborne (High Order)
	},
	Horde = {
		[2] = { 1, 3, 4, 7, 8, 9 }, -- Orc
		[5] = { 1, 2, 4, 5, 8, 9 }, -- Undead
		[8] = { 1, 3, 4, 5, 7, 8, 9 }, -- Troll
		[6] = { 1, 3, 7, 11 }, -- Tauren
		[96] = { 1, 3, 4, 7, 11 }, -- Skyborne (Windshaper)
	},
}
-- Start zone (uiMapID) of the first step with a position, per race.
local START_MAP = {
	[1] = 1429,
	[3] = 1426,
	[7] = 1426,
	[4] = 1438,
	[95] = 2521,
	[2] = 1411,
	[8] = 1411,
	[6] = 1412,
	[5] = 1420,
	[96] = 2521,
}
local ZEPHRAS = { [2521] = true, [2665] = true }

local function load()
	wow.reset({})
	return wow.loadFiles(FILES, "Braindead4Ever", {})
end

-- Elements with their own filter count only for their races and classes, as in Routes/Runtime.lua.
local function mine(R, el, race, class)
	return not (el.r or el.c) or R.Applies(el, race, class)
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

describe("Route data", function()
	local ns = load()
	local R = ns.Routes
	local V = R.VERB

	it("covers 56 combinations", function()
		local n = 0
		eachCombo(function()
			n = n + 1
		end)
		assert.are.equal(56, n)
	end)

	-- the modes a faction's data composes (the Horde of version 1 has speed only); speed for every faction
	local function hasMode(faction, mode)
		local data = R.Load(faction)
		return mode == "speed" or (data and data.compose and data.compose[mode]) ~= nil
	end

	for _, mode in ipairs({ "speed", "explorer" }) do
		it("gives every combination a route that starts in its start zone (" .. mode .. ")", function()
			eachCombo(function(faction, race, class)
				if not hasMode(faction, mode) then
					assert.is_nil(R.Steps(faction, mode, race, class))
					return
				end
				local steps = R.Steps(faction, mode, race, class)
				local label = ("%s %s %d/%d"):format(mode, faction, race, class)
				assert.is_table(steps, label)
				assert.is_true(#steps > 50, label .. " has only " .. #steps .. " steps")
				local first
				for _, s in ipairs(steps) do
					for _, el in ipairs(s.step) do
						if el[1] == V.GOTO then
							first = el[2]
							break
						end
					end
					if first then
						break
					end
				end
				if ZEPHRAS[START_MAP[race]] then
					assert.is_true(ZEPHRAS[first] == true, label .. " starts on " .. tostring(first))
				else
					assert.are.equal(START_MAP[race], first, label)
				end
			end)
		end)
	end

	it("keeps loaded data after releasing the builders", function()
		local fresh = load()
		local data = fresh.Routes.Load("Alliance")
		fresh.Routes.Release()
		assert.is_nil(fresh.RouteData.Horde)
		assert.are.equal(data, fresh.Routes.Load("Alliance"))
		assert.is_nil(fresh.Routes.Load("Horde"))
	end)

	it("gives no route to a combination of the other faction", function()
		assert.is_nil(R.Steps("Alliance", "speed", 2, 1))
		assert.is_nil(R.Steps("Horde", "speed", 1, 1))
	end)

	-- format 1 layout (docs/ROUTE-FORMAT.md, compiled form); a format 2 faction keeps the label, its sources are
	-- checked line by line before compiling (routefmt: no line without provenance)
	it("marks every element with sources and the status unconfirmed", function()
		for _, faction in ipairs({ "Alliance", "Horde" }) do
			local data = R.Load(faction)
			assert.is_true(data.format == 1 or data.format == 2, faction)
			for key, m in pairs(data.format == 1 and data.modules or {}) do
				assert.are.equal("vorläufig", m.label, key)
				for _, step in ipairs(m.steps) do
					for _, el in ipairs(step) do
						local n = #el
						local src, status = el[n - 1], el[n]
						if el[1] == V.GOTO then
							src, status = el[n - 2], el[n - 1]
						end
						assert.is_true(src > 0, key .. " " .. step.id)
						assert.are.equal(R.STATUS.UNCONFIRMED, status, key .. " " .. step.id)
					end
				end
			end
			for key, m in pairs(data.format == 2 and data.modules or {}) do
				assert.are.equal("vorläufig", m.label, key)
			end
		end
	end)

	-- format 1: accept before turn-in, each quest once. In format 2 the same quest stands at two places of which a
	-- character takes one (conditions such as when, unless and picked, filters of the step, an opt step beside the
	-- route), and a turn-in without an accept is allowed (a quest started elsewhere), so format 2 checks less:
	-- (a) a turn-in does not come before the first accept of its quest, unless its step has a quest condition;
	-- (b) an accept of a step without quest condition and without opt has a turn-in or an abandon after it, once
	--     the data reaches level 60 (the Horde of version 1 goes out level band by level band: before the last band
	--     a quest can be handed in beyond the data).
	local function questCond(step)
		for _, c in ipairs(step.when or {}) do
			if c[1] >= 1 and c[1] <= 4 then -- quest log, done, complete, open
				return true
			end
		end
		return false
	end

	local function quests(el)
		local out = { el[2] }
		for _, q in ipairs(el.any or {}) do
			out[#out + 1] = q
		end
		return out
	end

	local function runFormat2(steps, label, race, class, partial)
		local firstAccept, lastEnd = {}, {}
		local function els(s) -- the elements of the step this character has (own filters, as in Runtime.lua)
			local out = {}
			for _, el in ipairs(s.step) do
				if not race or mine(R, el, race, class) then
					out[#out + 1] = el
				end
			end
			return out
		end
		for i, s in ipairs(steps) do
			for _, el in ipairs(els(s)) do
				if el[1] == V.ACCEPT and firstAccept[el[2]] == nil then
					firstAccept[el[2]] = i
				elseif el[1] == V.TURNIN or el[1] == V.ABANDON then
					for _, q in ipairs(quests(el)) do
						lastEnd[q] = i
					end
				end
			end
		end
		for i, s in ipairs(steps) do
			for _, el in ipairs(els(s)) do
				local q = el[2]
				if el[1] == V.TURNIN and firstAccept[q] and firstAccept[q] > i and not questCond(s.step) then
					error(("%s turned in at %s/%s before its first accept (%s)"):format(q, s.module, s.step.id, label))
				elseif el[1] == V.ACCEPT and not partial and not s.step.opt and not questCond(s.step) then
					if not lastEnd[q] or lastEnd[q] < i then
						error(
							("%s accepted at %s/%s, never turned in or abandoned (%s)"):format(
								q,
								s.module,
								s.step.id,
								label
							)
						)
					end
				end
			end
		end
	end

	it("format 2 run: a mistake of each kind is found", function()
		local function st(id, opts, ...)
			local s = { id = id }
			for k, v in pairs(opts) do
				s[k] = v
			end
			for i, el in ipairs({ ... }) do
				s[i] = el
			end
			return { module = "m", step = s }
		end
		local ok = { st("a", {}, { V.ACCEPT, 9 }), st("b", {}, { V.TURNIN, 9 }) }
		assert.has_no.errors(function()
			runFormat2(ok, "good")
		end)
		assert.has_error(function()
			runFormat2(
				{ st("b", {}, { V.TURNIN, 9 }), st("a", {}, { V.ACCEPT, 9 }), st("c", {}, { V.TURNIN, 9 }) },
				"x"
			)
		end)
		assert.has_no.errors(function() -- the early turn-in waits for its quest: allowed
			runFormat2({
				st("b", { when = { { 1, { 9 } } } }, { V.TURNIN, 9 }),
				st("a", {}, { V.ACCEPT, 9 }),
				st("c", {}, { V.TURNIN, 9 }),
			}, "x")
		end)
		assert.has_error(function()
			runFormat2({ st("a", {}, { V.ACCEPT, 9 }) }, "x")
		end)
		assert.has_no.errors(function() -- data that ends below level 60
			runFormat2({ st("a", {}, { V.ACCEPT, 9 }) }, "x", nil, nil, true)
		end)
		assert.has_no.errors(function() -- optional accept, or one that ends in an abandon
			runFormat2({ st("a", { opt = true }, { V.ACCEPT, 9 }) }, "x")
			runFormat2({ st("a", {}, { V.ACCEPT, 9 }), st("b", {}, { V.ABANDON, 9 }) }, "x")
		end)
	end)

	it("runs through every route: accept before turn-in, each quest once", function()
		for _, mode in ipairs({ "speed", "explorer" }) do
			eachCombo(function(faction, race, class)
				if not hasMode(faction, mode) then
					return
				end
				if R.Load(faction).format == 2 then
					local top = 0
					for _, m in pairs(R.Load(faction).modules) do
						top = math.max(top, m.levels[2])
					end
					runFormat2(
						R.Steps(faction, mode, race, class),
						("%s %s %d/%d"):format(mode, faction, race, class),
						race,
						class,
						top < 60
					)
					return
				end
				local accepted, turned = {}, {}
				for _, s in ipairs(R.Steps(faction, mode, race, class)) do
					for _, el in ipairs(s.step) do
						local v, q = el[1], el[2]
						if not mine(R, el, race, class) then
							v = nil -- an element with its own filter for other races or classes (as Runtime.lua)
						end
						if v == V.ACCEPT then
							assert.is_nil(accepted[q], ("%s accepted twice in %s"):format(q, s.module))
							accepted[q] = true
						elseif v == V.COMPLETE or v == V.TURNIN then
							assert.is_true(
								accepted[q] == true,
								("%s not accepted before %s (%s %s %s/%s)"):format(
									q,
									s.step.id,
									mode,
									faction,
									race,
									class
								)
							)
							if v == V.TURNIN then
								assert.is_nil(turned[q])
								turned[q] = true
							end
						end
					end
				end
			end)
		end
	end)
end)

describe("Example route Elwynn Forest", function()
	local ns = load()
	local R = ns.Routes
	local V = R.VERB

	it("runs through for a human warrior from level 1 to 10", function()
		local steps = R.Steps("Alliance", "speed", 1, 1)
		local log, done, first, last = {}, {}, nil, nil
		local inElwynn = 0
		for _, s in ipairs(steps) do
			if s.module ~= "a-speed-start-elwynn" then
				break
			end
			first = first or s.step.lv
			last = s.step.lv
			assert.is_true(s.step.lv >= (first or 1), s.step.id)
			for _, el in ipairs(s.step) do
				if not mine(R, el, 1, 1) then
					el = { 0 } -- an element for other classes (as Runtime.lua)
				end
				if el[1] == V.ACCEPT then
					log[el[2]] = true
				elseif el[1] == V.TURNIN then
					assert.is_true(log[el[2]], s.step.id)
					log[el[2]] = nil
					done[#done + 1] = el[2]
				elseif el[1] == V.GOTO then
					-- since the quest data of 2026-11-11 one turn-in (t61) is in Stormwind, with walk steps
					if el[2] ~= 1453 then
						assert.are.equal(1429, el[2], s.step.id)
						inElwynn = inElwynn + 1
					end
				end
			end
		end
		assert.are.equal(1, first)
		assert.is_true(last >= 8, "ends at planned level " .. tostring(last))
		assert.is_true(#done >= 20, "only " .. #done .. " quests handed in")
		assert.is_true(inElwynn >= 40)
		assert.is_nil(next(log), "quests left in the log at the end of Elwynn")
	end)
end)

-- Report of 26.12.2026, point 5: R.ModulePlace counts per module, also when a module comes back later in the route.
describe("Routes.ModulePlace", function()
	it("gives place and count of a step's module and follows a new steps table", function()
		wow.reset({})
		local ns = wow.loadFiles({ "Braindead4Ever/Routes/Routes.lua" })
		local R = ns.Routes
		local rt = { steps = { { module = "a" }, { module = "a" }, { module = "b" }, { module = "a" } } }
		assert.are.same({ 1, 3 }, { R.ModulePlace(rt, 1) })
		assert.are.same({ 1, 1 }, { R.ModulePlace(rt, 3) })
		assert.are.same({ 3, 3 }, { R.ModulePlace(rt, 4) })
		assert.is_nil(R.ModulePlace(rt, 5))
		rt.steps = { { module = "b" }, { module = "b" } }
		assert.are.same({ 2, 2 }, { R.ModulePlace(rt, 2) })
		assert.is_nil(R.ModulePlace(nil, 1))
	end)
end)
