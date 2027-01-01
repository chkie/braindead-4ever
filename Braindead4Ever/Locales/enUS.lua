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

-- Locales/enUS.lua: English texts, also the fallback for every other client language.
-- Loads first. Other locale files only overwrite keys; a missing key falls back to its own name.
local _, ns = ...

local L = setmetatable({}, {
	__index = function(_, key)
		return key
	end,
})
ns.L = L

-- Display name; the folder and TOC name (addonName) is Braindead4Ever.
L.TITLE = "Braindead 4ever"

-- Module states as shown by /bd4 status
L.STATE_planned = "planned"
L.STATE_on = "on"
L.STATE_off = "off"
L.STATE_error = "error"
L.STATE_disabled = "disabled"

-- Reasons why a module is not running
L.WHY_FLAG = "turned off"
L.WHY_SAFE_MODE = "safe mode"
L.WHY_MISSING_API = "missing %s"
L.WHY_MISSING_EVENT = "missing event %s"
L.WHY_INIT = "start failed"
L.WHY_ERROR_BURST = "%d errors in %d s"
L.WHY_BLOCKED = "the game blocked %s"

-- Chat messages
L.MSG_MODULE_DISABLED = "%s: module %s turned off (%s). Everything else keeps running. /%s status"
L.MSG_SAFE_MODE_AUTO = "%s: failed to start cleanly twice, safe mode is on. /%s safe off"
L.MSG_NOT_LOADED = "%s: not loaded yet"
L.MSG_SAFE_MODE_SET = "%s: safe mode %s, takes effect after /reload"
L.MSG_FLAG_SET = "%s: %s %s, takes effect after /reload"
L.WORD_ON = "on"
L.WORD_OFF = "off"

-- Slash command extras
L.MSG_FLAG_MANDATORY = "%s: %s is part of the addon and cannot be turned off"
L.MSG_AFTER_COMBAT = "Braindead 4ever: try again after combat"

-- Copy window
L.COPY_STATUS = "%d characters. Press Ctrl+C to copy."
L.COPY_DONE = "Copied."
L.COPY_COUNT = "%d characters."
L.COPY_PROMPT = "Press Ctrl+C to copy (Cmd+C on a Mac)."

-- Export
L.EXPORT_TITLE = "Braindead 4ever: share data"
L.EXPORT_MORE = "More data waiting: type /bdexport again after pasting."
L.EXPORT_COPIED = "Braindead 4ever: copied. Paste it with Ctrl+V in the #exports channel on our Discord."
L.EXPORT_COPIED_MORE =
	"Braindead 4ever: copied. Paste it with Ctrl+V in the #exports channel on our Discord, then type /bdexport again for the rest."
L.EXPORT_NOTHING = "Braindead 4ever: no new data to share yet"
L.EXPORT_FAILED = "Braindead 4ever: export failed (%s)"
L.EXPORT_OFF = "Braindead 4ever: the data collector is not running, see /bd4 status"
L.ERR_COLLECT_NEWER = "data from a newer addon version, recording stays off and the data is kept"

-- Report a problem
L.REPORT_TITLE = "Braindead 4ever: report a problem"
L.REPORT_WHERE = "Post this text in #bug-reports on our Discord:"
L.REPORT_OFF = "%s: problem reporting is not running, see /bd4 status"

-- Developer probe
L.PROBE_TITLE = "Braindead 4ever probe"
L.PROBE_RUN_DONE = "%s probe: %d checks saved. /bd4 probe report shows them; /reload writes them to disk."
L.PROBE_STATUS_SET = "%s probe: status set"
L.PROBE_UNKNOWN = "%s probe: unknown id or status"
L.PROBE_USAGE = "%s probe: run [label] | report | check <id> | status <id> planned|built|verified|blocked"

-- Data-dependent values (prerequisites nobody has confirmed yet) before enough observations
L.STATUS_COLLECTING = "collecting data"

