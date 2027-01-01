# Testing the interface in the Retail client (design stage 2)

Design stage 2 (concept §2.12): the addon runs in the Retail 12.1.5 test bed and every view of the approved design v2 is captured as a screenshot. The developer preview puts each window into each state of the design, also states the test bed cannot reach by itself (abandoned quest with follow-ups, route falls short).

Last update: 2026-11-03

## 1. Install

1. Use a checkout of this repository, not a release zip: only the developer build has the preview (`Braindead4Ever/Probe/`).
2. Copy the folder `Braindead4Ever/` (the one that contains `Braindead4Ever.toc`) into the AddOns folder of the Retail client, so the result is:
   - Windows: `C:\Program Files (x86)\World of Warcraft\_retail_\Interface\AddOns\Braindead4Ever\Braindead4Ever.toc`
   - macOS: `/Applications/World of Warcraft/_retail_/Interface/AddOns/Braindead4Ever/Braindead4Ever.toc`
3. Start the game. In the character list open **AddOns**, make sure **Braindead 4ever** is ticked. `Braindead4Ever.toc` declares interface 120105, so "load out of date AddOns" is not needed.
4. Log in.
5. After copying a new version: `/reload`.

The live route in Retail uses Forever quest IDs and maps, so quest names may show as "Quest 783" and the arrow may rest. That is expected; the screenshots use the preview below.

## 2. One command per design state

`/bd4 preview <state>`; `/bd4 preview off` returns to the live route. `/bd4 preview` alone lists the states. Every state starts from a clean window (Welle 5d): the skip dialog, a banner, a demo arrow and a demo size of the state before are gone.

