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