-- Interface (Welle 5, design v2). Wording of the approved design where it has one.
-- Step window
L.QUOTE = "“%s”"
L.QUEST_FALLBACK = "Quest %d"
L.ITEM_FALLBACK = "Item %d"
L.ZONE_FALLBACK = "?"
L.JOIN = ", "
-- Separator between parts of a line and the bullet of the next steps: "•" (U+2022) is in every client
-- font; "·" is missing in the Cyrillic one (spec/locale_glyphs_spec.lua).
L.SEP = " • "
L.BULLET = "•"
L.LIST_AND = " and "
L.HEADER = "Step %d/%d • %s"
L.WINDOW_VERSION = "Version %s"
L.DETAIL = "%s • %s"
L.DETAIL_DIST = "%s away"
-- A plain space: the Chinese client font ARKai_T has no U+00A0 and English is every client's fallback
L.NBSP = " "
L.STEP_ACCEPT = "Accept %s"
L.STEP_ACCEPT_FROM = "Accept %s from %s" -- quest, giver NPC in the client's language (M4)
L.STEP_COMPLETE = "Complete %s"
L.STEP_OBJECTIVE = "%s: %s"
L.STEP_TURNIN = "Turn in %s"
L.STEP_TURNIN_TO = "Turn in %s to %s"
L.STEP_COLLECT = "Collect %d %s"
L.STEP_HS = "Use your hearthstone"
L.STEP_SETHOME = "Set your hearthstone at the inn"
L.STEP_FP = "Get the flight path"
L.STEP_TRAIN = "Learn new skills at your trainer"
L.STEP_SETHOME_AT = "Set your hearthstone with %s at the inn"
L.STEP_PLACE = "%s (%s)"
L.STEP_FP_AT = "Get the %s flight path from %s"
L.STEP_FP_NODE = "Get the %s flight path"
L.STEP_TRAIN_AT = "Learn new skills from %s"
L.STEP_XP = "Reach level %d"
L.STEP_GOTO = "Go to the marked spot"
-- format 2 (version 1); the wording of the route texts comes with the texts of the route
L.STEP_XP_PTS = "Reach level %d and %d XP"
L.STEP_LEARN = "Learn %s"
L.STEP_USE = "Use %s"
L.STEP_CAST = "Cast %s"
L.STEP_VENDOR = "Visit the vendor"
L.STEP_VENDOR_AT = "Visit %s"
L.STEP_DESTROY = "Destroy %s"
L.STEP_ABANDON = "Abandon %s"
L.STEP_BANK_TAKE = "Take from the bank: %s"
L.STEP_BANK_PUT = "Store in the bank: %s"
L.STEP_EQUIP = "Equip %s"
L.STEP_STABLE = "Stable your pet"
L.STEP_DEATHSKIP = "Die on purpose and release your spirit to the graveyard"
L.STEP_DIALOG = "Talk to the NPC"
L.STEP_DIALOG_AT = "Talk to %s"
L.STEP_KILL = "Defeat %s"
L.STEP_SCAN = "Look out for %s"
L.STEP_TIMER = "Wait %d seconds"
L.STEP_AREA = "Go to %s"
L.STEP_FLY = "Fly to the next flight point"
L.STEP_FLY_TO = "Fly to %s"
L.STEP_FLY_TIME = "%s (flight time %s)"
L.STEP_SKILL = "Raise %s to %d"
L.STEP_REP = "%s: reach %s"
L.STEP_CHOOSE = "Choose how to go on"
L.SPELL_FALLBACK = "Spell %d"
L.SKILL_FALLBACK = "Skill %d"
L.FACTION_FALLBACK = "Faction %d"
L.NPC_FALLBACK = "the NPC"
L.MOB_FALLBACK = "the enemy"
L.DUNGEON_ASK = "%s: do the dungeon?"
L.DUNGEON_ASK_AHEAD = "%s: do the dungeon? You are %d levels ahead of the route."
L.DUNGEON_ASK_BEHIND = "%s: do the dungeon? You are %d levels behind the route."
L.LEVEL_BEHIND =
	"You are level %d, but the route expects level %d here. Run a dungeon at your level and do its quests, and use XP buffs."