| Design view and state | Command | Look for |
| --- | --- | --- |
| 1 Step window, normal | `/bd4 preview normal` | the gold lines of the header band end at the window edges like the dark background; "3/8" in gold behind the goal and on the line of the last word; detail line with the distance and its unit ("48 m entfernt", the zone only when it differs from the header); next three steps dimmed and wrapping, the last one with its descenders whole ("abgeben"); no scroll bar at three steps; XP line with "EP" never alone on a line; text readable on bright sky (background 70 %) |
| 1 Tooltip origin | `/bd4 preview tooltip` (or hover the step); hover the clock symbol for "provisional" | GameTooltip with "Where the data comes from" |
| 1 Step done | `/bd4 preview done` (or click the check box) | check symbol, short glow inside the window, one sound, next step after about one second |
| 1 Mini view | `/bd4 preview mini` (or the collapse button in the header) | only the current step, the button shows "+", no scroll bar below the window; the next state shows "−" again |
| 1 In combat | `/bd4 preview combat`, better: attack a creature | window at 60 %, no glow or sound in the fight |
| 1 Right-click menu | `/bd4 preview menu` (or right-click the window) | "Undo: checked off …" on top |
| 1 Status line | `/bd4 preview status` | "Safe mode: only the core is running" at the bottom; the header band stays where it was in "normal" (the window grows downwards only) |
| 1 Route falls short | `/bd4 preview reach` | gold note with Westfall, missing XP and enemies; never "?" |
| 1 Skip with follow-ups | `/bd4 preview skip` | dialog listing the follow-up quests, "Skip" and "Cancel"; the arrow is hidden while the dialog is open |
| 1 Quest abandoned | `/bd4 preview abandon` | the note and the marked step name the same quest ("Kobold Camp Cleanup"); fail symbol at the step, step text white with "3/8" in white, "Accept again" and "Skip with follow-ups" |
| 1 XP line tooltip (Welle 5b) | hover the XP line after `/bd4 preview normal` | "Level": the planned level at this step and "Your level: …" with the deviation from the plan |
| 1 Over the plan (Welle 7) | `/bd4 preview over`, then "Adjust" | banner "You are 3 levels above the plan. Adjust the route?" with "Adjust" and "Keep route"; after "Adjust" the status line "2 quests left out: …" and no buttons |
| 1 Switch point (Welle 7) | `/bd4 preview switch` | banner "Westfall fits your level better (planned from level 9). Go there next? About 25 min faster." with "Go there" and "Keep route" |
| 1 Quests skipped earlier (Welle 7) | `/bd4 preview earlier` (or hover the XP line) | tooltip of the XP line with gold "7 quests skipped earlier:", five quest names and "and 2 more" |
| 1 Size: narrowest (Welle 5b) | `/bd4 preview narrow`, best in a German client | 260 units wide; umlauts whole, next steps wrap to two lines, nothing cut in the middle of a word |
| 1 Size: widest, ten steps (Welle 5b) | `/bd4 preview wide`; then drag the grip at the bottom right up and down, the next state or `/bd4 preview off` restores the size | 500 units wide, ten next steps, Blizzard's thin scroll bar on the right (only with more than three steps ahead); the mouse wheel scrolls to steps 11 to 20; while dragging the height, "Show steps ahead" in the settings (Display) follows; in a fight the grip does nothing |
| 1 NPC names (M4, 0.9.1) | `/bd4 preview npc`, also in a German client | "Accept “Wolves Across the Border” from Eagan Peltskinner" and below "Turn in “Kobold Camp Cleanup” to Marshal McBride" (German: "„Wölfe an der Grenze“ bei Eagan Peltskinner annehmen"); live, the name shows once the client knows the NPC (seen nearby, targeted or talked to) |
| 1 Quest item button (M8, 0.9.1) | `/bd4 preview questitem`; live: a quest with a usable item, e.g. a quest that hands you an item to use at a place | the button stands at the right of the current step inside the window, round gold frame like Blizzard's quest tracker, "3" at the bottom right, a gray dot at the top right (red when too far, a bound key shows its letter instead); the step text wraps before the button; the preview button uses nothing when clicked |
| 1 Hint steps (A35, 0.9.1) | `/bd4 preview hints`, also in a German client; then open the world map (M) | current step "Learn new skills at your trainer", below "Set your hearthstone at the inn", "Get the flight path" and "Fly to Westfall" (German: "Beim Lehrer neue Fähigkeiten lernen", "Ruhestein im Gasthaus setzen", "Flugpunkt holen", "Nach Westfall fliegen"), in the same look as the quest steps of `normal`; on the world map near your position the waypoint pin and the tracking symbols trainer (`Class`), innkeeper and flight master, none for the flight |
| 2 Arrow colors | `/bd4 preview arrow 0`, `arrow 55`, `arrow 90`, `arrow 120`, `arrow 160` | green, yellow-green, yellow, orange-red, red with "behind you"; goal and distance with a black outline, readable on bright sky; stand still while taking the shot. The tip is the corner opposite the notched edge: at 55 and 120 degrees a base corner can look like the tip (measured on the first screenshots, Welle 5d M11) |
| 2 Arrival | `/bd4 preview arrival` | check and "Reached destination", held ten seconds in the preview (one second live) |
| 2 Colorblind | `/bd4 preview colorblind 5`, `colorblind 90`, `colorblind 170`; also Blizzard's settings, Accessibility, colorblind mode | blue, white, orange in full brightness (not dark green and gold) |
| 2 Map | open the world map (M) and the minimap after `/bd4 preview normal`; minimap pins: settings, Arrow and Map | waypoint pin; quest symbols come with the live route in Forever |
| 5 Settings | `/bd4 preview settings` (or Esc, Options, AddOns, Braindead 4ever) | main page and the four sub pages |
| 5 Automation switch | `/bd4 preview auto` | the settings open on the main page at "Automate route quests", the fifth option, unchecked by default; its tooltip is one sentence and names Shift |

## 3. Blizzard's quest tracker (Welle 5b, owner reading points 15 and 16)

Whether the watch calls and the tracker's alpha from addon code cause taint is unconfirmed; this check settles it. The module turns itself off when the game blocks one of its calls (`/bd4 status` shows `questwatch` with the reason).

1. Before logging in: `/console taintLog 2` in the chat once (stays set), then `/reload`.
2. Accept three quests, mark one of them in the quest log yourself (shift-click or the check box) and note which ones Blizzard's tracker shows.
3. Settings, Display, "Blizzard's quest tracker":
   - "Hidden" (default since Welle 5c): the tracker disappears while Braindead 4ever guides and the step window stands in its place; quests you marked yourself stay in the list. A player who never changed the option before Welle 5c gets this default too; one who chose "Unchanged" or "Hidden" keeps it.
   - "Only quests of the route": quests the route does not know leave the tracker, your own mark stays; a newly accepted quest off the route leaves it again within a second.
   - "Unchanged": the marks from step 2 come back, plus what you marked or removed meanwhile.
4. Right-click menu, "Pause guidance": the tracker shows again with the marks from step 2; "Resume guidance" applies the option again.
5. Do the same once in a fight: the check marks and the option change only after the fight. "Hidden" holds in the fight too: when Blizzard shows the tracker again, it is gone one frame later, and no "blocked" message appears.
6. `/reload`, then open `World of Warcraft/_retail_/Logs/taint.log`: lines naming `Braindead4Ever` together with `ObjectiveTracker`, `QuestWatch` or `blocked` are the finding; copy them into the report. No such line: the check passed.
7. Turn Braindead 4ever off in the AddOns list and log in: the tracker shows the marks from step 2 (Braindead 4ever puts them back at every logout).

