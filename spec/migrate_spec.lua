-- SPDX-License-Identifier: GPL-3.0-or-later
-- Collector/Migrate.lua (versioned migration on a copy).
local wow = require("spec.helpers.wow")

local function load()
	wow.reset()
	return wow.loadFiles({
		"Braindead4Ever/Locales/enUS.lua",
		"Braindead4Ever/Core/Util.lua",
		"Braindead4Ever/Collector/Migrate.lua",
	})
end

describe("Migrate", function()
	local steps = {
		[1] = function(d)
			d.install = d.install or "abcdefghijkl"
		end,
		[2] = function(d)
			if d.log and not d.chunks then
				d.chunks, d.log = d.log, nil
			end
		end,
	}

	it("lifts old data step by step on a copy and leaves the original untouched", function()
		local ns = load()
		local saved = { log = { "a" } }
		local db = assert(ns.Migrate.Upgrade(saved, 2, steps))
		assert.are_not.equal(saved, db)
		assert.are.equal(2, db.schema)
		assert.are.equal("abcdefghijkl", db.install)
		assert.are.same({ "a" }, db.chunks)
		assert.is_nil(db.log)
		assert.are.same({ log = { "a" } }, saved)
	end)

	it("returns the same table when it is current", function()
		local ns = load()
		local saved = { schema = 2 }
		assert.are.equal(saved, ns.Migrate.Upgrade(saved, 2, steps))
	end)

	it("refuses data from a newer version", function()
		local ns = load()
		assert.are.same({ nil, "newer" }, { ns.Migrate.Upgrade({ schema = 9 }, 2, steps) })
	end)

	it("keeps the saved table unchanged when a step fails", function()
		local ns = load()
		local saved = { schema = 1, chunks = { "x" } }
		local bad = {
			[2] = function()
				error("broken step", 0)
			end,
		}
		local db, why = ns.Migrate.Upgrade(saved, 2, bad)
		assert.is_nil(db)
		assert.are.equal("step 2: broken step", why)
		assert.are.same({ schema = 1, chunks = { "x" } }, saved)
	end)

	it("makes random IDs from [0-9a-z] of the requested length", function()
		local ns = load()
		local id = ns.Util.NewId(12)
		assert.are.equal(12, #id)
		assert.matches("^[0-9a-z]+$", id)
	end)
end)