L.LEVEL_AHEAD =
	"You are level %d, but the route expects level %d here. Skip dungeons or only take the dungeon quests you need, and do not use XP buffs, or the route's quests will turn grey."
L.DUNGEON_WITH = "With dungeon"
L.DUNGEON_WITHOUT = "Without"
L.TRIVIAL_1 = "%s is grey now: abandon it in your quest log."
L.TRIVIAL_N = "%s are grey now: abandon them in your quest log."
L.TRAVEL_WALK = "Walk to %s"
L.TRAVEL_FLY = "Fly to %s"
L.TRAVEL_BOAT = "Take the boat to %s"
L.TRAVEL_ZEPPELIN = "Take the zeppelin to %s"
L.TRAVEL_AIRSHIP = "Take the airship to %s"
L.TRAVEL_TRAM = "Take the tram to %s"
L.TRAVEL_PORTAL = "Take the portal to %s"
L.TRAVEL_HEARTH = "Hearth to %s"
L.ARRIVE_HEAD = "Next section: %s. %s"
L.ARRIVE_FLY = "Fly to %s from the flight master"
L.ARRIVE_FLY_FROM = "Fly from %s to %s"
L.ARRIVE_FLY_TO = "Fly to %s from the flight master"
L.ARRIVE_CROSS = "Travel from here to %s"
L.DONE_MARK = " (done)"
L.ABOUT = "about %s"
L.XP_LEVEL = "Level %s"
L.XP_TOGO = "%s %s to go"
L.XP_STEP = "this step +%s %s"
L.REACH = "The route falls short of %s by about %s XP, roughly %s level-%s enemies."
L.REACH_NEXT =
	"The route does not give enough XP for the next zone. You are about %s XP short, roughly %s level-%s enemies."
L.FLIGHT_TO = "Flight to %s"
L.FLIGHT = "In flight"
L.FLIGHT_LEFT = "%s left"
L.FLIGHT_LANDING = "landing any moment"
L.DANGER = "Enemies up to level %d roam here. Follow the arrow, it leads you past them."
L.DANGER_TASK = "Enemies up to level %d roam here."
L.LEGACY_NEXT = "Buy %s in the Legacy window (unspent points: %d)"
-- Tooltip of the XP line (Welle 5b): planned level here against the character's, quests skipped earlier
L.TT_XP_TITLE = "Level"
L.TT_PLAN_LEVEL = "Planned level at this step: %d"
L.TT_OWN_LEVEL = "Your level: %d, %s"
L.DEV_ON = "as planned"
L.DEV_ABOVE_1 = "1 level above the plan"
L.DEV_ABOVE_N = "%d levels above the plan"
L.DEV_BELOW_1 = "1 level below the plan"
L.DEV_BELOW_N = "%d levels below the plan"
L.TT_EARLIER_1 = "1 quest skipped earlier:"
L.TT_EARLIER_N = "%d quests skipped earlier:"
L.TT_MORE = "and %d more"
L.TIME_HM = "%d h %d min"
L.TIME_M = "%d min"
L.TIME_LESS = "under 1 min"
L.TT_CHAIN = "Follow-up quests: %s"
-- Quest abandoned, skip and postpone
L.ABANDONED_0 = "You abandoned %s."
L.ABANDONED_1 = "You abandoned %s. 1 follow-up quest depends on it."
L.ABANDONED_N = "You abandoned %s. %d follow-up quests depend on it."
L.REACCEPT = "Accept again"
L.SKIP_FOLLOW = "Skip with follow-ups"
L.SKIP = "Skip"
L.SKIP_ASK = "Skip %s? These follow-up quests are skipped too:"
L.SKIPPED_0 = "%s skipped. Route recalculated."
L.NOT_OFFERED = "%s is not available here yet. The route moves on and comes back to it once it is."
L.SKIPPED_1 = "%s and 1 follow-up quest skipped. Route recalculated."
L.SKIPPED_N = "%s and %d follow-up quests skipped. Route recalculated."
L.LATER_0 = "%s postponed. It comes back at the next zone change."
L.LATER_1 = "%s and 1 follow-up quest postponed. They come back at the next zone change."
L.LATER_N = "%s and %d follow-up quests postponed. They come back at the next zone change."
L.LATER_SKIP_ASK =
	"Postpone %s? It belongs to your class quest and comes back at the next zone change, with these follow-up quests:"
