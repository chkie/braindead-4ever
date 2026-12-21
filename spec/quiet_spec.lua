-- SPDX-License-Identifier: GPL-3.0-or-later
-- Quiet mode (UI/Quiet.lua): the player's click switches it on and off. On: the game's "do not disturb" status
-- with our text; whispers, Battle.net whispers, guild, officer and public channels hidden and counted; every
-- sender answered at most once, by the game's status or, without it, by the addon; group invitations declined.
-- Party, say and system messages stay. Off: one line with the numbers and a link that writes the kept messages
-- into the chat. Without the click nothing changes.
local wow = require("spec.helpers.wow")
local S = require("spec.helpers.uisession")

local LINK = "addon:Braindead4Ever:quiet"

-- CHAT_MSG_* arguments as the client sends them: text, sender, ..., lineID (11), guid (12), bnSenderID (13).
local line = 0
local function msg(event, text, sender, bnID)
	line = line + 1
	return wow.chat(event, text, sender, "", "", "", "", 0, 0, "", 0, line, "Player-1-0001", bnID or 0)
end

local function click(ns)
	wow.pressing = true
	ns.Quiet.Toggle()
	wow.pressing = false
end

local function linesOf(W, chatType)
	local out = {}
	for _, l in ipairs(W.chat) do
		if l.chatType == chatType then
			out[#out + 1] = l
		end
	end
	return out
end

describe("quiet mode", function()
	local ns, W

	before_each(function()
		ns = S.login({ char = {} })
		W = wow.world
		wow.printed = {}
	end)

	it("changes nothing without the click", function()
		assert.is_true(msg("CHAT_MSG_WHISPER", "hi", "Ana-Realm"))
		assert.is_true(msg("CHAT_MSG_GUILD", "hello", "Bo-Realm"))
		wow.fire("PARTY_INVITE_REQUEST", "Cy-Realm")
		assert.equal(0, W.declined)
		assert.equal(0, #W.chat)
	end)

	it("sets the game's status with our text in the click and says so", function()
		click(ns)
		local dnd = linesOf(W, "DND")
		assert.equal(1, #dnd)
		assert.equal(ns.L.QUIET_STATUS, dnd[1].msg)
		assert.is_true(dnd[1].press)
		assert.is_true(W.dnd)
		assert.matches("quiet mode on", wow.output(), 1, true)
	end)

	it("hides whispers, Battle.net, guild, officer and channels and keeps party, say and system", function()
		click(ns)
		assert.is_false(msg("CHAT_MSG_WHISPER", "w", "Ana-Realm"))
		assert.is_false(msg("CHAT_MSG_BN_WHISPER", "b", "|Kq1|k", 7))
		assert.is_false(msg("CHAT_MSG_GUILD", "g", "Bo-Realm"))
		assert.is_false(msg("CHAT_MSG_OFFICER", "o", "Bo-Realm"))
		assert.is_false(msg("CHAT_MSG_CHANNEL", "c", "Dee-Realm"))
		assert.is_true(msg("CHAT_MSG_PARTY", "p", "Eli-Realm"))
		assert.is_true(msg("CHAT_MSG_SAY", "s", "Eli-Realm"))
		assert.is_true(msg("CHAT_MSG_SYSTEM", "x", ""))
		assert.equal(5, BraindeadForeverCharDB.quiet.count)
	end)

	it("lets the game answer while its status is on", function()
		click(ns)
		msg("CHAT_MSG_WHISPER", "w", "Ana-Realm")
		assert.equal(0, #linesOf(W, "WHISPER"))
	end)

	it("answers each sender once when the game's status cannot be set", function()
		W.dndRefused = true
		click(ns)
		assert.is_false(W.dnd)
		msg("CHAT_MSG_WHISPER", "1", "Ana-Realm")
		msg("CHAT_MSG_WHISPER", "2", "Ana-Realm")
		msg("CHAT_MSG_WHISPER", "3", "Bo-Realm")
		msg("CHAT_MSG_BN_WHISPER", "4", "|Kq1|k", 7)
		msg("CHAT_MSG_BN_WHISPER", "5", "|Kq1|k", 7)
		local w = linesOf(W, "WHISPER")
		assert.equal(2, #w)
		assert.equal("Ana-Realm", w[1].target)
		assert.equal("Bo-Realm", w[2].target)
		assert.equal(ns.L.QUIET_REPLY, w[1].msg)
		assert.equal(1, #W.bnSent)
		assert.equal(7, W.bnSent[1].id)
	end)

	it("answers a sender with a later message when the chat lockdown held the first", function()
		W.dndRefused = true
		click(ns)
		W.lockdown = true
		msg("CHAT_MSG_WHISPER", "1", "Ana-Realm")
		assert.equal(0, #linesOf(W, "WHISPER"))
		W.lockdown = false
		msg("CHAT_MSG_WHISPER", "2", "Ana-Realm")
		assert.equal(1, #linesOf(W, "WHISPER"))
	end)

	it("declines group invitations and counts them", function()
		click(ns)
		wow.fire("PARTY_INVITE_REQUEST", "Cy-Realm")
		assert.equal(1, W.declined)
		assert.equal(1, BraindeadForeverCharDB.quiet.invites)
	end)

	it("ends the status, says the numbers and writes the kept messages on the link", function()
		click(ns)
		msg("CHAT_MSG_WHISPER", "see you", "Ana-Realm")
		msg("CHAT_MSG_GUILD", "raid tonight", "Bo-Realm")
		wow.fire("PARTY_INVITE_REQUEST", "Cy-Realm")
		EventRegistry:TriggerEvent("SetItemRef", LINK, "[Read]", "LeftButton")
		assert.not_matches("see you", wow.output(), 1, true) -- nothing to read while quiet
		wow.printed = {}
		click(ns)
		assert.is_false(W.dnd)
		assert.equal(2, #linesOf(W, "DND"))
		local out = wow.output()
		assert.matches("Messages: 2, declined invitations: 1.", out, 1, true)
		assert.matches("|H" .. LINK .. "|h", out, 1, true)
		EventRegistry:TriggerEvent("SetItemRef", LINK, "[Read]", "LeftButton")
		out = wow.output()
		assert.matches("[Whisper] Ana-Realm: see you", out, 1, true)
		assert.matches("[Guild] Bo-Realm: raid tonight", out, 1, true)
		assert.matches("[Invitation] Cy-Realm", out, 1, true)
		assert.is_true(msg("CHAT_MSG_WHISPER", "back?", "Ana-Realm"))
		wow.fire("PARTY_INVITE_REQUEST", "Cy-Realm")
		assert.equal(1, W.declined)
	end)

	it("leaves a status the player set himself", function()
		W.dnd = true
		click(ns)
		click(ns)
		assert.equal(0, #linesOf(W, "DND"))
		assert.is_true(W.dnd)
	end)

	it("keeps at most 50 messages and counts the rest", function()
		click(ns)
		for i = 1, 55 do
			msg("CHAT_MSG_CHANNEL", "m" .. i, "Dee-Realm")
		end
		click(ns)
		wow.printed = {}
		EventRegistry:TriggerEvent("SetItemRef", LINK, "[Read]", "LeftButton")
		local out = wow.output()
		assert.matches("m50", out, 1, true)
		assert.not_matches("m51", out, 1, true)
		assert.matches("5 more were not kept.", out, 1, true)
	end)

	it("counts a message once although several chat windows filter it", function()
		click(ns)
		line = line + 1
		wow.fire("CHAT_MSG_WHISPER", "w", "Ana-Realm", "", "", "", "", 0, 0, "", 0, line, "Player-1-0001", 0)
		wow.fire("CHAT_MSG_WHISPER", "w", "Ana-Realm", "", "", "", "", 0, 0, "", 0, line, "Player-1-0001", 0)
		assert.equal(1, BraindeadForeverCharDB.quiet.count)
	end)

	it("does not count a message the client keeps secret", function()
		click(ns)
		msg("CHAT_MSG_WHISPER", wow.SECRET, wow.SECRET)
		assert.equal(0, BraindeadForeverCharDB.quiet.count)
	end)

	it("shows everything again when the module is switched off by an error", function()
		click(ns)
		ns.Modules.Disable("quiet", "test")
		assert.is_true(msg("CHAT_MSG_WHISPER", "w", "Ana-Realm"))
	end)
end)

describe("quiet mode after a reload", function()
	it("goes on and says so", function()
		local ns = S.login({ char = { quiet = { on = true, count = 3, invites = 0, kept = {}, answered = {} } } })
		assert.matches("quiet mode is still on", wow.output(), 1, true)
		assert.is_false(wow.chat("CHAT_MSG_WHISPER", "w", "Ana-Realm", "", "", "", "", 0, 0, "", 0, 9001, "", 0))
		assert.equal(4, BraindeadForeverCharDB.quiet.count)
		assert.is_true(ns.Quiet.IsOn())
	end)

	it("starts damaged saved fields empty", function()
		local ns = S.login({ char = { quiet = { on = true, count = "x", kept = 5, answered = false } } })
		assert.is_false(wow.chat("CHAT_MSG_WHISPER", "w", "Ana-Realm", "", "", "", "", 0, 0, "", 0, 9002, "", 0))
		assert.equal(1, BraindeadForeverCharDB.quiet.count)
		wow.pressing = true
		ns.Quiet.Toggle()
		wow.pressing = false
		assert.matches("Messages: 1, declined invitations: 0.", wow.output(), 1, true)
	end)

	it("starts without saved character data", function()
		local ns = S.login({})
		wow.pressing = true
		ns.Quiet.Toggle()
		wow.pressing = false
		assert.is_true(ns.Quiet.IsOn())
		assert.is_table(BraindeadForeverCharDB.quiet)
	end)
end)

describe("quiet mode button at the chat", function()
	local ns, W, btn

	before_each(function()
		ns = S.login({ char = {} })
		W = wow.world
		btn = ns.Quiet.Button.frame
	end)

	it("sits in Blizzard's chat column above the chat menu button, built like the channel button", function()
		assert.is_table(btn)
		assert.equal(_G.ChatFrame1ButtonFrame, btn.parent)
		local point, rel, relPoint, x, y = btn:GetPoint(1)
		assert.same({ "BOTTOM", _G.ChatFrameMenuButton, "TOP", 0, 2 }, { point, rel, relPoint, x, y })
		assert.equal(27, btn:GetWidth())
		assert.equal(26, btn:GetHeight())
		assert.is_true(btn:IsShown())
		-- Blizzard's anchors stay as they are
		assert.is_nil(rawget(_G.ChatFrameMenuButton, "points"))
		assert.is_nil(rawget(_G.ChatFrameChannelButton, "points"))
	end)

	it("shows the state: grey when off, in colour with the glow when on", function()
		assert.is_true(btn.icon.desaturated)
		assert.is_false(btn.glow:IsShown())
		wow.pressing = true
		btn:Click()
		wow.pressing = false
		assert.is_true(ns.Quiet.IsOn())
		assert.is_false(btn.icon.desaturated)
		assert.is_true(btn.glow:IsShown())
		assert.equal(1, #W.chat) -- the status line of /dnd, in the click
		assert.is_true(W.chat[1].press)
	end)

	it("hides where it would cover a voice button and comes back when there is room", function()
		_G.ChatFrameMenuButton.top = 300 -- small chat: 300 + 2 + 26 lies above the mute button's bottom (318)
		_G.ChatFrameToggleVoiceDeafenButton:Show()
		_G.ChatFrameToggleVoiceMuteButton:Show()
		assert.is_false(btn:IsShown())
		_G.ChatFrameToggleVoiceMuteButton:Hide()
		_G.ChatFrameToggleVoiceDeafenButton:Hide()
		assert.is_true(btn:IsShown())
		_G.ChatFrameMenuButton.top = 360
		_G.ChatFrame1ButtonFrame.scripts.OnSizeChanged(_G.ChatFrame1ButtonFrame)
		assert.is_false(btn:IsShown())
	end)

	it("offers quiet mode in the right-click menu as well", function()
		local entry
		for _, e in ipairs(ns.Menu.Entries()) do
			if e.id == "quiet" then
				entry = e
			end
		end
		assert.is_table(entry)
		assert.is_false(entry.get())
		entry.set()
		assert.is_true(entry.get())
		assert.is_false(btn.icon.desaturated)
	end)
end)

describe("quiet mode without Blizzard's chat column", function()
	it("builds no button and keeps the menu entry", function()
		local ns = S.login({
			char = {},
			before = function()
				_G.ChatFrameMenuButton = nil -- a chat addon replaced the column
			end,
		})
		assert.is_nil(ns.Quiet.Button.frame)
		assert.equal("on", ns.Modules.state.quietbutton)
		local found = false
		for _, e in ipairs(ns.Menu.Entries()) do
			found = found or e.id == "quiet"
		end
		assert.is_true(found)
	end)
end)
