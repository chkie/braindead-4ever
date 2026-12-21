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
local L, UI = ns.L, ns.UI
local M, U, Guard = ns.Modules, ns.Util, ns.Guard

local I = {
	RELEASE = "1.0.0", -- the last release marked as big: players back after a pause see the window again
	PAUSE = 30 * 24 * 3600, -- seconds without use before a big release shows the window again
	NAME = "BraindeadForeverIntroFrame", -- named so that Escape closes it (UISpecialFrames)
	W = 560,
	DELAY = 2, -- seconds after the first loading screen, as the first start of version 0.9
	PAD = 16,
	-- the switches of the automation (UI/Auto.lua), in the order of the settings
	SWITCHES = { "auto", "autoFly", "autoVendor", "autoHome", "autoBank" },
	TRACKER = { "keep", "route", "hide" },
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

-- The window (design draft of 21.12.2026): Blizzard's BasicFrameTemplateWithInset in the screen centre with
-- the guiding sentence, the switches of the automation with one line each, Blizzard's quest tracker, the quiet
-- mode button and the Discord link. It shows the saved values; closing it in any way (button, cross, Escape)
-- applies what it shows. While it is open, the quiet mode button at the chat glows.
local d -- the window
local shown = {} -- key -> value the window shows

local function Text(parent, font, width)
	local fs = parent:CreateFontString(nil, "OVERLAY", font)
	fs:SetJustifyH("LEFT")
	fs:SetWordWrap(true)
	fs:SetWidth(width)
	return fs
end

-- Puts fs below the running y and returns the new y.
local function Place(fs, x, y, gap)
	fs:SetPoint("TOPLEFT", d, "TOPLEFT", x, y)
	return y - (fs:GetStringHeight() or 14) - (gap or 0)
end

function I.Choose(key, value)
	shown[key] = value
end

local function Switch(key, y)
	local x, width = I.PAD + 4, I.W - 2 * I.PAD - 30
	local cb = CreateFrame("CheckButton", nil, d, "UICheckButtonTemplate")
	cb:SetSize(24, 24)
	cb:SetPoint("TOPLEFT", d, "TOPLEFT", x, y + 3)
	cb:SetScript("OnClick", function(self)
		I.Choose(key, self:GetChecked() == true)
	end)
	d.checks[key] = cb
	local label = Text(d, "GameFontNormal", width)
	label:SetText(L["OPT_" .. key:upper()])
	local yy = Place(label, x + 28, y, 1)
	local line = Text(d, "GameFontHighlightSmall", width)
	line:SetText(L["INTRO_" .. key:upper()])
	return Place(line, x + 28, yy, 6)
end

local function TrackerMenu(_, root)
	for _, v in ipairs(I.TRACKER) do
		root:CreateRadio(L["TRACKER_" .. v], function()
			return shown.tracker == v
		end, function()
			I.Choose("tracker", v)
		end, v)
	end
end

local function Build()
	d = CreateFrame("Frame", I.NAME, UIParent, "BasicFrameTemplateWithInset")
	d:SetPoint("CENTER")
	d:SetFrameStrata("DIALOG")
	d:SetClampedToScreen(true)
	d:EnableMouse(true)
	tinsert(UISpecialFrames, I.NAME)
	if d.TitleText then
		d.TitleText:SetText(L.TITLE)
	end
	d.checks = {}
	local pad, width = I.PAD, I.W - 2 * I.PAD
	local y = -34

	d.head = Text(d, "GameFontNormalLarge", width)
	d.head:SetText(L.INTRO_HEAD)
	y = Place(d.head, pad, y, 6)
	d.text = Text(d, "GameFontHighlight", width)
	d.text:SetText(L.INTRO_TEXT)
	y = Place(d.text, pad, y, 14)

	if M.IsActive("auto") then
		d.autoHead = Text(d, "GameFontNormal", width)
		d.autoHead:SetText(L.INTRO_AUTO_HEAD)
		y = Place(d.autoHead, pad, y, 2)
		d.autoSub = Text(d, "GameFontDisableSmall", width)
		d.autoSub:SetText(L.INTRO_AUTO_SUB)
		y = Place(d.autoSub, pad, y, 8)
		for _, key in ipairs(I.SWITCHES) do
			y = Switch(key, y)
		end
		y = y - 8
	end

	if M.IsActive("questwatch") then
		d.trackerHead = Text(d, "GameFontNormal", width)
		d.trackerHead:SetText(L.OPT_TRACKER)
		y = Place(d.trackerHead, pad, y, 6)
		local dd = CreateFrame("DropdownButton", nil, d, "WowStyle1DropdownTemplate")
		dd:SetWidth(240)
		dd:SetPoint("TOPLEFT", d, "TOPLEFT", pad + 32, y)
		dd:SetupMenu(TrackerMenu)
		d.tracker = dd
		y = y - 30
		d.trackerLine = Text(d, "GameFontHighlightSmall", width - 32)
		d.trackerLine:SetText(L.INTRO_TRACKER)
		y = Place(d.trackerLine, pad + 32, y, 14)
	end

	d.quietIcon = d:CreateTexture(nil, "ARTWORK")
	d.quietIcon:SetSize(15, 15)
	d.quietIcon:SetTexture("Interface\\FriendsFrame\\StatusIcon-DnD")
	d.quietIcon:SetPoint("TOPLEFT", d, "TOPLEFT", pad + 6, y)
	d.quiet = Text(d, "GameFontHighlightSmall", width - 32)
	y = Place(d.quiet, pad + 32, y, 14)

	d.bug = Text(d, "GameFontHighlight", width)
	d.bug:SetText(L.INTRO_BUG)
	y = Place(d.bug, pad, y, 6)
	d.link = ns.CreateLinkBox(d, 220, function()
		d:Hide()
	end)
	d.link:SetPoint("TOPLEFT", d, "TOPLEFT", pad + 4, y)
	d.copy = Text(d, "GameFontDisableSmall", width - 240)
	d.copy:SetText(L.INTRO_COPY)
	d.copy:SetPoint("LEFT", d.link, "RIGHT", 10, 0)
	y = y - 34

	d.foot = Text(d, "GameFontDisableSmall", width - 150)
	d.foot:SetText(L.INTRO_FOOT)
	d.foot:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", pad, 16)
	d.go = CreateFrame("Button", nil, d, "UIPanelButtonTemplate")
	d.go:SetSize(130, 24)
	d.go:SetText(L.INTRO_GO)
	d.go:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -pad, 12)
	d.go:SetScript("OnClick", function()
		d:Hide()
	end)

	d:SetSize(I.W, -y + 44)
	-- cross, Escape, the button or any other hide: apply what the window shows
	d:SetScript("OnHide", function()
		Guard.Call("intro", I.Closed)
	end)
	d:Hide()
	I.frame = d
