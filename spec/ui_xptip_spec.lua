-- SPDX-License-Identifier: GPL-3.0-or-later
-- Tooltip of the XP line (Welle 5b tasks 10 and 12): planned level at this step against the character's
-- level (owner guideline 7, requirement A16) and the quests skipped earlier.
local wow = require("spec.helpers.wow")
local S = require("spec.helpers.uisession")

local function hover(ns)
	local hit = ns.StepFrame.frame.xpHit
	hit.scripts.OnEnter(hit)
	return wow.world.tooltip.lines
end

describe("XP line tooltip", function()
	it("names the planned level here and the own level, without a time forecast", function()
		local ns = S.login()
		local info = ns.Route.Current()
		assert.is_number(info.lv)
		assert.is_nil(ns.Route.Forecast)
		local lines = hover(ns)
		assert.are.equal("Level", lines[1])
		assert.are.equal("Planned level at this step: " .. info.lv, lines[2])
		assert.matches("^Your level: 1, ", lines[3])
		assert.are.equal(3, #lines)
		assert.are.equal(ns.StepFrame.frame, wow.world.tooltip.owner.parent)
	end)

	it("tells the deviation from the plan in levels", function()
		local ns = S.login()
		local ST = ns.StepText
		local cases = {
			{ 12, 12, "as planned" },
			{ 13, 12, "1 level above the plan" },
			{ 15, 12, "3 levels above the plan" },
			{ 11, 12, "1 level below the plan" },
			{ 8, 12, "4 levels below the plan" },
		}
		for _, c in ipairs(cases) do
			local _, lines = ST.XPTip({ lv = c[2] }, { level = c[1] }, nil)
			assert.are.equal("Your level: " .. c[1] .. ", " .. c[3], lines[2].text)
		end
		local _, none = ST.XPTip({}, { level = 5 }, nil) -- a step without a planned level
		assert.are.same({}, none)
	end)

	it("lists the quests skipped earlier (Welle 7): the number, five names, the rest as a number", function()
		local ns = S.login()
		local ST = ns.StepText
		local _, lines = ST.XPTip({ lv = 3 }, { level = 3 }, { 33, 783, 7, 900001, 900002, 900003, 900004 })
		assert.are.equal("7 quests skipped earlier:", lines[3].text)
		assert.is_true(lines[3].gold)
		assert.matches("Wolves Across the Border", lines[4].text)
		assert.matches("A Threat Within", lines[5].text)
		assert.are.equal("and 2 more", lines[9].text)
		assert.are.equal(9, #lines)
		ns.Route.Earlier = function()
			return { 33 }
		end
		local shown = hover(ns)
		assert.are.equal("1 quest skipped earlier:", shown[4])
		assert.matches("Wolves Across the Border", shown[5])
		assert.are.equal(5, #shown)
		ns.Route.Earlier = function()
			return {}
		end
		assert.are.equal(3, #hover(ns), "no line without skipped quests")
		local de = S.login({ locale = "deDE" })
		_, lines = de.StepText.XPTip({ lv = 3 }, { level = 3 }, { 33, 783, 7, 1, 2, 3 })
		assert.are.equal("6 Quests früher übersprungen:", lines[3].text)
		assert.are.equal("und 1 weitere", lines[9].text)
	end)

	it("speaks German", function()
		local ns = S.login({ locale = "deDE" })
		local lines = hover(ns)
		assert.are.equal("Stufe", lines[1])
		assert.matches("^Geplante Stufe an dieser Stelle: %d+$", lines[2])
		assert.are.equal("1 Std. 5 Min.", ns.StepText.Duration(3900))
		assert.are.equal("unter 1 Min.", ns.StepText.Duration(20))
	end)

	it("right-click on the XP line opens the menu; the mini view hides the hover area", function()
		local ns = S.login()
		local W = ns.StepFrame.frame
		assert.is_true(rawget(W.xpHit, "shown"))
		W.xpHit.scripts.OnMouseUp(W.xpHit, "RightButton")
		assert.are.equal("Braindead 4ever", wow.menu.items[1].text)
		ns.StepFrame.SetMini(true)
		assert.is_false(rawget(W.xpHit, "shown"))
	end)
end)
