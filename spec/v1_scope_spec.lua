-- SPDX-License-Identifier: GPL-3.0-or-later
-- Scope of version 1: the exchange with other players, the explorer mode, the play statistics with the
-- review card, the time forecast, the usage hint, the hardcore-safe mode, the dungeon hint and the first
-- start question are not part of the addon. None of their files loads, no module, command or menu entry
-- remains, and the saved data of version 0.9 loads without an error and is gone after the login.
local wow = require("spec.helpers.wow")
local S = require("spec.helpers.uisession")

local GONE_FILES = {
	"Collector/Proto.lua",
	"Collector/Runs.lua",
	"Collector/Flights.lua",
	"Collector/Budget.lua",
	"Collector/Version.lua",
	"Collector/Exchange.lua",
	"Routes/Discover.lua",
	"Routes/Dungeon.lua",
	"Routes/Hardcore.lua",
	"Routes/Forecast.lua",
	"Routes/Stats.lua",
	"Routes/Explore.lua",
	"Routes/RunStats.lua",
	"UI/Setup.lua",
	"UI/StatsPage.lua",
}

local GONE_NS = {
	"Proto",
	"Runs",
	"Flights",
	"Budget",
	"Version",
	"Exchange",
	"Discover",
	"Dungeon",
	"Hardcore",
	"Forecast",
	"Stats",
	"Explore",
	"RunStats",
	"Setup",
	"StatsPage",
}

local GONE_MODULES = { "exchange", "explore", "stats", "statspage", "setup" }

local function read(path)
	local fh = assert(io.open(path, "rb"))
	local text = fh:read("*a")
	fh:close()
	return text
end

describe("Scope of version 1", function()
	it("lists none of the dropped files in either TOC, and none of them exists", function()
		for _, toc in ipairs({ "Braindead4Ever/Braindead4Ever.toc", "Braindead4Ever/Braindead4Ever_Camelot.toc" }) do
			local text = read(toc)
			for _, file in ipairs(GONE_FILES) do
				assert.is_falsy(text:find(file:gsub("/", "\\"), 1, true), toc .. " lists " .. file)
				assert.is_falsy(text:find(file, 1, true), toc .. " lists " .. file)
			end
		end
		for _, file in ipairs(GONE_FILES) do
			assert.is_nil(io.open("Braindead4Ever/" .. file, "rb"), file .. " still exists")
		end
	end)

	it("loads no dropped module, window, command or menu entry", function()
		local ns = S.login({ probe = true })
		for _, name in ipairs(GONE_NS) do
			assert.is_nil(rawget(ns, name), "ns." .. name)
		end
		for _, name in ipairs(GONE_MODULES) do
			assert.is_nil(ns.Modules.defs[name], "module " .. name)
		end
		for _, cmd in ipairs({ "stats", "setup" }) do
			assert.is_nil(ns.Commands[cmd], "/bd4 " .. cmd)
			SlashCmdList.BRAINDEADFOREVER(cmd)
		end
		assert.is_nil(rawget(_G, "BraindeadForeverStatsFrame"))
		assert.is_nil(rawget(_G, "BraindeadForeverRecapFrame"))
		assert.is_nil(rawget(_G, "BraindeadForeverSetupFrame"))
		for _, item in ipairs(S.menu(ns).items) do
			assert.is_not.equal("share", item.id)
			assert.is_not.equal("stats", item.id)
		end
		assert.are.same({}, wow.world.sent or {}, "nothing goes to other players")
		assert.are.same({}, wow.errors)
	end)

	it("logs in with the saved data of version 0.9 without an error and drops what nothing reads", function()
		local ns = S.login({
			saved = {
				flags = { explore = false, stats = false, mappins = false },
				stats = { best = { [10] = { s = 3600 } } },
				explore = { heard = { a = "1429;0.4;0.6;2" } },
				ui = {
					style = "self",
					hint = 3,
					hardcore = "on",
					recap = false,
					share = false,
					setupDone = true,
					hintsSeen = { rightclick = true },
					dim = false,
				},
			},
			collect = {
				schema = 1,
				install = "abcdefghijkl",
				own = {},
				net = { first = 1, seq = 0 },
				runs = { s = {} },
				flights = { legs = {} },
			},
			char = {
				run = "token12345",
				stats = { lv = {} },
				explore = { level = 2, style = "hints", found = {} },
				route = { mode = "explorer", explorer = { key = "x" }, rate = { xp = 1 }, lvl = { [2] = 1 } },
			},
		})
		assert.are.same({}, wow.errors)
		assert.is_table(ns.Route.Current(), "the route runs")
		local db, char, collect = _G.BraindeadForeverDB, _G.BraindeadForeverCharDB, _G.BraindeadForeverCollectDB
		assert.is_nil(db.stats)
		assert.is_nil(db.explore)
		assert.is_nil(db.flags.explore)
		assert.is_nil(db.flags.stats)
		assert.is_false(db.flags.mappins, "a switch of a module that stays is kept")
		for _, key in ipairs({ "style", "hint", "hardcore", "recap", "share", "setupDone", "hintsSeen" }) do
			assert.is_nil(db.ui[key], "ui." .. key)
		end
		assert.is_false(db.ui.dim, "the player's other choices stay")
		assert.is_nil(collect.net)
		assert.is_nil(collect.runs)
		assert.is_nil(collect.flights)
		assert.are.equal("abcdefghijkl", collect.install)
		assert.is_nil(char.run)
		assert.is_nil(char.stats)
		assert.is_nil(char.explore)
		assert.is_nil(char.route.explorer)
		assert.is_nil(char.route.rate)
		assert.is_nil(char.route.lvl)
	end)
end)