end

-- Fill the window with the saved values.
local function Fill()
	local db = UI.DB()
	for _, key in ipairs(I.SWITCHES) do
		shown[key] = db[key] == true
		if d.checks[key] then
			d.checks[key]:SetChecked(shown[key])
		end
	end
	shown.tracker = db.tracker
	if d.tracker and d.tracker.GenerateMenu then
		d.tracker:GenerateMenu()
	end
	local Q = ns.Quiet
	local button = Q and Q.Button and Q.Button.frame
	local atChat = button ~= nil and button:IsVisible() == true
	d.quiet:SetText(atChat and L.INTRO_QUIET or L.INTRO_QUIET_MENU)
	if Q and Q.Button and Q.Button.Hint then
		Q.Button.Hint(true)
	end
end

-- The window closed: apply what it showed, mark the version as seen, stop the glow.
function I.Closed()
	local db = UI.DB()
	for _, key in ipairs(I.SWITCHES) do
		if shown[key] ~= nil and shown[key] ~= db[key] then
			UI.Set(key, shown[key])
		end
	end
	if shown.tracker and shown.tracker ~= db.tracker then
		UI.Set("tracker", shown.tracker)
	end
	I.Seen()
	local Q = ns.Quiet
	if Q and Q.Button and Q.Button.Hint then
		Q.Button.Hint(false)
	end
end

-- Open the window; never in a fight (it waits for the fight's end).
function I.Open()
	UI.OutOfCombat("intro", function()
		if not M.IsActive("intro") then
			return
		end
		if not d then
			Build()
		end
		if d:IsShown() then
			return
		end
		Fill()
		d:Show()
	end)
end

ns.Commands.intro = function()
	I.Open()
end

M.Define("intro", {
	requires = {
		funcs = { "GetServerTime", "CreateFrame", "C_Timer.After" },
		events = { "PLAYER_ENTERING_WORLD" },
	},
	events = {
		PLAYER_ENTERING_WORLD = function(_, _, isInitialLogin)
			if isInitialLogin and I.Login() then
				C_Timer.After(I.DELAY, Guard.Wrap("intro", I.Open))
			end
		end,
	},
})