## 3a. Replanning in the live route (Welle 7)

In Retail the Forever quests are missing, so the live route cannot be checked there; these checks wait for the Forever client. In Forever:

1. New character: turn Braindead 4ever off in the AddOns list, play a few quests of the start zone in your own order and leave one out, then turn Braindead 4ever on and log in: the route stands at the step after the furthest quest you handed in or made progress on, not at the start. Hover the XP line: the quest you left out is listed as "skipped earlier".
2. Take a breadcrumb quest that leads to a later zone and keep it in the log, then `/reload`: the route does not jump ahead to that zone.
3. Grind three levels above the plan of the current quest step: the banner asks "You are 3 levels above the plan. Adjust the route?" once; "Adjust" leaves out the quests under 80 % XP, the right-click menu can undo it.
4. Grind on until the route reaches a travel step into a new zone: it stops there and offers the block that fits ("Go there", "Keep route"); in a fight no new banner appears.
5. Skip a quest in the middle of a zone, then stand still a moment: the next steps may change their order (only when the way gets at least 5 % shorter); in a fight nothing changes until it ends. `/reload` keeps the order; undo of the skip brings the plan order back.
6. Profiling: with `C_AddOnProfiler` (or `/bd4 probe run`) the route module stays under 0.1 ms per frame on average during steps 3 to 5.

## 4. Moving the windows (Welle 5c, owner readings 16 and 17)

Start from the default: settings, Display, "Reset" (positions and size).

1. Default place: the step window stands top right where Blizzard's quest tracker stood, below the minimap and left of the two right action bars, with a gap to both. Turn the two right bars (action bars 4 and 5) on and off in Blizzard's settings and `/reload`: the window never reaches into them, also not with one of them off. Repeat at a second resolution or UI scale.
2. Set "Blizzard's quest tracker" to "Only quests of the route": the tracker shows and the window moves left of it without overlap. "Hidden" puts it back.
3. Drag the window by its header band (the gold title band) with the left mouse button: it follows; after `/reload` it is where you left it, and step 1 and 2 no longer move it. Dragging the step text or the list does nothing; right-click still opens the menu and the check box still works.
4. Settings, Display, "Lock window" on: the header band no longer drags. Off again: it does.
5. Edit Mode (Esc, Edit Mode): both windows show a gold tint with their name ("Braindead 4ever: step window", "Braindead 4ever: arrow") and can be dragged, also with "Lock window" on; closing Edit Mode removes the tint. This proves Blizzard fires `EditMode.Enter` and `EditMode.Exit` in this client (wow-ui-source `Blizzard_EditMode/Shared/EditModeManager.lua`, `EditModeManagerFrameMixin:EnterEditMode` and `:ExitEditMode`: live 12.1.5 lines 100 and 119, forever 1.60.1 lines 105 and 124). No tint appears: report it with `/bd4 status`.
6. Arrow: without a key it lets clicks through to the world. Hold Shift and drag it; release Shift and it is click-free again.
7. In a fight: neither window moves, not by the header, not with Shift, not in Edit Mode. A drag that runs when the fight starts stops there and keeps the place.
8. Edit Mode, drag bar 6 (MultiBar5) to the right edge left of the right bars, close Edit Mode: after "Reset" the window keeps a gap to it too.

## 4a. Key bindings and TomTom (Welle 9)

1. Blizzard settings, Keybindings: a section "Braindead 4ever" lists six actions (guidance on/off, check off step, skip step, step back, step window on/off, mini view), all unbound. Bind two of them, press them in and out of a fight: the same as the window's buttons, and no "action blocked" message.
2. With TomTom installed (release gate T20): a TomTom waypoint stands on the current goal, without a TomTom chat line; it moves with the next step and goes on pause. Settings, Arrow and Map: "Hand the goal to TomTom" off removes it. Without TomTom the option is not there.

## 4b. Optional automation (requirement A74)

The route uses Forever quest IDs; the old Elwynn quests have the same IDs in Retail, so a new human character in Northshire can check most of it. Turn on "Automate route quests" (settings, main page) and `/console taintLog 1`.