-- Replanning (Welle 7)
L.OVER_ASK = "You are %d levels above the plan. Adjust the route?"
L.ADJUST = "Adjust"
L.KEEP_ROUTE = "Keep route"
L.ADJUSTED_1 = "1 quest left out: its turn-in would give less than 80% of its full XP."
L.ADJUSTED_N = "%d quests left out: their turn-in would give less than 80%% of their full XP."
L.SWITCH_ASK = "%s fits your level better (planned from level %d). Go there next?"
L.SWITCH_GAIN = "About %s faster."
L.SWITCH_GO = "Go there"
-- Class quests (KQ-1105): announced at the detour, postponed ones come back at the next zone change
L.CLASS_ASK = "Class quest: travel to %s. Do it now or later?"
L.CLASS_NOW = "Now"
L.READY_ASK_NPC = "Your class quest %s is available now: %s in %s. Do it now or later?"
L.READY_ASK = "Your class quest %s is available now, in %s. Do it now or later?"
L.CLASS_LATER = "Later"
L.LATER_ASK_1 = "1 postponed class quest is waiting. Do it now?"
L.LATER_ASK_N = "%d postponed class quests are waiting. Do them now?"
-- Optional quests (owner 2026-11-10, Camping 101)
L.OPT_ASK_1 = "Profession quest: fit it in now or do it on your own?"
L.OPT_ASK_N = "%d profession quests: fit them in now or do them on your own?"
L.OPT_NOW = "Fit in"
L.OPT_OWN = "On my own"
L.OPT_LEFT_1 = "Profession quest left out."
L.OPT_LEFT_N = "%d profession quests left out."
-- Status line
L.STATUS_SAFE = "Safe mode: only the core is running"
L.STATUS_MODULE_OFF = "Module %s turned off, see /bd4 status"
L.STATUS_NO_ROUTE = "No route for this race and class yet"
L.STATUS_END = "End of the route reached"
L.STATUS_END_MORE = "End of the route reached. Routes from level %d onward are coming in future updates."
L.STATUS_INSTANCE = "No arrow inside instances"
L.STATUS_CONTINENT = "No arrow: the destination is on another continent"
-- Origin tooltip and "provisional" symbol
L.TT_STEP = "Step %d of %d"
L.TT_ORIGIN = "Where the data comes from"
L.TT_LINE = "%s: %s, %s"
L.TT_GIVER = "Quest giver"
L.TT_OBJECTIVE = "Objective"
L.TT_TURNIN = "Turn-in"
L.TT_ITEM = "Item"
L.TT_PLACE = "Location"
L.TT_TRAVEL = "Travel"
L.TT_LEVEL = "Level"
L.TT_HINT = "Hint"
L.SRC_OPEN = "open game data"
L.SRC_OWN = "our own measurements"
L.SRC_PLAN = "route plan"
L.ST_UNCONFIRMED = "unconfirmed"
L.ST_CONFIRMED = "confirmed"
L.PROV_TITLE = "Provisional"
L.PROV_TEXT = "Not enough of our own runs for this section yet (%d). Source: %s."
-- Right-click menu
L.UNDO = "Undo"
L.UNDO_ACTION = "Undo: %s"
L.ACT_check = "checked off %s"
L.ACT_skip = "skipped %s"
L.ACT_skipquest = "skipped %s"
L.ACT_reaccept = "accepted %s again"
L.ACT_back = "step back"
L.ACT_adjust = "route adjusted"
L.ACT_switch = "zone switched"
L.ACT_later = "postponed %s"
L.ACT_takelater = "resumed postponed class quests"
L.ACT_optional = "profession quests left out"
L.MENU_SKIP = "Skip step"
L.MENU_BACK = "Previous step"
L.MENU_ARROW = "Show arrow"
L.MENU_MINI = "Mini view"
L.MENU_REPORT = "Report a problem"
L.MENU_SETTINGS = "Settings"
L.MENU_PAUSE = "Pause guidance"
L.MENU_RESUME = "Resume guidance"
-- Key bindings (Bindings.xml)
L.BINDING_TOGGLE = "Guidance on/off"
L.BINDING_CHECK = "Check off step"
L.BINDING_SKIP = "Skip step"
L.BINDING_BACK = "Step back"
L.BINDING_WINDOW = "Step window on/off"
L.BINDING_MINI = "Mini view"
L.BINDING_QUESTITEM = "Use quest item" -- the quest item button (M8)
-- Arrow
L.BEHIND = "behind you"
-- Positions (Edit Mode)
L.EDIT_WINDOW = "Braindead 4ever: step window"
L.EDIT_ARROW = "Braindead 4ever: arrow"
L.EDITMODE_HINT =
	"Drag the step window by its header, the arrow with Shift held, or move both in Edit Mode: game menu (Esc), %s"
