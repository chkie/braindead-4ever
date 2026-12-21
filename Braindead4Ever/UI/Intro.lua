--[[
Braindead 4ever
Copyright (C) 2026 Braindead 4ever contributors (see Git history)

This program is free software: you can redistribute it and/or modify it under the
terms of the GNU General Public License as published by the Free Software
Foundation, either version 3 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY
WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A
PARTICULAR PURPOSE. See the GNU General Public License for more details.

Additional permission under GNU GPL version 3 section 7

If you modify this Program, or any covered work, by linking or combining it with
the Ace3 libraries (or a modified version of that library), containing parts
covered by the terms of the Ace3 license, the licensors of this Program grant you
additional permission to convey the resulting work. Corresponding Source for a
non-source form of such a combination shall include the source code for the parts
of the Ace3 libraries used as well as that of the covered work.
]]
-- SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Braindead4Ever-Ace3-Exception

-- UI/Intro.lua: module "intro", the introduction window (version 1). This part decides when it opens; it is the
-- only window that opens by itself. It opens at the first start on the account (never shown there, also for
-- players of version 0.9, whose first-start flag is gone) and after a release marked as big when the addon was
-- not used for INTRO_PAUSE before; never in a fight. Saved per account in BraindeadForeverDB.intro:
-- { seen = version shown last, lastUse = server time of the last login before this one }.
local _, ns = ...
local M, U = ns.Modules, ns.Util

local I = {
	RELEASE = "1.0.0", -- the last release marked as big: players back after a pause see the window again
	PAUSE = 30 * 24 * 3600, -- seconds without use before a big release shows the window again
}
ns.Intro = I

-- "1.0.3" -> { 1, 0, 3 }; anything else (the unpackaged "dev") counts as newer than every release.
local function Parts(v)
	v = U.Str(v)
	if not v or not v:match("^%d+[%.%d]*") then
		return nil
	end
	local t = {}
	for n in v:gmatch("%d+") do
		t[#t + 1] = tonumber(n)
	end
	return t
end

-- true when version a is older than version b.
function I.Older(a, b)
	local pa, pb = Parts(a), Parts(b)
	if not pa then
		return false
	end
	if not pb then
		return true
	end
	for i = 1, math.max(#pa, #pb) do
		local x, y = pa[i] or 0, pb[i] or 0
		if x ~= y then
			return x < y
		end
	end
	return false
end

function I.Store()
	local db = ns.db
	if type(db) ~= "table" then
		return {}
	end
	if type(db.intro) ~= "table" then
		db.intro = {}
	end
	return db.intro
end

-- Decision for one login: st = saved state, now = server time, lastUse = the login before.
function I.Due(st, now, lastUse)
	if U.Str(st.seen) == nil then
		return true -- never shown on this account
	end
	if not I.Older(st.seen, I.RELEASE) then
		return false
	end
	now, lastUse = U.Num(now), U.Num(lastUse)
	return now ~= nil and lastUse ~= nil and now - lastUse >= I.PAUSE
end

-- Login: decide, then note this login as the last use. The window (I.Show, built with the approved draft)
-- marks the version as seen when it closes.
function I.Login()
	local st = I.Store()
	local now = U.Num(GetServerTime())
	I.due = I.Due(st, now, st.lastUse)
	st.lastUse = now or st.lastUse
	return I.due
end

-- The window closed: the shown version is seen.
function I.Seen()
	I.Store().seen = ns.version
	I.due = false
end

M.Define("intro", {
	requires = { funcs = { "GetServerTime" }, events = { "PLAYER_ENTERING_WORLD" } },
	events = {
		PLAYER_ENTERING_WORLD = function(_, _, isInitialLogin)
			if isInitialLogin then
				I.Login()
			end
		end,
	},
})
