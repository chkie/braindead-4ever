-- SPDX-License-Identifier: GPL-3.0-or-later
-- Routes/Routes.lua with format 2: filter alternatives (alt) on modules, steps and elements.
local wow = require("spec.helpers.wow")

local function load(data)
	wow.reset({})
	local ns = wow.loadFiles({ "Braindead4Ever/Routes/Routes.lua" })
	ns.RouteData = {
		Horde = function()
			return data
		end,
	}
	return ns
end

-- "Tauren or Orc and Troll Shamans or Hunters": Tauren 6, Orc 2, Troll 8; Shaman 7, Hunter 3, Warrior 1.
local ALT = { { r = { 6 } }, { r = { 2, 8 }, c = { 7 } }, { c = { 3 } } }

local function data()
	return {
		format = 2,
		modules = {
			m = {
				kind = "core",
				steps = { { id = "s1", alt = ALT, { 1, 900001, 32, 0 } }, { id = "s2", { 1, 900002, 32, 0 } } },
			},
		},
		compose = { speed = { starts = { { key = "m" } }, core = {}, inserts = {} } },
	}
end

local function ids(steps)
	local out = {}
	for _, s in ipairs(steps) do
		out[#out + 1] = s.step.id
	end
	return table.concat(out, ",")
end

describe("Format 2 filter alternatives", function()
	it("a Tauren warrior, an Orc shaman and a Troll hunter see the step", function()
		local ns = load(data())
		assert.are.equal("s1,s2", ids(ns.Routes.Steps("Horde", "speed", 6, 1)))
		assert.are.equal("s1,s2", ids(ns.Routes.Steps("Horde", "speed", 2, 7)))
		assert.are.equal("s1,s2", ids(ns.Routes.Steps("Horde", "speed", 8, 3)))
	end)

	it("fault: a Troll warrior does not", function()
		local ns = load(data())
		assert.are.equal("s2", ids(ns.Routes.Steps("Horde", "speed", 8, 1)))
	end)

	it("applies to elements and module filters alike", function()
		local ns = load(data())
		assert.is_true(ns.Routes.Applies({ alt = ALT }, 6, 1))
		assert.is_false(ns.Routes.Applies({ alt = ALT }, 5, 1))
		assert.is_true(ns.Routes.Applies({ r = { 5 } }, 5, 1))
	end)
end)
