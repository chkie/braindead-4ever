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

-- UI/Quiet.lua: module "quiet", the quiet mode (version 1). Toggle() is the click of the player's button:
-- On: the game's "do not disturb" status with our text (C_ChatInfo.SendChatMessage(text, "DND"), what /dnd
-- does, Shared/SlashCommands.lua, Forever 1.60.1; only from the click, which is a key press); whispers,
-- Battle.net whispers, guild and public channels are hidden with a chat filter, which also keeps the whisper
-- sound off (Blizzard plays it only for a message that passes the filters, Mainline/ChatFrameOverrides.lua);
-- every sender gets at most one answer per quiet time, from the game's status or, without it, from the addon;
-- group invitations are declined at once (DeclineGroup, as Blizzard's dialog does). Party, raid, instance,
-- say, yell and system messages stay. A message whose fields the client keeps secret never reaches an addon
-- filter and stays visible.
-- Off: one chat line with the number of hidden messages and declined invitations and a link that writes the
-- kept messages into the chat (at most KEEP).
local _, ns = ...
local L = ns.L
local M, U = ns.Modules, ns.Util

local Q = {
	KEEP = 50, -- messages kept for reading after the quiet time (chosen value)
	HIDDEN = {
		CHAT_MSG_WHISPER = "whisper",
		CHAT_MSG_BN_WHISPER = "bnet",
		CHAT_MSG_GUILD = "guild",
		CHAT_MSG_OFFICER = "guild",
		CHAT_MSG_CHANNEL = "channel",
	},
	LINK = "addon:Braindead4Ever:quiet",
}
ns.Quiet = Q

-- state (BraindeadForeverCharDB.quiet, so a /reload does not end a quiet time):
-- { on, ownStatus, count, invites, kept = { { kind, sender, text } }, answered = { [sender] = true } }.
-- Looked up on every use: the collector may create the per-character table after this module started.
local lastLine -- the last chat line counted (one event per line, filters run once per chat frame)

local function Store()
	if type(BraindeadForeverCharDB) ~= "table" then
		BraindeadForeverCharDB = {}
	end
	local s = BraindeadForeverCharDB.quiet
	if type(s) ~= "table" then
		s = { on = false }
		BraindeadForeverCharDB.quiet = s
	end
	-- saved data is checked before use: a damaged field starts empty
	s.count = type(s.count) == "number" and s.count or 0
	s.invites = type(s.invites) == "number" and s.invites or 0
	s.kept = type(s.kept) == "table" and s.kept or {}
	s.answered = type(s.answered) == "table" and s.answered or {}
	return s
end

local function Plain(...)
	for i = 1, select("#", ...) do
		if U.IsSecret((select(i, ...))) then
			return false
		end
	end
	return true
end

function Q.IsOn()
	return M.IsActive("quiet") and Store().on == true
end

-- Chat filter: hide the message while quiet (true ends Blizzard's processing before the line and the sound).
-- A module switched off by an error shows everything again.
local function Filter()
	return Q.IsOn()
end

-- Chat sends are refused while the client's chat lockdown holds (C_ChatInfo.InChatMessagingLockdown,
-- ChatInfoDocumentation); the sender then gets the answer with a later message.
local function Locked()
	local f = M.Optional("C_ChatInfo.InChatMessagingLockdown")
	return f ~= nil and f() == true
end

local function Answer(st, kind, sender, bnID)
	local key = kind == "bnet" and ("bn:" .. tostring(U.Num(bnID))) or sender
	if st.answered[key] or Locked() then
		return
	end
	if kind == "whisper" then
		st.answered[key] = true
		if UnitIsDND("player") == true then
			return -- the game answers with the status text
		end
		C_ChatInfo.SendChatMessage(L.QUIET_REPLY, "WHISPER", nil, sender)
	elseif kind == "bnet" and U.Num(bnID) then
		-- C_BattleNet.SendWhisper; BNSendWhisper only exists with the deprecation fallbacks (Deprecated_BattleNet.lua)
		local send = M.Optional("C_BattleNet.SendWhisper") or M.Optional("BNSendWhisper")
		if send then
			st.answered[key] = true
			send(bnID, L.QUIET_REPLY)
		end
	end
end

-- A hidden message arrived (own event frame: once per message).
function Q.Message(event, text, sender, lineID, bnID)
	local kind = Q.HIDDEN[event]
	if not (kind and Q.IsOn() and Plain(text, sender, lineID, bnID)) then
		return
	end
	if lineID and lineID == lastLine then
		return
	end
	lastLine = lineID
	local st = Store()
	st.count = st.count + 1
	sender = U.Str(sender) or "?"
	if #st.kept < Q.KEEP then
		st.kept[#st.kept + 1] = { kind, sender, U.Str(text) or "" }
	end
	if kind == "whisper" or kind == "bnet" then
		Answer(st, kind, sender, bnID)
	end
end

function Q.Invite(name)
	if not Q.IsOn() then
		return
	end
	DeclineGroup()
	local st = Store()
	st.invites = st.invites + 1
	if Plain(name) and #st.kept < Q.KEEP then
		st.kept[#st.kept + 1] = { "invite", U.Str(name) or "?", "" }
	end
end

local function Summary(st)
	local link = ("|cff71d5ff|H%s|h[%s]|h|r"):format(Q.LINK, L.QUIET_READ)
	print(L.QUIET_SUMMARY:format(L.TITLE, st.count, st.invites) .. (#st.kept > 0 and (" " .. link) or ""))
end

-- The link of the summary: write the kept messages into the chat.
function Q.Read()
	local st = Store()
	if st.on or type(st.kept) ~= "table" then
		return
	end
	for _, m in ipairs(st.kept) do
		if type(m) == "table" then
			local kind, sender, text = tostring(m[1]), tostring(m[2]), tostring(m[3] or "")
			if kind == "invite" then
				print(L.QUIET_LINE_INVITE:format(sender))
			else
				print(L.QUIET_LINE:format(L["QUIET_KIND_" .. kind:upper()] or kind, sender, text))
			end
		end
	end
	if st.count + st.invites > #st.kept then
		print(L.QUIET_MORE:format(st.count + st.invites - #st.kept))
	end
end

-- The button: quiet on or off. Must run in the player's click (SendChatMessage "DND").
function Q.Toggle()
	if not M.IsActive("quiet") then
		return
	end
	local st = Store()
	if not st.on then
		st.on, st.count, st.invites, st.kept, st.answered = true, 0, 0, {}, {}
		st.ownStatus = false
		if UnitIsDND("player") ~= true then
			C_ChatInfo.SendChatMessage(L.QUIET_STATUS, "DND")
			st.ownStatus = true
		end
		print(L.QUIET_ON:format(L.TITLE))
	else
		st.on = false
		if st.ownStatus and UnitIsDND("player") == true then
			C_ChatInfo.SendChatMessage("", "DND") -- the same call again ends the status
		end
		st.ownStatus = false
		Summary(st)
	end
	if Q.Button and Q.Button.Update then
		Q.Button.Update()
	end
end

local function Init()
	if Store().on == true then -- a quiet time from before the reload or the last login goes on
		print(L.QUIET_STILL:format(L.TITLE))
	end
	for event in pairs(Q.HIDDEN) do
		ChatFrameUtil.AddMessageEventFilter(event, Filter)
	end
	if EventRegistry and EventRegistry.RegisterCallback then
		EventRegistry:RegisterCallback("SetItemRef", function(_, link)
			if type(link) == "string" and link:find(Q.LINK, 1, true) == 1 then
				Q.Read()
			end
		end, Q)
	end
end

local function OnChat(_, event, text, sender, ...)
	local lineID = select(9, ...) -- arg11
	local bnID = select(11, ...) -- arg13
	Q.Message(event, text, sender, lineID, bnID)
end

M.Define("quiet", {
	requires = {
		funcs = { "C_ChatInfo.SendChatMessage", "ChatFrameUtil.AddMessageEventFilter", "UnitIsDND", "DeclineGroup" },
		events = {
			"CHAT_MSG_WHISPER",
			"CHAT_MSG_GUILD",
			"CHAT_MSG_OFFICER",
			"CHAT_MSG_CHANNEL",
			"PARTY_INVITE_REQUEST",
		},
	},
	optional = {
		funcs = {
			"C_BattleNet.SendWhisper",
			"BNSendWhisper",
			"C_ChatInfo.InChatMessagingLockdown",
		},
		events = { "CHAT_MSG_BN_WHISPER" },
	},
	init = Init,
	events = {
		CHAT_MSG_WHISPER = OnChat,
		CHAT_MSG_BN_WHISPER = OnChat,
		CHAT_MSG_GUILD = OnChat,
		CHAT_MSG_OFFICER = OnChat,
		CHAT_MSG_CHANNEL = OnChat,
		PARTY_INVITE_REQUEST = function(_, _, name)
			Q.Invite(name)
		end,
	},
})

-- The button (module "quietbutton", the chosen place of the design draft): in Blizzard's button column at the chat,
-- above the chat menu button, built like Blizzard's channel button (VoiceToggleButtonTemplate in
-- Blizzard_VoiceToggleButton, forever: 27x26, atlases chatframe-button-up/down/highlight, icon 15x15 pushed by
-- -1/-2). The icon is Blizzard's "do not disturb" mark of the friends list (FRIENDS_TEXTURE_DND, Camelot). Off:
-- desaturated; on: in colour with Blizzard's alert glow of the chat buttons, without the blinking. The column
-- belongs to ChatFrame1 (FloatingChatFrame.xml), follows the chat to either side and stays visible while
-- docked; Blizzard hides it in the gamepad UI, and so the button. Where it would cover a voice button (a small
-- chat in a voice channel) it stays hidden; the right-click menu of the addon is the second way in every case.
local B = { W = 27, H = 26, ICON = 15, GAP = 2, ICON_FILE = "Interface\\FriendsFrame\\StatusIcon-DnD" }
Q.Button = B

-- The lowest shown button at the top of the column (channel, deafen, mute), or nil.
local function LowestTop()
	local low
	for _, name in ipairs({
		"ChatFrameChannelButton",
		"ChatFrameToggleVoiceDeafenButton",
		"ChatFrameToggleVoiceMuteButton",
	}) do
		local f = _G[name]
		if f and f:IsShown() then
			local b = U.Num(f:GetBottom())
			if b and (not low or b < low) then
				low = b
			end
		end
	end
	return low
end

-- Show the button only where it has room: its top lies GAP + H above the menu button.
function B.Layout()
	local btn, menu = B.frame, _G.ChatFrameMenuButton
	if not btn then
		return
	end
	local top, low = U.Num(menu:GetTop()), LowestTop()
	local room = not (top and low) or top + B.GAP + B.H <= low
	btn:SetShown(room)
end

function B.Update()
	local btn = B.frame
	if not btn then
		return
	end
	local on = Q.IsOn()
	btn.icon:SetDesaturated(not on)
	btn.icon:SetAlpha(on and 1 or 0.75)
	btn.glow:SetShown(on)
end

-- The introduction window points the player to the button: Blizzard's alert glow of the chat buttons,
-- blinking as on the channel button (FloatingChatFrameVoiceChat.xml: 1 s in, 1 s out), while it is open.
local hint -- the glow texture with its animation, made on first use

function B.Hint(on)
	local btn = B.frame
	if not btn then
		return
	end
	if not hint then
		local t = btn:CreateTexture(nil, "OVERLAY")
		t:SetAtlas("chatframe-button-highlightalert", true)
		t:SetPoint("CENTER")
		t:SetBlendMode("ADD")
		local g = t:CreateAnimationGroup()
		g:SetLooping("REPEAT")
		local a = g:CreateAnimation("Alpha")
		a:SetFromAlpha(0)
		a:SetToAlpha(1)
		a:SetDuration(1)
		a:SetOrder(1)
		local b = g:CreateAnimation("Alpha")
		b:SetFromAlpha(1)
		b:SetToAlpha(0)
		b:SetDuration(1)
		b:SetOrder(2)
		B.hintAnim, B.hint = g, t
		hint = t -- only when complete, so a failed build is tried again
	end
	hint:SetShown(on)
	if on then
		B.hintAnim:Play()
	else
		B.hintAnim:Stop()
	end
	B.hinting = on
end

function B.Tooltip(owner)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetText(L.QUIET_TITLE, 1, 1, 1)
	GameTooltip:AddLine(Q.IsOn() and L.QUIET_TIP_ON or L.QUIET_TIP_OFF, 1, 0.82, 0, true)
	GameTooltip:Show()
end

local function Build()
	local column, menu = _G.ChatFrame1ButtonFrame, _G.ChatFrameMenuButton
	if not (column and menu) then
		return -- a chat addon replaced Blizzard's column: the menu entry stays
	end
	local btn = CreateFrame("Button", nil, column)
	B.frame = btn
	btn:SetSize(B.W, B.H)
	btn:SetFrameStrata("MEDIUM")
	btn:SetPoint("BOTTOM", menu, "TOP", 0, B.GAP)
	btn:SetNormalAtlas("chatframe-button-up")
	btn:SetPushedAtlas("chatframe-button-down")
	btn:SetHighlightAtlas("chatframe-button-highlight")
	btn.icon = btn:CreateTexture(nil, "ARTWORK")
	btn.icon:SetSize(B.ICON, B.ICON)
	btn.icon:SetPoint("CENTER")
	btn.icon:SetTexture(B.ICON_FILE)
	btn.glow = btn:CreateTexture(nil, "OVERLAY")
	btn.glow:SetAtlas("chatframe-button-highlightalert", true)
	btn.glow:SetPoint("CENTER")
	btn.glow:SetBlendMode("ADD")
	btn:SetScript("OnMouseDown", function(self)
		self.icon:SetPoint("CENTER", -1, -2)
	end)
	btn:SetScript("OnMouseUp", function(self)
		self.icon:SetPoint("CENTER")
	end)
	btn:SetScript("OnClick", function(self)
		ns.Guard.Call("quietbutton", Q.Toggle)
		B.Update()
		if GameTooltip:IsOwned(self) then
			B.Tooltip(self)
		end
	end)
	btn:SetScript("OnEnter", B.Tooltip)
	btn:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	-- room check: the column changes height with the chat, the voice buttons come and go
	column:HookScript("OnSizeChanged", B.Layout)
	for _, name in ipairs({ "ChatFrameToggleVoiceDeafenButton", "ChatFrameToggleVoiceMuteButton" }) do
		local f = _G[name]
		if f then
			f:HookScript("OnShow", B.Layout)
			f:HookScript("OnHide", B.Layout)
		end
	end
	B.Update()
	B.Layout()
end

M.Define("quietbutton", {
	requires = { funcs = { "CreateFrame" }, events = { "PLAYER_ENTERING_WORLD" } },
	init = function()
		if M.IsActive("quiet") then
			Build()
		end
	end,
	events = {
		PLAYER_ENTERING_WORLD = function()
			B.Layout()
		end,
	},
})