1. Talk to the giver of the current step: the route quest is accepted without a click; a quest the route does not take, or takes only later, stays in the list for you.
2. Hand in a route quest with one reward or none: it is handed in at once. With several rewards the reward page stays open and you choose.
3. Hold Shift while you talk to the giver: nothing happens in this dialog, also after you let go. The next dialog works again.
4. In a fight nothing happens; after it the next dialog works.
5. A gossip NPC with a route quest and other options (vendor, flight master): only the quest line is chosen, never another option.
6. Forever client: the same with the gamepad interface. When the log is full, the dialog stays open and the gamepad buttons still work; no repeated pop-ups.
7. Afterwards `/bd4 status` shows `auto` on; the taint log names no blocked call of Braindead 4ever.
8. Flight (Forever, route in format 2): settings, Automation, "Take the route's flight" on. When the current step is a flight, talk to the flight master and open the flight map: the flight starts without a click. With another step current, with Shift held or in a fight the map stays open. Note whether the flight master opens the map at once or only after its gossip line.
9. Merchant (Forever, route in format 2): settings, Automation, "Sell junk and repair" on. With grey items in the bags and damaged gear, open the merchant of a merchant step: the grey items are sold and the gear repaired without a click. At another merchant, with Shift held or in a fight nothing happens.
10. Hearthstone (Forever, route in format 2): settings, Automation, "Set the hearthstone" on. At the innkeeper of an open hearthstone step the hearthstone line is chosen and the new home confirmed without a click; Blizzard's question closes by itself. At another innkeeper nothing is chosen; note whether the line was found (if not, the confirmation still comes after a click on the line).
11. Bank (Forever, route in format 2): settings, Automation, "Store and take bank items" on. At a bank step open the bank: the step's items move without a click and one chat line names them; other items stay. With the bank full nothing moves and the line says so; with Shift held or in a fight nothing moves.
12. Quiet mode (Forever): the button sits in the chat's button column above the chat menu button and looks like the other chat buttons (also with the chat moved to the right edge, and with a small chat); switch it on with it. The status "do not disturb" shows our text; a whisper from a second character, a guild line and a line in a public channel do not show and make no sound; the second character sees our status text (note whether it comes once or after every whisper: the game sends it, not the addon); a group invitation is declined at once (note whether Blizzard's dialog stays open). Party and system lines still show. Switch it off: one line with the numbers; a click on its link writes the messages into the chat.
13. Introduction window (Forever, new character on an account without saved data, or `/bd4 intro`): two seconds after the login the window opens in Blizzard's look; the quiet mode button at the chat blinks; tick one switch and pick another quest tracker setting, close with Escape: both are set in the settings. Check that it fits on the screen at 1366x768 and with a larger UI scale.
14. Legacy points (Forever, a character with free legacy points): a gold line under the XP line names the talent to buy next. Buy it in Blizzard's legacy window: the line follows at once and is gone when no point is free. With 6 or more points: note how many ranks of Well Rested it takes until Talented can be bought.
15. Waypoints on the minimap (Forever, route in format 2, a step with waypoints): gold dots on the minimap with a dashed line from the character, the next dot larger. Walk to it: it goes and the next one grows. Turn on "Rotate minimap" in Blizzard's settings: dots and line turn with the map. Note whether the line looks right at the round edge and on a square minimap of another addon.
16. Patrol (Forever, route in format 2, a step at a quest giver who walks a path, e.g. in the Barrens): the arrow leads along the path. At its end it turns and leads back, at the start it turns again. The minimap shows the way to the turn and back. Note whether the arrow turns where the NPC turns.
17. Danger line (Forever, route in format 2, a character 5 or more levels below the enemies along a step with waypoints): a red line under the step names the highest enemy level. Follow the arrow and note whether it leads past the enemies. At a level 4 or fewer below the line is gone.
18. Flight countdown (Forever, any flight): choose a flight point on the map. During the flight a line in the step window names it and counts down, also in the mini view. Note the time left at the landing (it should be near 0:00) and whether the line is gone afterwards.

## 5. Situations per screenshot

Concept §2.12 asks for these situations; take the views of section 2 in them:

- light and dark ground (snow or desert, and a cave or night),
- next to a quest giver and in a fight,
- size 75 % and 200 % (settings, main page, "Size"), and Blizzard's text size at its largest (Blizzard settings, Accessibility),
- German and English client (Battle.net launcher, game settings, text language),
- window and arrow moved (section 4; "Reset" on the settings page Display).

Screenshots land in `World of Warcraft/_retail_/Screenshots/` (key: Print). A name per view helps, for example `1-normal-de-light.jpg`.

## 6. If something breaks

- `/bd4 status` lists every module; a module that turned off shows its reason.
- `/bd4 report` opens the copyable problem report (also in the right-click menu), with missing atlases if the client lacks one.
- Lua errors: BugSack, or `/console scriptErrors 1`.
