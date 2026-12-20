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

-- UI/QuestItem.lua: module "questitem" (M8), the quest item button of the step window. When a quest of
-- the current step has a quest item (GetQuestLogSpecialItemInfo; shown like Blizzard's quest tracker:
-- an item, and the quest not complete or the item kept for complete quests, QuestUtil.
-- QuestShowsItemByIndex), the window shows a button with its icon, charges, cooldown and the range dot
-- of Blizzard's tracker (QuestObjectiveItemButtonTemplate and QuestObjectiveItemButtonMixin,
-- Blizzard_ObjectiveTrackerShared.xml/.lua, wow-ui-source forever 1.60.1). A click or the key binding
-- "Use quest item" (Bindings.xml, CLICK binding) uses the item through a secure action button with
-- type "item" (brain chapter 05 §5 and §9, Muster B); UseQuestLogSpecialItem stays Blizzard's.
-- Combat rule (brain chapter 05 §3): the button is protected, so its attribute, place, size and
-- visibility change only out of combat (UI.OutOfCombat, one job, the last state wins); in a fight the
-- item set last stays usable. It hangs on UIParent, never on the step window: out of combat it is
-- anchored to the window, and when a fight starts (PLAYER_REGEN_DISABLED, before the lockdown) it is
-- pinned to the same spot on UIParent. Otherwise the window would become protected with it (a frame a
-- protected frame is anchored to may not move, size or hide in a fight) and could not lay out its text.
-- Icon, count, cooldown and range dot are no protected changes and follow at any time.
-- Format 2: up to three buttons, one per item of the shown rows that the character has
-- in the bags, at the right of its row: the current step's items first (the key binding uses the first
-- button), then those of the companion steps in the order of their rows. An item comes from Blizzard
-- (quest item of a quest of the step) or from a use element of the step; the hearthstone and equipment
-- steps get none.
local _, ns = ...
local L, UI, T, U, R = ns.L, ns.UI, ns.Theme, ns.Util, ns.Routes
local M, Guard = ns.Modules, ns.Guard
local V = R.VERB

local QI = {
	NAME = "BraindeadForeverQuestItemButton",
	SIZE = 26, -- QuestObjectiveItemButtonTemplate
	RING = 42, -- the frame atlas as Blizzard draws it (NormalTexture 42x42)
	GAP = 4, -- between the ring and the step text
	RANGE_EVERY = 0.2, -- TOOLTIP_UPDATE_TIME (Blizzard_SharedXML/SharedConstants.lua forever)
	DARK = 0.4, -- icon while the item cools down (QuestObjectiveItemButtonMixin:UpdateCooldown)
}
QI.BINDING = "CLICK " .. QI.NAME .. ":LeftButton"
-- Room the step text leaves at the right: button, the ring's overhang, gap.
QI.ROOM = QI.SIZE + (QI.RING - QI.SIZE) / 2 + QI.GAP
ns.QuestItem = QI

-- Name on Blizzard's key binding page, set when the file loads (UI/Bindings.lua does the same).
_G["BINDING_NAME_" .. QI.BINDING] = L.BINDING_QUESTITEM

QI.MAX = 3 -- buttons at most: the items of the current step first, then those of its companions
QI.HEARTHSTONE = 6948

local slots = {} -- one per button: { i, B, applied = item held, attached, anchor = { top, x, scale } }
QI.slots = slots
local demo -- developer preview: a fixed item, no attribute
local wanted -- what the buttons should hold, from the last layout (QI.RoomFor)

local function Window()
	local sf = ns.StepFrame
	return sf and sf.frame and M.IsActive("window") and sf or nil
end

-- Is the step window up? Paused or switched off by key, the buttons go too.
local function Visible()
	local sf = Window()
	return sf ~= nil and not UI.Paused() and not sf.hidden
end

-- Blizzard's quest item of quest q, shown as the tracker shows it; nil without one.
local function Special(q)
	local idx = U.Num(C_QuestLog.GetLogIndexForQuestID(q))
	if not idx then
		return nil
	end
	local link, icon, charges, always = GetQuestLogSpecialItemInfo(idx)
	link = U.Str(link)
	local id = link and tonumber(link:match("item:(%d+)"))
	if id and (always == true or not C_QuestLog.IsComplete(q)) then
		return { quest = q, id = id, link = link, icon = icon, charges = U.Num(charges) }
	end
	return nil
