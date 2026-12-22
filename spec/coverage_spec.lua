-- SPDX-License-Identifier: GPL-3.0-or-later
-- Honest coverage (requirement A32: "it promises nowhere more than it has"): the TOC notes, the README
-- and the end of the route name the levels each faction's route data reaches, and that the rest follows
-- with updates. The levels come from the data, not from constants.
local S = require("spec.helpers.uisession")
local tocReader = require("spec.helpers.toc")

local function read(path)
	local fh = assert(io.open(path, "rb"))
	local text = fh:read("*a")
	fh:close()
	return text
end

-- Highest planned level of any module in the compiled data of a faction (file read on its own: the
-- session drops the other faction's data).
local function topOfData(faction)
	local data = {}
	assert(loadfile("Braindead4Ever/Routes/Data_" .. faction .. ".lua"))("Braindead4Ever", data)
	local top = 0
	for _, m in pairs(data.RouteData[faction]().modules) do
		top = math.max(top, m.levels[2])
	end
	return top
end

describe("Coverage", function()
	it("the route knows how far its data reaches", function()
		-- the level comes from the data of the character's faction
		for _, who in ipairs({ { "Alliance", 1 }, { "Horde", 2 } }) do
			local ns = S.login({
				before = function(W)
					W.player.faction = { who[1], "" }
					W.player.race = { "-", "-", who[2] }
				end,
			})
			assert.are.equal(topOfData(who[1]), ns.Route.TopLevel(), who[1])
		end
		assert.are.equal(30, topOfData("Alliance"))
		assert.are.equal(60, topOfData("Horde"))
	end)

	it("the end of the route says where the routes go on, in English and German", function()
		for locale, text in pairs({
			enUS = "End of the route reached. Routes from level 30 onward are coming in future updates.",
			deDE = "Ende der Route erreicht. Routen ab Stufe 30 folgen mit Updates.",
		}) do
			local ns = S.login({ locale = locale })
			local rt = ns.Route.Runtime()
			rt.saved.anchor = "_end"
			rt:Evaluate()
			assert.are.equal(text, ns.StepFrame.frame.status.text)
		end
	end)

	it("routes that reach the level cap end without the hint", function()
		local ns = S.login()
		ns.Route.TopLevel = function()
			return 60
		end
		local rt = ns.Route.Runtime()
		rt.saved.anchor = "_end"
		rt:Evaluate()
		assert.are.equal("End of the route reached", ns.StepFrame.frame.status.text)
	end)

	it("both TOCs name the levels of each faction's data", function()
		local horde, alliance = topOfData("Horde"), topOfData("Alliance")
		for _, path in ipairs({
			"Braindead4Ever/Braindead4Ever.toc",
			"Braindead4Ever/Braindead4Ever_Camelot.toc",
		}) do
			local d = tocReader.parse(path).directives
			assert.matches("Horde routes for levels 1 to " .. horde .. ",", d.Notes, 1, true)
			assert.matches("Alliance routes for levels 1 to " .. alliance .. ".", d.Notes, 1, true)
			assert.matches("für die Horde von Stufe 1 bis " .. horde .. ",", d["Notes-deDE"], 1, true)
			assert.matches("für die Allianz von Stufe 1 bis " .. alliance .. ".", d["Notes-deDE"], 1, true)
		end
	end)

	it("the README names the levels of each faction's data and what follows with updates", function()
		local horde, alliance = topOfData("Horde"), topOfData("Alliance")
		local text = read("README.md")
		assert.matches(
			"Horde routes for levels 1 to " .. horde .. ", Alliance routes for levels 1 to " .. alliance .. ".",
			text,
			1,
			true
		)
		if alliance < 60 then
			assert.matches(
				"Alliance routes from level " .. alliance .. " up will follow in later updates.",
				text,
				1,
				true
			)
		end
		if horde < 60 then
			assert.matches("Horde routes from level " .. horde .. " up will follow in later updates.", text, 1, true)
		end
	end)
end)
