-- SPDX-License-Identifier: GPL-3.0-or-later
-- When the introduction window opens (UI/Intro.lua): at the first start on the account, also for players of
-- version 0.9, and after a release marked as big when the addon was not used for 30 days before.
local S = require("spec.helpers.uisession")

local DAY = 24 * 3600

local function login(saved, now)
	local ns = S.login({
		saved = saved,
		before = function(W)
			W.serverTime = now or W.serverTime
		end,
	})
	return ns, BraindeadForeverDB.intro
end

describe("introduction window", function()
	it("is due at the first start on the account", function()
		local ns = login({})
		assert.is_true(ns.Intro.due)
	end)

	it("is due for a player of version 0.9 whose first start lies behind him", function()
		local ns = login({ ui = { setupDone = true } })
		assert.is_true(ns.Intro.due)
	end)

	it("is not due again once seen, and notes each login as the last use", function()
		local ns, st = login({ intro = { seen = "1.0.0", lastUse = 1 } }, 1793836800)
		assert.is_false(ns.Intro.due)
		assert.equal(1793836800, st.lastUse)
	end)

	it("is due after a big release when the addon rested 30 days", function()
		local now = 1793836800
		local ns = login({ intro = { seen = "0.9.14", lastUse = now - 30 * DAY } }, now)
		assert.is_true(ns.Intro.due)
	end)

	it("is not due after a big release when the addon was used within 30 days", function()
		local now = 1793836800
		local ns = login({ intro = { seen = "0.9.14", lastUse = now - 29 * DAY } }, now)
		assert.is_false(ns.Intro.due)
	end)

	it("is not due after a pause when no big release came since it was seen", function()
		local now = 1793836800
		local ns = login({ intro = { seen = "1.0.2", lastUse = now - 90 * DAY } }, now)
		assert.is_false(ns.Intro.due)
	end)

	it("marks the version as seen when the window closes", function()
		local ns, st = login({})
		ns.Intro.Seen()
		assert.equal(ns.version, st.seen)
		assert.is_false(ns.Intro.due)
	end)

	it("compares versions by their numbers", function()
		local ns = login({})
		local older = ns.Intro.Older
		assert.is_true(older("0.9.14", "1.0.0"))
		assert.is_true(older("1.0", "1.0.1"))
		assert.is_false(older("1.0.0", "1.0"))
		assert.is_false(older("1.10.0", "1.9.9"))
		assert.is_false(older("dev", "1.0.0"))
		assert.is_true(older("1.0.0", "dev"))
	end)

	it("starts damaged saved data fresh", function()
		local ns = login({ intro = "x" })
		assert.is_true(ns.Intro.due)
		assert.is_table(BraindeadForeverDB.intro)
	end)
end)

describe("introduction window itself", function()
	local wow = require("spec.helpers.wow")

	local function opened(saved)
		local ns = S.login({ saved = saved or {} })
		wow.advance(2)
		return ns, ns.Intro.frame
	end

	it("opens 2 s after the first login, with the saved values", function()
		local ns, d = opened({ ui = { rev = 2, autoFly = true, tracker = "route" } })
		assert.is_table(d)
		assert.is_true(d:IsShown())
		assert.is_false(d.checks.auto:GetChecked())
		assert.is_true(d.checks.autoFly:GetChecked())
		assert.equal(ns.L.INTRO_HEAD, d.head:GetText())
		assert.is_true(ns.Quiet.Button.hinting)
	end)

	it("does not open when it was seen", function()
		local ns = S.login({ saved = { intro = { seen = "1.0.0" } } })
		wow.advance(5)
		assert.is_nil(ns.Intro.frame)
	end)

	it("waits for the end of a fight", function()
		local ns = S.login({ saved = {}, combat = true })
		wow.advance(5)
		assert.is_nil(ns.Intro.frame)
		S.combat(false)
		assert.is_true(ns.Intro.frame:IsShown())
	end)

	it("applies what it shows when it closes, and marks it seen", function()
		local ns, d = opened()
		d.checks.auto:SetChecked(true)
		d.checks.auto:GetScript("OnClick")(d.checks.auto)
		ns.Intro.Choose("tracker", "keep")
		d:Hide()
		assert.is_true(ns.UI.Get("auto"))
		assert.is_false(ns.UI.Get("autoBank"))
		assert.equal("keep", ns.UI.Get("tracker"))
		assert.equal(ns.version, BraindeadForeverDB.intro.seen)
		assert.is_false(ns.Quiet.Button.hinting)
	end)

	it("closing without a change keeps the settings", function()
		local ns, d = opened({ ui = { rev = 2, autoVendor = true, tracker = "route" } })
		d:Hide()
		assert.is_true(ns.UI.Get("autoVendor"))
		assert.equal("route", ns.UI.Get("tracker"))
	end)

	it("opens again from the command with the current values", function()
		local ns, d = opened()
		d:Hide()
		ns.UI.Set("autoHome", true)
		ns.Commands.intro("")
		assert.is_true(d:IsShown())
		assert.is_true(d.checks.autoHome:GetChecked())
	end)

	it("names the right-click menu when the chat has no quiet button", function()
		local ns = S.login({
			saved = {},
			before = function()
				_G.ChatFrameMenuButton = nil
			end,
		})
		wow.advance(2)
		assert.equal(ns.L.INTRO_QUIET_MENU, ns.Intro.frame.quiet:GetText())
	end)

	it("lays out the texts on their real heights, the quiet mode line included (report of 23.12.2026)", function()
		-- The quiet mode line gets its text only when the window opens; measured before that it had height 0 and
		-- the bug line and the link box sat on it.
		local _, d = opened()
		local function top(region)
			return select(5, region:GetPoint(1))
		end
		local quietHeight = d.quiet:GetStringHeight()
		assert.is_true(quietHeight > 0)
		assert.equal(1, #d.bug.points) -- placed once per layout, not stacked
		assert.equal(quietHeight + 14, top(d.quiet) - top(d.bug))
		assert.is_true(top(d.link) < top(d.bug) - d.bug:GetStringHeight())
		assert.equal(44 - top(d.link) + 34, d.h) -- the window ends below the link box
	end)

	it("counts a text the client cannot measure yet as 14 high (Layout)", function()
		local ns, d = opened()
		d.quiet:SetText("") -- the stand-in measures an empty text as 0, as the client does before the text is in
		assert.equal(0, d.quiet:GetStringHeight())
		ns.Intro.Layout()
		assert.equal(1, #d.bug.points)
		assert.equal(14 + 14, select(5, d.quiet:GetPoint(1)) - select(5, d.bug:GetPoint(1)))
	end)
end)