-- Minimap button
L.MM_LEFT_PAUSE = "Left-click: pause guidance"
L.MM_LEFT_RESUME = "Left-click: resume guidance"
L.MM_RIGHT = "Right-click: menu"
-- Settings
L.PERCENT = "%d%%"
L.SEC_BASICS = "Basics"
L.SEC_SETUP = "Setup"
L.OPT_SCOPE = "Detail level"
L.TIP_SCOPE = "Sets several display options at once; you can change individual settings under Display afterwards."
L.SCOPE_MINIMAL = "Minimal"
L.SCOPE_STANDARD = "Standard"
L.SCOPE_FULL = "Detailed"
L.TIP_SCOPE_MINIMAL = "Only the current step and the arrow."
L.TIP_SCOPE_STANDARD = "Current step, the next three and map pins."
L.TIP_SCOPE_FULL = "Map pins on the minimap as well."
L.OPT_ARROW = "Show arrow"
L.TIP_ARROW = "Shows the direction to the next destination at the top of the screen."
L.OPT_SCALE = "Size (step window and arrow)"
L.TIP_SCALE = "Enlarges the step window, arrow and text together."
L.OPT_SOUND = "Sound on completed step"
L.TIP_SOUND = "Plays a quiet game sound when a step is done."
L.OPT_AUTO = "Automate route quests"
L.TIP_AUTO =
	"Accepts and hands in route quests when you talk to the NPC, and takes a reward only when there is no choice; hold Shift to pause it."
L.BTN_POSITION_LABEL = "Windows"
L.BTN_POSITION = "Position"
L.TIP_BTN_POSITION =
	"Drag the step window by its header and the arrow with Shift held, or move both in Blizzard's Edit Mode."
L.PAGE_DISPLAY = "Display"
L.OPT_AHEAD = "Show steps ahead"
L.TIP_AHEAD =
	"This many upcoming steps appear dimmed below the current one, and dragging the window's lower right corner changes the number too."
L.OPT_BGALPHA = "Background opacity"
L.TIP_BGALPHA = "Sets how dark the step window background is."
L.OPT_DIM = "Dim in combat"
L.TIP_DIM = "Dims the step window to 60% during combat."
L.OPT_TRACKER = "Blizzard's quest tracker"
L.TIP_TRACKER =
	"Picks the quests Blizzard's quest tracker shows; quests you track stay, your old tracking returns with Unchanged or a pause."
