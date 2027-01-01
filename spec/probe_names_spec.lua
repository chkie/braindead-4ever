-- SPDX-License-Identifier: GPL-3.0-or-later
-- Developer command /bd4 names (Probe/Names.lua): asks the client for every creature of the step texts
-- through the tooltip data of a unit link, in two passes, and keeps the names with build, language and
-- date. The names below are test values of the stand-in client.
local wow = require("spec.helpers.wow")
local S = require("spec.helpers.uisession")

describe("Developer command: creature names", function()
	it("asks every number in two passes, throttled, and keeps build, language and date", function()
		local ns = S.login({ locale = "deDE", probe = true })
		ns.CreatureIds = { 101, 102, 103 }
		wow.world.creatures[101] = "Junger Wolf"
		local asked, get = {}, _G.C_TooltipInfo.GetHyperlink
		_G.C_TooltipInfo.GetHyperlink = function(link)
			local id = tonumber(link:match("%-(%d+)%-0000000000$"))
			asked[id] = (asked[id] or 0) + 1
			return get(link)
		end
		SlashCmdList.BRAINDEADFOREVER("names")
		wow.advance(1) -- the first pass: one tick of 20 links
		assert.are.same({ 1, 1, 1 }, { asked[101], asked[102], asked[103] })
		wow.world.creatures[102] = "Kobold" -- the server answered meanwhile
		wow.advance(10) -- the second pass after the wait
		local t = _G.BraindeadForeverDB.creatureNames
		assert.are.same({ [101] = "Junger Wolf", [102] = "Kobold" }, t.names)
		assert.are.same({ 1, 2, 2 }, { asked[101], asked[102], asked[103] }) -- pass 2 asks only the missing
		assert.are.equal("deDE", t.locale)
		assert.matches("^%d+%.%d+%.%d+%.%d+$", t.build)
		assert.matches("^%d%d%d%d%-%d%d%-%d%d", t.date)
		local out = wow.output()
		assert.matches("pass 1: 1 new, 1 of 3 names", out, 1, true)
		assert.matches("pass 2: 1 new, 2 of 3 names", out, 1, true)
		assert.matches("done", out, 1, true)
		assert.are.same({}, wow.errors)
	end)

	it("never keeps a placeholder of the client and starts anew in another language", function()
		local ns = S.login({ locale = "deDE", probe = true })
		ns.CreatureIds = { 101 }
		wow.world.creatures[101] = _G.RETRIEVING_DATA
		SlashCmdList.BRAINDEADFOREVER("names")
		wow.advance(20)
		assert.is_nil(_G.BraindeadForeverDB.creatureNames.names[101])
		_G.BraindeadForeverDB.creatureNames.locale = "enUS" -- a table of another language
		wow.world.creatures[101] = "Junger Wolf"
		SlashCmdList.BRAINDEADFOREVER("names")
		wow.advance(20)
		local t = _G.BraindeadForeverDB.creatureNames
		assert.are.equal("deDE", t.locale)
		assert.are.same({ [101] = "Junger Wolf" }, t.names)
	end)

	it("stops during the wait between the passes", function()
		local ns = S.login({ locale = "deDE", probe = true })
		ns.CreatureIds = { 101, 102 }
		wow.world.creatures[101] = "Junger Wolf"
		SlashCmdList.BRAINDEADFOREVER("names")
		wow.advance(1) -- the first pass ends, the wait begins
		SlashCmdList.BRAINDEADFOREVER("names stop")
		wow.world.creatures[102] = "Kobold"
		wow.advance(10)
		assert.are.same({ [101] = "Junger Wolf" }, _G.BraindeadForeverDB.creatureNames.names)
		assert.is_nil(wow.output():find("pass 2", 1, true))
	end)

	it("the route list holds numbers only", function()
		local ns = S.login({ probe = true })
		assert.is_true(#ns.CreatureIds > 1000)
		for _, id in ipairs(ns.CreatureIds) do
			assert.are.equal("number", type(id))
		end
	end)
end)