end

-- The item of a use element (format 2) while the character has it in the bags; nil otherwise.
local function Bag(id)
	local count = C_Item and C_Item.GetItemCount and U.Num(C_Item.GetItemCount(id)) or nil
	if not count or count < 1 then
		return nil
	end
	local icon = C_Item.GetItemIconByID and C_Item.GetItemIconByID(id) or nil
	return { id = id, icon = icon or 134400, charges = count, bag = true }
end

-- The quest items of a step in its order: Blizzard's items of its quests, then the items of its use
-- elements in the bags. None for an equipment step (equip element or gear condition), never the hearthstone.
function QI.Items(info)
	local out, seen = {}, {}
	local step = info and info.step
	if not step or info.gear then
		return out
	end
	for _, el in ipairs(step) do
		if el[1] == V.EQUIP then
			return out
		end
	end
	local function add(it)
		if it and it.id ~= QI.HEARTHSTONE and not seen[it.id] then
			seen[it.id] = true
			out[#out + 1] = it
		end
	end
	for _, el in ipairs(step) do
		local v = el[1]
		if v == V.ACCEPT or v == V.COMPLETE or v == V.TURNIN then
			add(Special(el[2]))
		end
	end
	for _, el in ipairs(step) do
		if el[1] == V.USE then
			add(Bag(el[2]))
		end
	end
	return out
end

-- The first quest item of a step, nil without one.
function QI.Find(info)
	return QI.Items(info)[1]
end

-- What the buttons should hold now: up to MAX items, the current step's first (the key binding uses the
-- first button), then those of the companion steps in the order of their rows; an item only once. Each
-- carries key (its step) and col (its place in the row, from the right); list.cur is the current step.
local function Want()
	local out, seen = {}, {}
	if not Visible() then
		return out
	end
	if demo then
		out[1] = demo
		return out
	end
	local cur = ns.Connect.Current()
	if not cur then
		return out
	end
	out.cur = cur.key
	local rows = { cur }
	for _, c in ipairs(cur.companions or {}) do
		rows[#rows + 1] = c
	end
	for _, info in ipairs(rows) do
		local col = 0
		for _, it in ipairs(QI.Items(info)) do
			if #out < QI.MAX and not seen[it.id] then
				seen[it.id] = true
				col = col + 1
				it.key, it.col = info.key, col
				out[#out + 1] = it
			end
		end
	end
	return out
end

local function Same(key, other, cur)
	return (key or cur) == (other or cur)
end

-- Room a row leaves at its right for its buttons (UI/StepFrame.lua lays out with it): the buttons wanted
-- for its step or still standing there (in a fight they stay until the fight ends). key nil: the current
-- step, asked first in every layout; the rows of the companions use that answer.
function QI.RoomFor(key)
	if not slots[1] or not M.IsActive("questitem") then
		return 0
	end
	if key == nil or not wanted then
		wanted = Want()
	end
	local cur = wanted.cur
	local n = 0
	for _, w in ipairs(wanted) do
		if Same(w.key, key, cur) then
			n = math.max(n, w.col or 1)
		end
	end
	for _, sl in ipairs(slots) do
		local a = sl.applied
		if a and sl.B:IsShown() and Same(a.key, key, cur) then
			n = math.max(n, a.col or 1)
		end
	end
	return n * QI.ROOM
end

function QI.Room()
	return QI.RoomFor(nil)
end

-- Place of a button in the window: top of its row (+1 like the check box) and its offset from the right.
local function Pos(w, cur, sf)
	local top
	if Same(w.key, nil, cur) then
		top = QI.top or (sf.HEADER + 10)
	else
		top = sf.ItemTops and sf.ItemTops()[w.key]
	end
	if not top then
		return nil
	end
	return top + 1, -(sf.RIGHT + ((w.col or 1) - 1) * QI.ROOM)
end

-- Log index of the quest whose Blizzard item a button holds, nil for a bag item or when it left the log.
local function Index(sl)
	local a = sl.applied
	local q = a and not a.bag and a.quest
	return q and U.Num(C_QuestLog.GetLogIndexForQuestID(q)) or nil
end

local function SetRGB(region, color, r, g, b)
	if color and color.GetRGB then
		region:SetVertexColor(color:GetRGB())
	else
		region:SetVertexColor(r, g, b)
	end
end

local function Each(fn, sl)
	if sl then
		fn(sl)
		return
	end
	for _, s in ipairs(slots) do
		if s.applied then
			fn(s)
		end
	end
end

-- Key text of the binding on the first button, or Blizzard's range dot (ActionButtonMixin:UpdateHotkeys).
local function HotKey(sl)
	local text
	if sl.i == 1 then
		local key = GetBindingKey(QI.BINDING)
		-- (key, 1) as Blizzard's action buttons call it (Blizzard_ActionBar/Shared/ActionButton.lua forever);
		-- the pinned annotations know only (key, prefix, abbreviate)
		---@diagnostic disable-next-line: param-type-mismatch
		text = key and U.Str(GetBindingText(key, 1)) or nil
		QI.keyText = text
	end
	sl.keyText = text
	sl.B.hotkey:SetText(text or RANGE_INDICATOR or L.BULLET)
end

function QI.HotKey(sl)
	Each(HotKey, sl)
end

-- Range like Blizzard's tracker: IsQuestLogSpecialItemInRange 0 = too far (red), 1 = in range, nil =
-- the item has no range; a bag item asks C_Item.IsItemInRange with the target. Asked only out of combat:
-- whether addon code may call them in a fight is open (probe check qitem.range, brain chapter 05 §4); in
-- a fight the dot goes and a key text stays in its normal color. Colorblind mode adds a second channel:
-- the icon turns gray while too far (design rule B3).
local function Range(sl)
	local a = sl.applied
	if not a then
		return
	end
	local B = sl.B
	local valid
	if demo then
		valid = demo.range
	elseif not InCombatLockdown() then
		local idx = Index(sl)
		if idx then
			valid = U.Num(IsQuestLogSpecialItemInRange(idx))
		elseif a.bag and C_Item and C_Item.IsItemInRange then
			local r = C_Item.IsItemInRange(a.id, "target")
			valid = r == true and 1 or r == false and 0 or nil
		end
	end
	if sl.i == 1 then
		QI.range = valid
	end
	local far = valid == 0
	if sl.keyText then
		B.hotkey:Show()
		if far then
			SetRGB(B.hotkey, RED_FONT_COLOR, 1, 0.1, 0.1)
		else
			SetRGB(B.hotkey, ACTIONBAR_HOTKEY_FONT_COLOR, 0.6, 0.6, 0.6)
		end
	elseif valid == nil then
		B.hotkey:Hide()
	else
		B.hotkey:Show()
		if far then
			SetRGB(B.hotkey, RED_FONT_COLOR, 1, 0.1, 0.1)
		else
			B.hotkey:SetVertexColor(0.6, 0.6, 0.6)
		end
	end
	B.icon:SetDesaturated(far and T.Colorblind() or false)
end

function QI.Range(sl)
	Each(Range, sl)
end

-- Cooldown (QuestObjectiveItemButtonMixin:UpdateCooldown); a bag item through C_Container.GetItemCooldown.
local function Cooldown(sl)
	local a = sl.applied
	if not a then
		return
	end
	local B = sl.B
	local start, duration, enable
	if not demo then
		local idx = Index(sl)
		if idx then
			start, duration, enable = GetQuestLogSpecialItemCooldown(idx)
		elseif a.bag and C_Container and C_Container.GetItemCooldown then
			start, duration, enable = C_Container.GetItemCooldown(a.id)
		end
	end
	start, duration, enable = U.Num(start), U.Num(duration), U.Num(enable) or enable
	if start and duration then
		if type(CooldownFrame_Set) == "function" then
			CooldownFrame_Set(B.cooldown, start, duration, enable)
		else
			B.cooldown:SetCooldown(start, duration)
		end
		local dark = duration > 0 and (enable == 0 or enable == false)
		local v = dark and QI.DARK or 1
		B.icon:SetVertexColor(v, v, v)
	else
		B.cooldown:Clear()
		B.icon:SetVertexColor(1, 1, 1)
	end
end

function QI.Cooldown(sl)
	Each(Cooldown, sl)
end

-- Icon, charges, key text, cooldown and range of the item a button holds. No protected call.
local function Paint(sl)
	local a = sl.applied
	if not a then
		return
	end
	local B = sl.B
	B.icon:SetTexture(a.icon)
	local n = a.charges
	if n and n > 1 then
		B.count:SetText(n)
		B.count:Show()
	else
		B.count:Hide()
	end
	HotKey(sl)
	Cooldown(sl)
	Range(sl)
end

function QI.Paint(sl)
	Each(Paint, sl)
end

-- Out of combat only (UI.OutOfCombat): item attribute, place at its row, scale, visibility of every button.
function QI.Apply()
	if not slots[1] or not QI.ready then
		return
	end
	local w = Want()
	local sf = Window()
	for i, sl in ipairs(slots) do
		local B, want = sl.B, w[i]
		local item = (want and want.id and not want.demo) and ("item:" .. want.id) or nil
		if B:GetAttribute("item") ~= item then
			B:SetAttribute("item", item) -- nil when empty: no click uses an old item
		end
		sl.applied = want
		local top, x
		if want and sf then
			top, x = Pos(want, w.cur, sf)
		end
		if not (top and sf) then
			B:Hide()
			B:ClearAllPoints() -- a hidden button anchored to the window would still bind it in a fight
			sl.attached, sl.anchor = false, {}
		else
			local W = sf.frame
			local scale = W:GetScale() or 1
			local an = sl.anchor
			if not sl.attached or an.top ~= top or an.x ~= x or an.scale ~= scale then
				B:SetScale(scale)
				B:ClearAllPoints()
				B:SetPoint("TOPRIGHT", W, "TOPRIGHT", x, -top)
				sl.anchor = { top = top, x = x, scale = scale }
				sl.attached = true
			end
			B:Show()
			Paint(sl)
		end
	end
end

-- A fight starts (PLAYER_REGEN_DISABLED, before the lockdown): the buttons keep their spots but are
-- pinned to UIParent, so the step window stays free to lay out in the fight.
function QI.Detach()
	for _, sl in ipairs(slots) do
		if sl.attached then
			local B = sl.B
			sl.attached = false
			local l, r, t = UI.Rect(B)
			local k = (B:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
			B:ClearAllPoints()
			if l and r and t and k > 0 then
				B:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", r / k, t / k)
			else
				B:Hide() -- no rectangle yet: better gone than at a wrong place for the whole fight
			end
		end
	end
end

-- Called by the step window after every layout and refresh; top = top of the current step.
function QI.Follow(top)
	if not slots[1] then
		return
	end
	if top then
		QI.top = top
	end
	local w = wanted or Want()
	wanted = nil
	local sf = Window()
	local scale = sf and sf.frame:GetScale()
	local need = false
	for i, sl in ipairs(slots) do
		local want, held = w[i], sl.applied
		local top1, x
		if want and sf then
			top1, x = Pos(want, w.cur, sf)
		end
		local an = sl.anchor
		local moved = sl.attached and (an.top ~= top1 or an.x ~= x or an.scale ~= scale)
		if
			(want and want.id) ~= (held and held.id)
			or (want ~= nil) ~= sl.B:IsShown()
			or moved
			or (want and not sl.attached)
		then
			need = true
		end
	end
	if need then
		UI.OutOfCombat("questitem", QI.Apply)
	end
	QI.Paint()
end

-- Developer preview (Probe/Preview.lua): a fixed icon without an item attribute; nil ends it.
function QI.SetDemo(d)
	demo = d and {
		demo = true,
		id = 0,
		icon = d.icon,
		charges = d.charges,
		range = d.range,
	} or nil
	UI.OutOfCombat("questitem", QI.Apply)
end

local function Tooltip(sl)
	GameTooltip:SetOwner(sl.B, "ANCHOR_LEFT")
	local idx = Index(sl)
	local a = sl.applied
	if idx and GameTooltip.SetQuestLogSpecialItem then
		GameTooltip:SetQuestLogSpecialItem(idx)
	elseif a and a.link then
		GameTooltip:SetHyperlink(a.link)
	elseif a and a.id and a.id > 0 then
		GameTooltip:SetHyperlink("item:" .. a.id)
	end
	GameTooltip:Show()
end

local function BuildOne(i)
	local B = CreateFrame("Button", i == 1 and QI.NAME or (QI.NAME .. i), UIParent, "SecureActionButtonTemplate")
	local sl = { i = i, B = B, attached = false, anchor = {} }
	slots[i] = sl
	B:SetFrameStrata("MEDIUM")
	B.icon = B:CreateTexture(nil, "BORDER")
	B.icon:SetAllPoints()
	B.ring = B:CreateTexture(nil, "OVERLAY")
	B.ring:SetSize(QI.RING, QI.RING)
	B.ring:SetPoint("CENTER")
	T.SetAtlas(B.ring, "questitem")
	B.hotkey = B:CreateFontString(nil, "ARTWORK", "NumberFontNormalSmallGray")
	B.hotkey:SetJustifyH("LEFT")
	B.hotkey:SetSize(29, 10)
	B.hotkey:SetPoint("TOPRIGHT", B, "TOPRIGHT", 16, -2)
	B.count = B:CreateFontString(nil, "ARTWORK", "NumberFontNormal")
	B.count:SetJustifyH("RIGHT")
	B.count:SetPoint("BOTTOMRIGHT", B, "BOTTOMRIGHT", -3, 2)
	B.count:Hide()
	B.cooldown = CreateFrame("Cooldown", nil, B, "CooldownFrameTemplate")
	B.cooldown:SetAllPoints()
	B:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	B:SetScript("OnEnter", function()
		Tooltip(sl)
	end)
	B:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	sl.acc = 0
	B:SetScript("OnUpdate", function(_, elapsed) -- only while shown
		sl.acc = sl.acc + elapsed
		if sl.acc >= QI.RANGE_EVERY then
			sl.acc = 0
			Guard.Call("questitem", Range, sl)
		end
	end)
end

local function Build()
	for i = 1, QI.MAX do
		BuildOne(i)
	end
	QI.button = slots[1].B
	QI.Poke = function() -- next frame asks the range again (new target)
		for _, sl in ipairs(slots) do
			sl.acc = QI.RANGE_EVERY
		end
	end
end

-- Protected set-up of the buttons, out of combat (a login in a fight waits for its end).
local function Setup()
	for _, sl in ipairs(slots) do
		local B = sl.B
		B:SetSize(QI.SIZE, QI.SIZE)
		B:RegisterForClicks("AnyUp", "AnyDown") -- a key binding fires on key down (ActionButtonUseKeyDown)
		B:SetAttribute("type", "item")
		B:Hide()
	end
	QI.ready = true
	QI.Apply()
end

local function Init()
	demo, wanted = nil, nil
	for i = #slots, 1, -1 do
		slots[i] = nil
	end
	Build()
	UI.OutOfCombat("questitemSetup", Setup)
	UI.OnChange("combat", QI, function(_, _, fighting)
		if fighting then
			QI.Detach()
		else
			UI.OutOfCombat("questitem", QI.Apply)
		end
	end)
	for _, key in ipairs({ "paused", "scale" }) do
		UI.OnChange(key, QI, function()
			UI.OutOfCombat("questitem", QI.Apply)
		end)
	end
end

M.Define("questitem", {
	requires = {
		funcs = {
			"GetQuestLogSpecialItemInfo",
			"GetQuestLogSpecialItemCooldown",
			"IsQuestLogSpecialItemInRange",
			"C_QuestLog.GetLogIndexForQuestID",
			"C_QuestLog.IsComplete",
			"InCombatLockdown",
			"GetBindingKey",
			"GetBindingText",
		},
		events = { "BAG_UPDATE_COOLDOWN", "PLAYER_TARGET_CHANGED", "UPDATE_BINDINGS" },
	},
	optional = {
		funcs = {
			"CooldownFrame_Set",
			"C_Item.GetItemCount",
			"C_Item.GetItemIconByID",
			"C_Item.IsItemInRange",
			"C_Container.GetItemCooldown",
		},
	},
	init = Init,
	disable = function()
		UI.OutOfCombat("questitem", function()
			for _, sl in ipairs(slots) do
				sl.B:SetAttribute("item", nil)
				sl.B:Hide()
				sl.applied = nil
			end
		end)
	end,
	events = {
		BAG_UPDATE_COOLDOWN = function()
			QI.Cooldown()
		end,
		PLAYER_TARGET_CHANGED = function()
			if QI.Poke then
				QI.Poke()
			end
		end,
		UPDATE_BINDINGS = function()
			QI.HotKey()
			QI.Range()
		end,
	},
})