L.TRACKER_keep = "Unchanged"
L.TRACKER_route = "Only quests of the route"
L.TRACKER_hide = "Hidden"
L.TIP_TRACKER_keep = "Braindead 4ever leaves the quest tracker as you set it."
L.TIP_TRACKER_route =
	"The tracker follows the quests of the route; other quests leave it unless you track them. Quest areas on the minimap show only for tracked quests."
L.TIP_TRACKER_hide =
	"Blizzard's quest tracker stays hidden while Braindead 4ever guides you, and the step window takes its place."
L.OPT_LOCK = "Lock window"
L.TIP_LOCK = "Keeps the step window in place when you drag its header; Edit Mode still moves it."
L.BTN_RESET_LABEL = "Position"
L.BTN_RESET = "Reset"
L.TIP_BTN_RESET = "Moves the step window and arrow back to their starting position and size."
L.PAGE_NAV = "Arrow and Map"
L.OPT_ARRIVAL = "Arrival distance"
L.TIP_ARRIVAL = "A destination counts as reached within this distance."
L.OPT_PINS = "Show map pins"
L.TIP_PINS = "Marks quest givers, objectives and turn-ins on the world map."
L.OPT_MINIPINS = "Also show on minimap"
L.TIP_MINIPINS = "Shows the same pins on the minimap too and requires “Show map pins”."
L.OPT_BLIZZNAV = "Use Blizzard navigation"
L.TIP_BLIZZNAV = "Uses Blizzard's on-screen navigation and hides the Braindead 4ever arrow while it is on."
L.OPT_MMBUTTON = "Show minimap button"
L.TIP_MMBUTTON = "Shows the Braindead 4ever button at the edge of the minimap."
L.OPT_TOMTOM = "Send the destination to TomTom"
L.TIP_TOMTOM = "Passes the current destination to TomTom as a waypoint, so TomTom's arrow can lead the way as well."
L.PAGE_A11Y = "Accessibility"
L.PAGE_AUTO = "Automation"
L.OPT_AUTOFLY = "Take the route's flight"
L.TIP_AUTOFLY = "When the current step is a flight, takes it as soon as you open the flight map; hold Shift to stop it."
L.OPT_AUTOVENDOR = "Sell junk and repair"
L.TIP_AUTOVENDOR =
	"During a merchant step, sells your grey items and repairs your gear at that merchant; hold Shift to stop it."
L.OPT_AUTOHOME = "Set the hearthstone"
L.OPT_AUTOBANK = "Store and take bank items"
L.TIP_AUTOBANK = "At the bank during a bank step, moves exactly that step's items in or out; hold Shift to stop it."
L.MSG_BANK_PUT = "%s: stored in the bank: %s."
L.MSG_BANK_TAKE = "%s: taken from the bank: %s."
L.MSG_BANK_ROOM = "%s: not enough free slots, nothing moved: %s."
L.MSG_BANK_MISSING = "%s: not in the bank: %s."
-- Introduction window (UI/Intro.lua)
L.INTRO_HEAD = "Trust the guide and just play."
L.INTRO_TEXT =
	"Braindead 4ever takes you from 1 to 60 as fast and as simply as possible. Some steps may look odd or pointless at first. Keep playing, they make sense later."
L.INTRO_BUG = "If you still run into a bug, tell us on our Discord right away. No need to be formal."
L.INTRO_AUTO_HEAD = "Automation"
L.INTRO_AUTO = "Accepts and hands in route quests at the NPC, and takes a reward only when there is no choice."
L.INTRO_AUTO_SUB = "All of these are off at first. Hold Shift to stop the automation at any time."
L.INTRO_AUTOFLY = "Takes off as soon as you open the flight map and the flight is next."
L.INTRO_AUTOVENDOR = "Sells junk and repairs at the merchant the route sends you to. You do the buying yourself."
L.INTRO_AUTOHOME = "Sets your hearthstone at the innkeeper the route names."
L.INTRO_AUTOBANK = "Stores or takes exactly the items the bank step names."
L.INTRO_TRACKER =
	"When it's hidden, the step window takes its place. “Only quests of the route” keeps it on screen with just the route's quests."
L.INTRO_QUIET =
	"Quiet mode: the glowing button next to the chat window hides whispers, guild and channels and declines group invitations."
L.INTRO_QUIET_MENU =
	"Quiet mode: switch it on in the step window's right-click menu to hide whispers, guild and channels and decline group invitations."
L.INTRO_COPY = "Click it, then press Ctrl+C."
L.INTRO_FOOT = "You can change all of this later in the settings."
L.INTRO_GO = "Let's go"
L.BTN_INTRO_LABEL = "Introduction"
L.BTN_INTRO = "Show"
L.TIP_BTN_INTRO = "Shows the window from your first start again."
-- Quiet mode (UI/Quiet.lua)
L.QUIET_STATUS = "Quiet mode while leveling, I'll read messages later."
L.QUIET_REPLY = "I'm in quiet mode while leveling and will read your message later."
L.QUIET_ON = "%s: quiet mode on. Whispers, guild and channels are hidden, group invitations are declined."
L.QUIET_SUMMARY = "%s: quiet mode off. Messages: %d, declined invitations: %d."
L.QUIET_STILL = "%s: quiet mode is still on."
L.MENU_QUIET = "Quiet mode"
L.QUIET_TITLE = "Quiet mode"
L.QUIET_TIP_OFF = "Hides whispers, guild and channels and declines group invitations. Click to switch on."
L.QUIET_TIP_ON = "On: whispers, guild and channels are hidden. Click to switch off and see what came in."
L.QUIET_READ = "Read"
L.QUIET_LINE = "[%s] %s: %s"
L.QUIET_LINE_INVITE = "[Invitation] %s"
L.QUIET_MORE = "Not kept: %d more."
L.QUIET_KIND_WHISPER = "Whisper"
L.QUIET_KIND_BNET = "Battle.net"
L.QUIET_KIND_GUILD = "Guild"
L.QUIET_KIND_CHANNEL = "Channel"
L.TIP_AUTOHOME =
	"During a hearthstone step, picks the hearthstone option at the innkeeper and confirms the new home; hold Shift to stop it."
L.OPT_TEXTSIZE = "Follow Blizzard text size"
L.TIP_TEXTSIZE = "Matches the text to the text size from the game settings."
L.PAGE_CREDITS = "Credits"
L.CREDITS_LICENSE = "Free software under the GNU General Public License 3.0, without warranty."
L.CREDITS_SOURCES_TITLE = "Data sources"
L.CREDITS_SOURCES =
	"Quest and map data from open game data projects. Credits and licenses: see the NOTICE file in the addon folder."
L.CREDITS_LIBS_TITLE = "Libraries"
L.CREDITS_LIBS = "Braindead 4ever embeds no libraries."
L.CREDITS_DISCORD = "Discord:"
L.CREDITS_TRADEMARK =
	"Not affiliated with Blizzard Entertainment. World of Warcraft, Warcraft and Blizzard Entertainment are trademarks or registered trademarks of Blizzard Entertainment, Inc. in the U.S. and/or other countries."
L.STATUS_HOME = "  hearthstone: gossip line %s, confirmation %s"
L.HOME_WHY_NONE = "not yet"
L.HOME_WHY_OFF = "switch off"
L.HOME_WHY_COMBAT = "fight"
L.HOME_WHY_PAUSE = "Shift held"
L.HOME_WHY_LOADING = "loading screen"
L.HOME_WHY_ROUTE = "no hearthstone step open"
L.HOME_WHY_NPC = "not the innkeeper of the step"
L.HOME_WHY_ICON = "no single line with the innkeeper symbol"
L.HOME_WHY_AREA = "dialog names another area"
L.HOME_WHY_RETRY = "tried just before"
L.HOME_WHY_DONE = "done"
L.HOME_WHY_WAIT = "confirmed, result pending"
L.HOME_WHY_IGNORED = "not taken by the game, Blizzard's dialog stays open"
