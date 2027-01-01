# Route runtime

The logic behind the step window: which step is current, how the addon sees that a step is done, checking, skipping with follow-up quests, going back, undo, abandoned quests and the XP balance. The step window (Welle 5, `Braindead4Ever/UI/`) reads this interface only through the adapter `UI/Connect.lua`; this document is that interface.

Status: built and tested offline (busted, Lua 5.1); not run in a client yet. Last update: 2026-12-20 (Welle 4: prerequisites from player data; Welle 5: window binding; Welle 5b: `Route.Quests`; Welle 7: replanning; Welle 9, 2026-11-03: `Route.TopLevel`; 2026-11-04: `Route.DialogQuests` for the optional automation; 2026-12-20: runtime for route data in format 2, §Format 2; the explorer mode, the dungeon hint, the hardcore-safe mode, the time forecast and the run times are not part of version 1).

| File | What it does |
| --- | --- |
| `Braindead4Ever/Routes/XP.lua` | Experience rules: Classic level table, kill XP (Forever rule for creatures below the character), quest XP by level difference, XP needed for a level, kills for a shortfall. Pure Lua; `tools/routekit/xp.py` computes the same (shared cases `tools/tests/fixtures/xp_cases.json`). |
| `Braindead4Ever/Routes/Prereq.lua` | Prerequisites from player observations (Welle 4): the rule shared with `tools/routekit/prereq.py`. Pure Lua. |
| `Braindead4Ever/Routes/Runtime.lua` | The rules below. Pure Lua: the client state comes in through a world table, so the tests run the same code. |
| `Braindead4Ever/Routes/Runtime2.lua` | The rules for route data in format 2 (§Format 2). Pure Lua with the same kind of world table. |
| `Braindead4Ever/Routes/Replan.lua` | Replanning (Welle 7): over the plan, switch points with alternative modules, reorder in the block. Adds methods to the runtime; pure Lua. |
| `Braindead4Ever/Routes/Guide.lua` | Module `route`: picks the route, feeds game events in, saves progress, offers `ns.Route`. |

## Module `route`

Core module (runs in safe mode). Required: `C_QuestLog.IsQuestFlaggedCompleted`, `C_QuestLog.GetLogIndexForQuestID`, `C_QuestLog.IsComplete`, `C_Map.GetBestMapForUnit`, `UnitLevel`, `UnitRace`, `UnitClass`, `UnitFactionGroup`, `UnitXP`, `UnitXPMax`; events `PLAYER_LOGIN`, `QUEST_ACCEPTED`, `QUEST_REMOVED`, `QUEST_LOG_UPDATE`. Optional: `GetQuestLogRewardXP` (undocumented), `GetXPExhaustion`, `C_Map.GetMapInfo`, `C_Item.GetItemCount` and the events `PLAYER_LOGOUT`, `QUEST_TURNED_IN`, `QUEST_WATCH_UPDATE`, `QUEST_LOG_CRITERIA_UPDATE`, `UNIT_QUEST_LOG_CHANGED`, `ZONE_CHANGED_NEW_AREA`, `BAG_UPDATE_DELAYED`, `PLAYER_LEVEL_UP`, `PLAYER_XP_UPDATE`, `UPDATE_EXHAUSTION`, `UI_INFO_MESSAGE`, `HEARTHSTONE_BOUND`, and since Welle 7 `UnitPosition` and `InCombatLockdown` (reorder in the block). The probe checks them as `mod.route.*`.

At `PLAYER_LOGIN` the module reads faction (`UnitFactionGroup`), race ID and class ID (third return values of `UnitRace` and `UnitClass`; the two Skyborne races differ only there) and builds the route with `ns.Routes.Steps(faction, mode, raceID, classID)`. A race without a start module (new races are announced) gives no route; the problem report then says `no route for <faction> <race>/<class>`.

Quest events come in bursts, so the module evaluates at most once per 0.1 s. After `QUEST_REMOVED` it waits 1 s and reads the completion flag: flagged means handed in, not flagged and not back in the log means abandoned. `QUEST_TURNED_IN` is not needed for that, because Forever sends it late or not at all (brain chapter 06 §3, §4).

## Saved progress

`BraindeadForeverCharDB.route` (per character), written back at logout even if the client replaced the table during the session:

```lua
BraindeadForeverCharDB.route = {
  mode = "speed",                      -- the one mode
  speed = {
    v = 1, race = 1, class = 1,        -- a different race or class starts over
    anchor = "a-speed-start-elwynn/c33", -- current step key, "_end" after the last step
    pin = nil,                         -- step the player went back to (see Back)
    marks = { ["<key>"] = "c" | "s" | "e" }, -- checked, skipped, event seen
    roots = { [questID] = "<key>" },   -- quests the player skipped, and from which step
    pending = nil,                     -- quest ID of an abandon question without answer
    undo = { ... },                    -- up to 20 snapshots of the fields above
    earlier = { questID, ... },        -- Welle 7: quests the anchor rule passed though not done (route order)
    offers = { ["over:<key>"] = "y" | "n", ["switch:<key>"] = "y" | "n" }, -- replanning questions answered
    alts = { ["<module>"] = "<alternative module>" },  -- modules chosen at switch points
    orders = { ["<segment id>"] = "<step id>,<step id>,..." }, -- reordered blocks (§Replanning)
  },
}
BraindeadForeverDB.prereq = { obs = { [questID] = { [token] = "link;unlock;done;missing" } }, ref = { [questID] = "c1.c2" } }
```

`BraindeadForeverDB.prereq` is account-wide. The fields `explorer`, `rate` and `lvl` of the route, `split` and `dungeons` of a mode and the tables `stats` and `explore` that version 0.9 saved are dropped at the login.

A step key is `<module>/<step id>`; step IDs are chosen by the route author and never renumbered (docs/ROUTE-FORMAT.md). Quest state is never saved: it comes from the server each time.

## Rules

**When an element is done**

| Element | Done when |
| --- | --- |
| `accept` | quest in the log or handed in |
| `complete` | quest in the log with `C_QuestLog.IsComplete`, or handed in |
| `turnin` | handed in (`C_QuestLog.IsQuestFlaggedCompleted`, or `QUEST_TURNED_IN` this session) |
| `travel` | the player's map is the target or one of its parent maps; `travel fly`: the landing was seen for this step or one of the next three (`PLAYER_CONTROL_GAINED` after `UnitOnTaxi`), or, when the flight leads into another zone, the player's map is the target (a `/reload` in the air misses the landing) |
| `xp` | level reached |
| `collect` | `C_Item.GetItemCount` reaches the count |
| `hs`, `sethome`, `fp`, `train` | the event was seen for this step or one of the next three: `hs` the player's own hearthstone cast (`UNIT_SPELLCAST_SUCCEEDED`, spell 8690), `sethome` `HEARTHSTONE_BOUND`, `fp` the message "new flight path" or the flight map opened (`TAXIMAP_OPENED`: it opens only at a flight master whose point the character knows), `train` a trainer window opened (`TRAINER_SHOW`; with `C_Trainer.GetTrainerType` profession and pet trainers do not count) |
| `goto`, `note` | not counted; a step with only these needs the player's check |

A step is **done** when every counted element is done or the player checked it, **skipped** when the player skipped it, when all its quests are skipped, or (travel step) when every step of the zone it leads into is skipped, and **open** otherwise. An element of a skipped quest counts as done.

**Current step.** From the saved anchor the route moves forward over every step that is done, skipped or passed. Passed means: planned more than 5 levels below the character (chosen value; such quests give at most 80 % XP) unless a quest of the step is in the log; a travel step or a step without quests whose next quest step shows server progress; every step before the entry anchor (§Replanning), unless a quest of it is in the log. During play the level rule never passes a travel step into a new zone: a zone change is the player's choice (switch point, §Replanning). So the route starts at the right step at any level and moves on when the player grinds instead of questing. A step the player went back to is never passed by these rules.

**Skip.** Skipping a step skips the step and every quest it names that is not handed in yet, and with them every quest that needs them: a quest is skipped when one of its prerequisite groups has only skipped quests left (one quest per group is enough, as in the route data). The rule repeats until nothing changes, so a chain of any length goes at once. A quest handed in is never skipped. For the new Forever quests of levels 21 to 30 the sources state no prerequisites yet (Polestar 0 of 112), so the chain is incomplete there until our measurements fill it.

**Back** reopens the nearest earlier step that the player checked, skipped, marked by an event or that the route passed by itself; a skip made there is taken back with all its follow-up quests. Steps the server state has done stay done. **Undo** restores the state before the last check, skip, back or answer, with the block order before it (a reorder that followed a skip goes back with the skip).

**Abandoned quest** (owner wish 10). When a quest the route had counted as taken (its accept step lies behind the current step) leaves the log without being handed in, the runtime asks: `QuestAbandoned` fires and `Pending()` returns the quest. Nothing moves until the answer: `ResolveAbandon("reaccept")` goes back to the quest giver, `ResolveAbandon("skip")` skips the quest with its follow-up quests. Taking the quest again in the game also answers the question. Both answers can be undone.

**Class quests are never lost** (owner 2026-11-05, KQ-1105). A quest of a class chain is a class quest (an element with a class filter, or a quest of a class insert) or a quest a class quest of the route needs. Skipping it, answering "skip" to the abandon question, a zone switch or the level rule passing it never drops it: it goes on the list `later` (saved per character) and counts as left out until then, with the quests that need it, so the route moves on as after a skip. At the travel step of a class insert the route asks "Class quest: travel to <zone>. Do it now or later?" (`Offer` kind `class`); later puts the whole insert on the list. At every later travel step into a new zone, while the list holds quests, it asks whether to do them now (`Offer` kind `later`); yes starts a side trip (`TakeLater`): their steps open again and come first, and when they are done the route goes on at the step it left; no asks again at the next zone change. "Adjust" never leaves out a class chain. **Level hint** (owner 2026-11-06): once the character has the level of the first quest of a class insert (module field `ready`, its minimum level), the route says so wherever it stands: "Your class quest <quest> is available now: <giver> in <zone>. Do it now or later?" (`Offer` kind `ready`, with `quest`, `map`, `module`; the giver's name only when the client knows it). Now plays the insert as a side trip at once (`TakeModule`) and its travel step asks no more; later leaves it at its planned place, where the travel step asks again. No hint for an insert whose travel step is current or within the next `LOOKAHEAD` steps, during a side trip, or when its first quest is handed in, in the log, skipped or on the list. Order of the questions at one step: class detour, switch point, list `later`, level hint, "over the plan". `Route.SkipPostpones(key)` tells the step window that a skip postpones; the dialog and the status line then say so. Undo takes a postponement and a side trip back.

## Interface `ns.Route`

**Optional quests** (owner 2026-11-10, Camping 101). A module can list quests the route offers with a choice (`optional`, docs/ROUTE-FORMAT.md). When the current step accepts one of them that is neither handed in, in the log nor left out, the route asks once per module "<n> profession quests: fit them in now or do them on your own?" (`Offer` kind `opt`, with `quests`). Fit in keeps the steps; on your own leaves the open quests of the list out with their follow-up quests, like a skip (undo takes it back, act kind `optional`). Until the answer the optional automation does not accept them (`RT:OptPending`, `Route.DialogQuests`). Order of the questions at one step: class detour, switch point, list `later`, level hint, optional quests, "over the plan".

| Function | Returns |
| --- | --- |
| `Route.Current()` | step info of the current step, or nil (no route, route finished, module off) |
| `Route.Upcoming(n)` | list of the next `n` open steps (default 3) |
| `Route.StepState(key)` | `"done"`, `"skipped"`, `"open"` or nil |
| `Route.Check(key?)` | marks a step done (default: current); true if done |
| `Route.Skip(key?)` | skips a step with its quests and their follow-up quests; true if done |
| `Route.Back()` | true if a step was reopened |
| `Route.Undo()` | true if an action was undone |
| `Route.Pending()` | quest ID of an open abandon question, or nil |
| `Route.ResolveAbandon(choice)` | `"reaccept"` or `"skip"`; true if answered |
| `Route.Balance()` | XP balance (below) |
| `Route.SkipPreview(key?)` | quest IDs a skip of the step would take with it (follow-up quests, not the step's own), sorted; changes nothing; nil for an unknown key |
| `Route.AbandonPreview()` | follow-up quests of the quest an open abandon question is about, or nil |
| `Route.LastAction()` | the action the next `Undo` takes back: `{ kind, key, quest }` with kind `check`, `skip`, `back`, `reaccept`, `skipquest`; `{ kind = "unknown" }` for undo entries saved before; nil without one |
| `Route.Module(key)` | compiled module (read only) of a module key or a step key, for the "provisional" symbol and the origin tooltip |
| `Route.FlightOrigin(key)` | format 2: flight point the flight step `key` starts from (RT:FlightOrigin: nearest point on the continent of the step's last `goto` without `via`, at most 30 yards away), or nil |
| `Route.Mode()` | `"speed"` |
| `Route.RegisterCallback(event, owner, fn)`, `Route.UnregisterCallback(event, owner)` | `fn(owner, ...)`, one per owner and event |
| `Route.LastGain()` | `{ xp, level, at }` of the last XP gain (probe check `xp.kill`) |
| `Route.ChainState(questID)` | `"known"`, `"observed"`, `"none"` or `"incomplete"` (§Prerequisites from player data); nil without a route |
| `Route.Quests()` | set `{ [questID] = true }` of the route's quests without the skipped ones and their follow-up quests (Welle 5b, Blizzard's quest tracker) |
| `Route.Observe(...)`, `Route.Candidates(questID)`, `Route.Wants(questID)` | used by the collector, not by the window |
| `Route.Offer()` | open replanning question (§Replanning), or nil |
| `Route.AnswerOffer(yes)` | answers it: true takes it, false keeps the route; the question does not come again; true if answered |
| `Route.Earlier()` | quest IDs the route passed on entry although they were neither done nor in the log, in route order; `{}` when none |
| `Route.DialogQuests()` | optional automation (`Braindead4Ever/UI/Auto.lua`): `{ accept = { [questID] = true }, turnin = { [questID] = true } }` of the current step and the next `Route.DIALOG_AHEAD` = 3 open steps, without skipped quests and their follow-up quests and without passed steps; nil without a route |
| `Route.TopLevel()` | highest level the route data reaches (top of the highest module band), nil without a route; the step window names it at the end of the route |
| `Route.Runtime()` | the runtime object, for diagnostics and tests only |

Step info: `{ index, total, key, module, id, lv, ret, kind, label, quests, step, chain }`. `chain` is `"incomplete"` when a quest of the step has prerequisites nobody knows yet (show the status text `L.STATUS_COLLECTING`, "collecting data": skipping may leave a follow-up quest the game will not offer), else nil. `kind` is `"quest"`, `"travel"` or `"other"`; `label` is the module's label (`vorläufig` or `stabil`); `quests` lists the quest IDs; `step` is the compiled step (read only, layout in docs/ROUTE-FORMAT.md). Quest and item names are not part of it: the window reads them from the client in the player's language. Every call builds new info tables: call on the events below, not on every frame (brain chapter 12, no tables per frame).

**Callbacks.** A failing listener is recorded in the error buffer under `route-listener` and stops no other listener; it never turns the `route` module off.

| Event | Arguments after `owner` | When |
| --- | --- | --- |
| `StepChanged` | `current, previous` (step info or nil) | the current step changed |
| `RouteRecalculated` | `reason`: `start`, `skip`, `back`, `undo`, `reaccept`, `skipquest`, `missing`, `prereq`, `adjust`, `switch`, `reorder` | the route was set up again, the skip set changed, players confirmed prerequisites (`prereq`), or the replanning changed the route (`adjust`, `switch`, `reorder`) |
| `OfferChanged` | question or nil | the open replanning question changed |
| `XPBalance` | balance | after a step change, XP or level change, at most once per 0.1 s |
| `QuestAbandoned` | `questID` | an abandon question waits for the answer |

**XP balance** (owner wish 9):

```lua
{
  level = 12, xp = 4200, xpMax = 10100, rested = 0,
  toLevel = 5900,                       -- XP to the next level (client values)
  step = { xp = 450, source = "log" },  -- open turn-ins of the current step; "log" | "data" | "mixed"
  zone = {                              -- nil when no zone change follows
    endIndex = 184, nextMap = 1436, nextLevel = 14,
    routeXP = 6100,                     -- open turn-ins up to the next zone change (no class detours)
    needed = 17300,                     -- XP to the planned level after the zone change
    shortfall = 11200, enough = false,
    kills = 107, killXP = 105,          -- creatures at the character's level, rested kills double
  },
  estimate = true,                      -- show as "ca."
  stopped = nil,                        -- true at the maximum level or with XP turned off
}
```

Quest XP: the client's `GetQuestLogRewardXP` while the quest is in the log, else the route data (full XP of the facts, `docs/ROUTE-FORMAT.md` merge rule 6) with the Classic reduction (full up to quest level + 5, then 80, 60, 40, 20, 10 %). Kill XP: `level * 5 + 45` for a creature at the character's level. A creature below the character gives `(creature level * 5 + 45) * (1 - difference / zero difference)` in Forever, not the Classic `level * 5 + 45` as base (beta measurement level 10 against 5: 40 XP rested, Classic Era 54; closed as "Not A Bug" in forever-bugs #138).

## Assumptions to measure in Forever

| Assumption | Probe check | How |
| --- | --- | --- |
| XP per level as in Classic (1 to 60: 4,084,700) | `xp.curve` | `/bd4 probe run`: client `UnitXPMax` against the table |
| Kill XP as in Classic for creatures at or above the character, the Forever rule (forever-bugs #138) below; Forever has no level scaling (chapter 14 §2) | `xp.kill` | kill a creature solo, keep it targeted, `/bd4 probe check xp.kill` |
| Quest XP: value of the facts with the Classic reduction | `xp.quest` | with a route quest in the log: `/bd4 probe run` |
| Planned levels | none | AP 10 simulation and our measurements |

Until these checks pass in the Forever client, every number of the balance is shown as an estimate.

## Prerequisites from player data

No source states prerequisites for most new Forever quests of levels 21 to 30 (Polestar 0 of 112). The compiled data lists every quest whose prerequisites are not secured as `unsure`; players fill the gaps while they play.

**What the collector observes** (`Collector/Collect.lua`). At every quest accept: the quest turned in directly before at the same giver, at most 120 s earlier (`link`); whether that giver listed its offers before the turn-in without the quest (`unlock`); the quests turned in this session and the known candidates the player has done (`done`); known candidates he has not done (`missing`). When an NPC lists its offers (`GOSSIP_SHOW`, `QUEST_GREETING`), once per quest and session for quests that are `unsure` or have candidates: `done` and `missing`. Each observation carries a token, a hash of the random install ID and the quest: one player counts once per quest, two observations of different quests cannot be linked. Records `accept` (fields 13 to 17) and `offer` go into the export; the observation goes to the route at once. Nothing goes to other players, so in the game only the own observations count; the exports bring the observations of many players together in `tools/routekit/prereq.py`.

**Rule** (same in `Routes/Prereq.lua` and `tools/routekit/prereq.py`, cases in `tools/tests/fixtures/prereq_cases.json`; chosen values): candidate c is a prerequisite (`observed`) when no observer has c in `missing`, at least 2 observers link it, at least 1 saw the unlock and at least 3 have done it. A quest has none (`observed-none`) after at least 5 observers when no candidate done by at least max(3, half of the observers) is left unrefuted and no unrefuted candidate has 2 links. Measured with simulated runs (`tools/tests/test_own_data.py`): co-occurrence alone gave 69 wrong prerequisites, the link without the unlock 2, the full rule none.

**Use in the route.** A confirmed result changes the route at once (`RouteRecalculated` with `prereq`): skipping a confirmed prerequisite skips the follow-up. Observed groups replace the groups of the sources; an observed "none" keeps a prerequisite a source states. `Route.ChainState(q)`: `known` (a source secures it), `observed`, `none` or `incomplete`.

**Measured share for the new quests of levels 21 to 30** (113 quests, both factions): secured 37 before Welle 4, 42 with the ATT prerequisites, 111 to 113 after simulated runs of 12 players per faction (three seeds) without a wrong prerequisite. The simulation plays the prerequisites the sources state as truth; the real share comes with real players.

## Replanning (Welle 7)

Owner guideline 7: "three levels ground, the route checks again". The route is optimized offline; in the client only stage 1 computes, stage 2 chooses between variants built offline, and every zone change is the player's choice. Every threshold below is a chosen value, to be measured in the client.

| Value | Chosen | Where |
| --- | --- | --- |
| Share of the route quests up to the anchor that must be done or in the log | 0.5 (Polestar #86: "about half") | `RT.ANCHOR_SHARE` |
| Quests kept in the list "skipped earlier"; names in the tooltip | 200; 5 | `RT.EARLIER_MAX`, `ST.EARLIER_SHOWN` |
| Levels above (or below) the plan that open a question | 3 | `RT.OVER_LEVEL` |
| Turn-in share under which "adjust" leaves a quest out | 0.8 (R01) | `RT.DROP_SHARE` |
| Reorder: time per frame; new order at least this much shorter; quest log limit | 2 ms (chapter 21 §6.2); 5 %; 20 or the plan's own peak | `RT.REORDER_BUDGET`, `RT.REORDER_GAIN`, `RT.LOG_CAP` |
| Reorder: open steps at least; at most | 3; 80 | `RT.REORDER_MIN`, `RT.REORDER_MAX` |

**Entry anchor** (stage 0, Polestar #86, chapter 21 Code E). On a first start, after a level-up and on re-entry the route looks for the furthest step from the current one with a turn-in or with objective progress of one of its quests. A quest that is only in the log does not count, so a carried breadcrumb cannot throw the player ahead. The anchor holds only when at least half of the route quests up to it are handed in or in the log; else the route stays where the other rules put it. Steps before the anchor count as passed unless a quest of them is in the log. Accepts before the anchor whose quest is neither done nor in the log go to the list "N quests skipped earlier" (`Route.Earlier()`, XP tooltip); a quest leaves the list when it is done, taken or skipped. After a dungeon this is enough: dungeon quests are seen by their turn-in. No anchor is looked for while an abandon question waits or after the player went back.

**Over the plan.** Three levels or more above the planned level of the current quest step, the route asks once per block: "You are N levels above the plan. Adjust the route?" (`Route.Offer()`, `kind = "over"`). Yes leaves out the quests of the rest of the block that are not taken yet and whose turn-in would give less than 80 % XP at the character's level (R01, `XP.QuestXP`); a quest stays when leaving it out would cut the chain to a quest that stays. Undo brings them back. No keeps the route.

**Switch point** (stage 2). At a travel step into a new zone, never in the middle of a block, when the character is 3 levels or more away from the plan of the block ahead, the route offers the option nearest to his level: a later block of the route (`jump`, only above the plan; the blocks between are skipped and come back with undo) or an alternative module built offline (`module`). On a tie the option with the larger time gain wins, so a module that keeps the zones wins against a jump. The search stops at a class detour (R24): the travel step of a class insert (`!return "Klassenquest"`). A core module that returns into a zone left earlier (`!return "<reason>"`, R09) starts with a zone change like any other, so it is a switch point too. The level rule never passes the travel step meanwhile. Yes on a module saves the choice in `alts`, the route is put together again with the module in place of the replaced one (inserts after it stay) and starts at its first step; a module switch cannot be undone, the undo list starts empty.

```lua
{ kind = "over", id = "over:<key>", key, gap = 3, plan = 10, level = 13, drop = { questID, ... } }
{ kind = "switch", id = "switch:<key>", key, level = 16, plan = 13, map = 1436,
  choice = { kind = "jump", to = "<key>", map = 1433, plan = 16, dev = 0 }   -- or
           { kind = "module", module = "<key>", map = 1437, plan = 16, dev = 0, gain = 900 },
  options = { { kind = "stay", plan = 13, dev = 3 }, ... } }
```

**Alternative modules** (interface for Welle 6b). The compiled data may hold `alts = { ["<module>"] = { { key, plan, map, gain }, ... } }` (docs/ROUTE-FORMAT.md): for the module that starts at a switch point, modules built offline for another level band, with their planned level, the uiMap they lead to and the time gain in seconds against the replaced module (shown from one minute on). The runtime offers only modules the data holds and whose race and class filter fits. Without `alts` the switch point offers jumps only.

**Reorder in the block** (stage 1, chapter 21 Code G). After a skip, an abandoned quest skipped, "adjust" or an entry in the middle of a block, the steps from the current one to the end of its segment are ordered again from the player's position (`UnitPosition`): nearest neighbour with precedence (accept, objectives, turn-in of a quest in this order; a prerequisite's turn-in before the follow-up's accept; a step planned above the character's level behind the steps planned lower), then 2-opt over reversals that keep the precedence and the quest log limit. A segment is a run of steps of one module on one continent with only accept, complete, turn-in, notes and at most one goto; any other step (travel, collect, hearthstone, flight path, trainer, level, kinds that come later) keeps its place and ends the segment. Steps that are done, skipped or passed move along as free acts without a way to walk, so a step reopened later (back, undo of a mark, a quest abandoned and taken again) never stands behind a step that needs it. The new order is kept only when it is at least 5 % shorter; it is saved per segment and survives `/reload`.

The work runs as a coroutine, one slice of at most 2 ms per frame (`debugprofilestop`), never in a fight (`InCombatLockdown`): the job waits and runs after it. Building the job is one frame, the ordering starts in the next. When the route changes while the job runs, it starts again from the new current step. Nothing runs while the player went back or a question waits.

**Measured** (offline, stock Lua 5.1 on a Mac, real Alliance route from Northshire, `spec/route_replan_spec.lua`): whole job 1.7 ms at 40 points and 6.7 ms at 80 points (brain chapter 21: 0.66 and 7.37 ms); in slices 5 frames, worst frame 2.0 ms; at 10 reorders per hour and 60 frames per second 0.0003 ms per frame on average (budget 0.1 ms). Random tests (`spec/route_random_spec.lua`, 3 × 2500 actions with moving, fights and the job after every action): no invalid state, 4 to 8 reorders applied per seed. The binding numbers come from the client (`C_AddOnProfiler`).

Not built here (waits for the owner's decision on full zones, chapter 21 §6.3 to §6.5): stall detection with the offer "do this objective later", the spread over equally fast variants per character.

## Flight time

Module `flighttime` (`Routes/FlightTime.lua`, version 1). The text of a flight step ends with the flight time
("Fly to Undercity (flight time 3 min)"), rounded like the other times of the step window. A trip
costs the sum of its legs, or its measured seconds when the whole trip with these stops was measured
(docs/ROUTE-FORMAT.md §Service NPCs and flights).

- **Start:** `Route.FlightOrigin(key)`. The places of the version 1 flight steps lie at most 5.2 yards from their
  flight point (measured 2026-12-21).
- **Before the flight map opens:** the quickest way over the legs of `ns.FlightFacts` (seconds measured or
  model value). A leg without seconds costs the straight distance times `secondsPerYard` when both points have
  a position on the same continent.
- **With the map open (`TAXIMAP_OPENED`):** for every flight point of `Route.Flights()` the map shows as
  reachable, the way the game flies (`GetNumRoutes`, `TaxiGetNodeSlot`, as Blizzard_FlightMap draws it) and its
  seconds, kept for the session per flight point and start. It depends on the flight points the character
  knows and wins over the quickest way.
- **Frequent Flier** (legacy tree `LEGACY_TREE_ADVENTURE_ID`, node 110300, rank at least 1): divided by 1.2 (the
  flight mount flies 20 % faster, spell 1225490).
- Without a start or a way the text stays as before.
- **Countdown during a flight:** no event names the flight point chosen on the map; a secure post-hook on
  `TakeTaxiNode` reads it with its name from `C_TaxiMap.GetAllTaxiNodes` and the seconds of the way the game flies
  there (as above, Frequent Flier included). The flight starts when `UnitOnTaxi` holds 1 second after
  `PLAYER_CONTROL_LOST` and the choice lies at most 10 seconds back; it ends with `PLAYER_CONTROL_GAINED`. Meanwhile
  a line above the status line, also in the mini view, reads "Flight to Sun Rock, Stonetalon Mountains: 2:13 left",
  "…: landing any moment" at 0, without seconds only "Flight to …" (`SF.FlightLine`, every 0.5 seconds). The clock
  runs from the choice, as the recorded flight times do. After a reload in the air there is no line.

## Legacy points

Module `legacy` (`UI/Legacy.lua`, version 1). While the character has free legacy points, a gold line under the
XP line names the legacy talent to buy next ("Buy Talented in the Legacy window (unspent points: 2)"). The addon
never buys and never opens Blizzard's legacy window.

- **Points:** free points from `C_Traits.GetTreeCurrencyInfo` of the adventure tree (currency
  `LEGACY_POINTS_TRAIT_CURRENCY_ID`), read like Blizzard_LegacySystemUtil.lua. N counts all points: the free
  ones and the ranks bought in all three trees (`ranksPurchased` of every node of `C_Traits.GetTreeNodes`; every
  rank costs one point).
- **Order:** from N = 6 Talented (node 110298), before it Well Rested (110301) only until Talented can be bought;
  from N = 14 Wanderlust (110296) to rank 4, Guidebook (110304) to 3 and Frequent Flier (110300); then Wanderlust
  to 5 and Faster Than Death (110315, progression tree) to 2.
- **Choice:** the first talent of the order below its rank that can be bought now: `canPurchaseRank` of the node
  and a free point, as Blizzard's talent buttons check it. The name comes from the client (override name of
  the definition, else the spell name).
- **Updates:** `TRAIT_TREE_CURRENCY_INFO_UPDATED`, `TRAIT_CONFIG_UPDATED` and `TRAIT_NODE_CHANGED` refresh the
  line. Without free points, without the legacy system or without a talent to buy there is no line.

## Not built here

Arrival detection for steps with only a `goto` in format 1 (format 2 has it, §Format 2); guidance inside dungeons (after 1.0). Hint steps (`train`, `sethome`, `hs`, `fp`, `travel fly`) are detected as above; the route data of this version has none yet.

## Window binding (Welle 5)

The windows (`Braindead4Ever/UI/`) read the logic only through the adapter `UI/Connect.lua`; a change of an interface above lands there.

| Logic | What the window shows |
| --- | --- |
| `Route.Current`, `Upcoming`, `Balance`, `StepState` | step window: current step, next steps, XP line, "route falls short" note; on the world map the trainer, innkeeper and flight master of a `train`, `sethome` or `fp` step with the tracking symbols `Class`, `Innkeeper`, `FlightMaster` |
| `Route.Check`, `Skip`, `Back`, `Undo`, `LastAction`, `SkipPreview` | check box, right-click menu ("Undo: …"), skip dialog that names every follow-up quest |
| `Route.Pending`, `AbandonPreview`, `ResolveAbandon` | abandoned quest: fail symbol and the two buttons |
| `Route.Module` | clock symbol for provisional sections and its tooltip |
| step info `chain = "incomplete"` | a line "Follow-up quests: collecting data" in the step's origin tooltip |
| `Route.TopLevel` | status line at the end of the route: "Routes from level 30 on follow with updates" while the data ends below the level cap |
| step info `lv`, `Balance().level` | tooltip of the XP line (Welle 5b): planned level at this step and the character's deviation |
| `Route.Quests` | option "Blizzard's quest tracker" (Welle 5b): with "only quests of the route" the tracker follows the route's quests in the log |
| `Route.Offer`, `AnswerOffer`, `OfferChanged` | Welle 7: the replanning question as a banner with two buttons ("Adjust" or "Go there", "Keep route"); no new question in a fight; after "Adjust" the status line counts the quests left out |
| `Route.Earlier` | Welle 7: "N quests skipped earlier" with the first five names in the tooltip of the XP line |
| `Route.DialogQuests` | optional automation (requirement A74): which quests a dialog may accept and hand in |

## Format 2

Route data with `format = 2` (version 1: Horde, levels 1 to 60) runs in `Routes/Runtime2.lua`; `Guide.lua` builds it instead of `Runtime.lua` and keeps one route (`speed`). The rules of the sections above apply to format 1 only. Format 2 has no replanning, no list `later`, no question after an abandoned quest, no dungeon hint and no time forecast: quest parts fall away by themselves, and the dungeon question comes at the dungeon.

**Saved progress.** `BraindeadForeverCharDB.route.speed` with `v = 2`; a state of format 1, or of another race or class, starts at the entry.

```lua
speed = {
  v = 2, race = 2, class = 1,
  anchor = "<module>/<step id>",          -- current step, "_end" after the last one
  marks = { ["<key>"] = "c" | "s" | "e" }, -- checked, skipped, event seen
  open = { ["<key>"] = true | false | "<key>" }, -- companions: shown, ended, held for the step named
  dungeon = { ["<area>" or "<area>.<part>"] = true | false }, -- answers of the dungeon question
  picked = { ["<key>"] = n },             -- answers at a menu
  kept = { [questID] = true },            -- quests kept at an abandon hint
  flights = { [node] = true | false },    -- flight points the open flight map showed known or unknown
  dropped = { [questID] = true },         -- quests that fell away at the entry (rule E1)
  entry = "<module>",                     -- module of the entry: no level notice in it (rule E2)
  arrive = true,                          -- the arrival after the entry is still due (rule E3)
  arriveOff = "<key>",                    -- step to which the player declined the arrival
  undo = { ... },                         -- up to 20 snapshots of the fields above
}
```

**Filters.** `Routes.Steps` resolves the filter alternatives of modules, steps and elements for race and class. A condition with its own filter applies only to the characters it names; for the others it holds.

**Conditions.** A condition the client cannot answer (function missing, or no value) holds, `when` and `unless` alike: a missing client function never hides a step. Every client function below is in Blizzard's UI source of Forever (1.60.1).

| Condition | Value from |
| --- | --- |
| `quest log`, `done`, `complete`, `open` | `C_QuestLog` (in the log, flagged completed, `IsComplete`); `open`: neither in the log nor handed in |
| `level` | `UnitLevel`; with points, `UnitXP` at the same level |
| `zone` | `C_Map.GetBestMapForUnit` and its parent maps (`C_Map.GetMapInfo`) |
| `area` | the area's name (`C_Map.GetAreaInfo`) equals the subzone, minimap, real or zone text |
| `item` | `C_Item.GetItemCount` |
| `gear` | `GetInventoryItemID`, `GetInventoryItemQuality` for the quality; an empty slot counts as 0; dps and armor stay unknown (the stat keys of `C_Item.GetItemStats` are not in Blizzard's source) |
| `money` | `GetMoney` |
| `worth` | `GetMoney` plus, for every grey item (`quality` 0) in the bags (Backpack to Bag_4) without `hasNoValue`, the sell price of `C_Item.GetItemInfo` times `stackCount` (`C_Container.GetContainerItemInfo`); unknown while the client lacks the quality or the sell price of an item |
| `cooldown` | `C_Container.GetItemCooldown`, `C_Spell.GetSpellCooldown`; the global cooldown counts as 0 |
| `aura` | `C_UnitAuras.GetPlayerAuraBySpellID` |
| `home` | `GetBindLocation` equals the area's name |
| `skill` | rank from `C_SkillInfo.GetSkillLineInfoByID`, 0 without the skill line |
| `rep` | `reaction` from `C_Reputation.GetFactionDataByID` |
| `spell` | `C_SpellBook.IsSpellKnown`, else `IsPlayerSpell` |
| `flight` | what the open flight map last showed (`flights`, Current or Reachable counts as known); before that `C_TaxiMap.GetTaxiNodesForMap` on the player's continent (`isUndiscovered`); a point on another continent is unknown, so it counts as known |
| `dungeon`, `picked` | the player's answer |
| `rules`, `realm`, `play`, `phase` | fixed values of version 1: auction house on; self-found, group version, hardcore rules and hardcore realm off; phases 4, 4 to 6 and 6 hold (Forever has all content), a range below 4 does not |

**Current step.** The route is one line. From the saved anchor it moves forward over every step that is done, skipped or falls away. A step is decided at its place: when the route reaches it and one of its conditions does not hold, or all of its quest parts fall away, it is passed and stays behind. While it is current it is checked again at every evaluation, so an accept behind a turn-in of the same step shows up once the turn-in is done. The client evaluates at most once per 0.1 s after quest, bag, zone, spell, money, equipment, skill, reputation, aura and cooldown events.

**Quest parts.**

- An accept falls away when the quest is in the log or handed in, and while a prerequisite group of the quest facts has no quest handed in, if the route hands in a quest of that group at or before the accept. Where the facts name a quest the route does later or never, the order of the route stands.
- A turn-in, an objective and an abandon fall away when the quest is not in the log. A quest the route never accepts (over every module of the faction, so a quest another class accepts is not one of them) begins at its turn-in, item or object and falls away only once it is handed in.
- A `collect … for=<quest>` stays while the quest is in the log, and also before the accept while the route still accepts the quest at or after the step (an item bought or gathered before the quest). It falls away once the quest is handed in, or when the route accepts it no more ahead or the quest is locked by a prerequisite the character passed. A `collect` for a quest the route never accepts nor hands in counts like one without a quest.
- Hearthstone pairs (`pair=<id>`, owner 27.12.2026). The steps of a pair are one choice; a step belongs to it for a character only when its cooldown condition applies to that character, and a pair needs both sides. While none is done, the window shows the step whose condition holds: the hearthstone step when the hearthstone is ready and the step's other conditions hold, else the other one (bound elsewhere: the other step's cooldown condition counts as met); when the cooldown runs out it changes to the hearthstone step. A main step of the pair that the route passed comes back (the walk starts at the pair's first step while a step of the pair is current); a companion or main step comes beside the current step while the route stands within the pair and the walk opened a step of it. Once a step of the pair the route reached is done, checked or skipped while its own conditions hold, or the cooldown starts while the hearthstone step shows, the pair is decided for that side (saved); the other side falls away for good, and companions of the chosen side the walk passed come beside the current step.
- A step with quest parts falls away when all of them do and no other counted element is left. `turnin nowait` holds the step while one of its quests is in the log and complete (RT:Waits); otherwise the step does not wait for it. The quest automation hands it in when the quest is complete, and the step window shows it like any other turn-in (owner 27.12.2026; `TURNIN_NOWAIT` in the compiler switches `nowait` off).
- A quest with an `accept … manual` anywhere in the faction's route is never taken by the quest automation (owner 27.12.2026): `Route.DialogQuests` leaves it out of `accept` at every accept of it, so the automation neither chooses it in a gossip or greeting list nor accepts it. Turn-ins and the acknowledgement of a quest the server already put into the log stay.
- An item that starts a quest the same step accepts (`collect <item> for=<quest>` and `accept <quest>`) counts as collected once the quest is taken: the game takes the item at the accept.

**When an element is done** (format 2; the elements of format 1 as above)

| Element | Done when |
| --- | --- |
| `complete <quest>.<n>` | the objective is finished (`C_QuestLog.GetQuestObjectives`), the quest is complete or handed in |
| `learn` | the spell is known |
| `skill`, `rep` | rank or standing reached |
| `area` | the character is in the area |
| `xp <level>+<points>` | level reached, at the same level the points |
| `destroy` | none of the item left in the bags |
| `equip` | the item is in the slot |
| `bank take`, `bank put` | the items are in the bags, or none of them is |
| `choose` | answered; without other counted elements it is the only one |
| `fp <node>` | the open flight map showed the point as known, or the event was seen (Forever reports every node as discovered, so `GetTaxiNodesForMap` does not count) |
| `hs` | the cast was seen and the character left the place of the cast: 100 yards, another instance or map, or 15 seconds passed (`RT.HS_MOVED`, `RT.HS_WAIT`; the cast ends before the move, so the steps after it are decided where it lands) |
| `sethome <area>` | the hearthstone is bound there, or the event was seen |
| `fly <node>` | the landing was seen (`PLAYER_CONTROL_GAINED` after `UnitOnTaxi`), or the character stands within 60 yards of the flight point (a `/reload` in the air misses the landing) |

An event (`hs`, `sethome`, `fp`, `train`, the landing) marks every shown step that names it, the current step and its companions; if none does, the first of the next 3 open steps that names it. `fly` and `fp` with a flight point only take the event of that point. In a step with `fp` and `fly` the flight point does not finish the flight; the landing does. At the end of the route an event marks nothing.

**Steps without counted elements.** Such a step is done when the character reaches its last `goto` that is not `via`, within its radius (`r`, default 10 yards). A merchant step (a `vendor` element and no counted element) is done instead by the merchant window, with the merchant automation on or off: as the current step at any merchant, as a companion at its own merchant (the NPC of `vendor`, else of `target`, else of `scan`; naming none, at any). It ends when the window opens while it is on screen, or when it comes on screen while the window of its own merchant (or, naming none, of any) is open; arriving does not end it, and the window marks no step further ahead (owner 27.12.2026: 22 merchant steps lay within reach of the step before and ended before they showed). Without such a `goto` the player checks it; a hidden step without one counts as done, and an `opt` step without counted elements runs beside the next step of the module and never holds the route. The position has no event: while the current step or a shown companion waits for its goal or a landing, the module checks the position once per second outside a fight.

**Companions** (`until=`, `pin`, `opt` without counted elements). From where the route reaches them they run beside the current step and never hold it. One ends when its own counted elements are done, every one of them fell away or, with none, the character reached its goal; when its `until=` target is finished; with `until=end` when the route leaves the module. A companion that ended stays ended while the route is in its module, also when its parts open again.

- A target that fell away hands its end on: the companion stays until the next step the character does.
- A companion the route opened whose span is already over stays with the step the route stopped at, so the window shows it once.
- A companion the route passed because a companion beside it had not done its quest part yet comes back once that part is done and its own span still runs.
- Companions that name each other as targets end by their own parts.
- `after=<id>` waits until that step is finished. `pin` steps come first among the companions. `hidden` steps are not shown but count: their events, goals and quests work as for shown steps.
- Goal steps beside an open turn-in (rule F9, Discord 23.12.2026). When the current step shows a turn-in (not `nowait`) of a quest that is in the log and not complete, the steps before it anywhere on the route with an objective (`complete`) or an item (`collect … for=`, not the item that starts the quest and not one the compiler marks `supply`, which only supplies the quest: no item objective of it at Blizzard, docs/ROUTE-FORMAT.md) of that quest still open run beside it as companions. The route stays where it stands; the steps in between (flights, hearthstone, accepts, areas) stay passed. A step the player checked or skipped does not come back, nor anything for a quest kept at a hint abandon. They stay while the quest is in the log, not complete and its turn-in is the current step's, whatever their module and `until=` say; nothing is saved for them. Companions name objectives and items only of quests in the log (case 7 and an item bought before its quest stay).

**Dungeon question.** The first step with a dungeon condition without an answer, whose other conditions hold and whose parts do not all fall away, stops the route with a question (`Current().question = { kind = "dungeon", key, area, part, step }`). The key is the area ID, `<area>.<part>` for dungeons that share an area. The answer is saved per dungeon; changing it applies from the current step on.

**Level notice.** The planned level of a step runs evenly through its module's level band (`lo + (hi - lo) * position / steps`). A character 3 levels or more under it falls behind the route, 3 or more over it runs ahead (`RT.GAP_BEHIND`, `RT.GAP_AHEAD`). `Current().levelGap = { kind = "behind" | "ahead", level, planned, module }` comes once per module and direction (`Route.LevelGapSeen(module, kind)`, saved in `gap`); none where the route plans less than level 10, at level 60, in a dungeon's steps and in the module of the entry (rule E2, owner 22.12.2026: the first start shows the route without a notice). The dungeon question carries the gap as `question.gap = { kind, levels }`.

**Menu and jumps.** A `choose` answer is saved per step. `jump` forward passes the steps between; a jump back inside the module (`when picked`) opens the steps from its target again and clears the answers given there.

**Entry.** At the first start with format 2 the route begins at the later of two steps: the first step of the first module whose level band reaches the character's level, and the first turn-in of the quest handed in furthest along the route (only in modules planned at most at the character's level, and never past a step that still serves a quest in the log). At login with a saved state and at a level-up the second rule is checked again from the current step; the entry only moves forward, and only if at least half of the turn-ins up to the target are handed in (`ENTRY_DONE`; a dungeon's turn-ins count only once handed in).

**Quests that fall away at the entry** (rule E1, owner 22.12.2026). At the entry every quest the route accepts at the entry step or later falls away when the character has neither taken nor handed it in, its level is known and the game shows it grey at the character's level (`XP.QuestGray`: level - floor(level / 10) - 5 up to 39, level - floor(level / 5) - 1 from 40; matches every quest colour Efficient Games recorded in Forever, levels 4 to 60). Class quests stay: every accept of the quest in the faction's route, in every module and variant, has a class filter, and together they name at most 6 classes (`RT.CLASS_BOUND`; filters that leave a class out name 7 or 8). A quest the route splits by class, one step for the shaman and one for the other classes, is no class quest. A quest stays when a quest that stays needs it: a prerequisite group of the quest facts, or a quest a `when quest done` or `when quest log` condition of its accept step names. The list is saved in `dropped` and made anew at every entry; a step whose quest parts all fall away passes by the rules above.

**Arrival** (rule E3, owner 22.12.2026). After the entry, and whenever the current step lies on another continent, the window shows the way there as long as a flight or a ride is quicker than walking. `Current()` then has the key `"_anreise"` and `arrival = { kind = "fly" | "cross", map, node }`; its step is a `goto` to the flight master or the departure and a travel line ("fly to", "travel from here to"). The goal is the place of the current step, at the entry also of the next open step with a place within 5 steps (`RT.ARRIVAL_LOOK`). A step by which the route changes the place from wherever the character stands (`hs`, `deathskip`, a teleport `cast`: Moonglade, Undercity, Thunder Bluff, Orgrimmar, `RT.TELEPORTS`) keeps its way, as the current step and while it is open as a companion beside it; a death skip only on the continent of its step (its goal, else the current step's), since dying elsewhere leads to another graveyard.

- The net comes from the route alone: flight points of the `fp` and `fly` steps of every module, flight times from the measured legs (`ns.FlightFacts.legs`), rides from the steps with a travel element. A ride lands where the route's way back departs, else at the first `goto` after it on the other continent or in the target zone (a waypoint too). On one continent a zone change is a ride only when it lands 4,000 yards or more from where it departs (`RT.RIDE_MIN`; measured over the Horde route: the zeppelin from Tirisfal Glades to Stranglethorn 14,241 yards, zone changes on foot at most 2,488). Up to two crossings between continents (Eastern Kingdoms, Kalimdor, the Skyborne's island).
- The arrival takes the way with the shortest total time: a flight from one of the 3 nearest usable flight masters (`RT.ARRIVAL_ORIGINS`) to any point, or a ride, each followed by the walk to the goal; it must save 60 seconds over walking (`RT.ARRIVAL_GAIN`). Values chosen: walk 7 yards a second, 11.2 from level 40 (a mount), 45 seconds per flight for take-off and landing, 300 seconds per ride.
- Only the open flight map says which points the character knows (in Forever `GetTaxiNodesForMap` reports every node as discovered). Before it opens every point counts as usable; a point it shows as unknown drops out, and the arrival is planned again.
- The arrival waits while a question is open and in an instance. It ends when walking is quickest; `Check` or `Skip` during the arrival ends it for that step (`arriveOff`).

**Player actions.**

| Action | Effect |
| --- | --- |
| `Check` | marks the step done (not a `nocheck` step) |
| `Skip` | marks the step skipped; its quests fall away or come back by the quest rules alone |
| `Back` | reopens the nearest earlier step that is open by the game state (a mark of the player or a step the route passed) |
| `Undo` | the state before the last check, skip, back, dungeon answer or menu answer |

**Abandon steps.** An abandon is a work step when the route accepts the same quest again later, else a hint (`info.hintAbandon`): skipping it keeps the quest, and its later turn-ins come only when it is complete. Quests accepted in a step with the hint `gruppe-spaeter` that the game shows grey (`C_QuestLog.IsQuestTrivial`) while they are in the log and not complete come as `Current().trivial`; the window offers to abandon them.

**Interface.** `Route.Format()` (1 or 2), `Route.Text(key)` (text of a hint or menu answer in the client's language, English as fallback), `Route.AnswerDungeon(yes, key)`, `Route.Choose(n, key)`, `Route.LevelGapSeen(module, kind)`. `Route.Current()` adds `companions`, `lead` (rule F9: the goal step beside an open turn-in that arrow and map lead to), `question`, `levelGap`, `trivial`, `choose = { keys, picked }`, `gear` (an equipment step) and `hintAbandon`. `Route.DialogQuests()` takes the current step, its companions and the next 3 open steps, without parts that fall away. `Route.Flights()` gives the landing point of the arrival while one runs, else the flight points of the open `fly` elements of the current step and then of its companions (hidden ones too), none while a question waits; the flight automation takes the first one the open flight map shows as reachable (format 1 gives none). `Route.Services()` gives the merchant and the innkeeper the automation may act for: `vendor` from the current step, its companions and the steps right before it that have no counted part and are done or fell away (at most 3), with the NPC of the `vendor` element, else the step's `target` NPCs, else any merchant; `home` with area, area name and `target` NPCs for the open `sethome` element of the current step or a companion, until that hearthstone is set; `bank` with what (1 take, 2 put), items and step key for the open `bank` element of the current step or a companion; none while a question waits (format 1 gives none). `Route.Quests()` gives every quest of the route. Replanning and the abandon question give nothing.

**Window.**

- The step window shows the companions with their own check box above the current step where it shows our step text (German client, owner 26.12.2026: in route order), else under it (`SF.CompanionsAbove`), the menu answers as buttons, a line for grey group quests, the dungeon question as a banner with "with" and "without" and the level notice as a banner until the next completed step (none new in a fight).
- Arrow and map follow the waypoints of the step in order. A point within its radius passes; the latest waypoint within its radius counts, so a shortcut skips the points before it. A round trip (`loop`) starts again at its first point. A round trip at a quest giver who walks a path (the step names the NPC as `target` or `scan`, takes or hands in a quest and has no `kill`, `collect`, `use` or `complete`) is a patrol: the arrow turns at the last waypoint and walks back to the first, then forward again, as the NPC does; a path that already ends on one of its earlier points loses that last point and turns at its far end; on the way back the lowest waypoint within its radius counts (`Nav.Follow`, direction per step in `Nav.dir`). Points in map percent go through `C_Map.GetWorldPosFromMapPos` and are left out while the client cannot place them.
- `pin` and `line` of the current step and its companions appear on the world map; the steps ahead show their goal.
- While goal steps run beside an open turn-in (rule F9), arrow, TomTom, the goal pin and the minimap waypoints lead to the first of them with a place among the steps the route stops at (a round trip), else to the first one among those that run beside another step; the window keeps the turn-in as the current step and the map keeps its symbol.
- A step with `danger <level>` passes hostile creatures up to that level near its waypoints. When the level lies 5 or more above the character (where Blizzard shows a creature in red, `DifficultyUtil.GetRelativeDifficultyColor`), the step window shows a red line under the step: "Enemies up to level X roam here. Follow the arrow, it leads you past them." In a step with `complete`, `kill`, `collect` or `use` the waypoints lead to the task, so the line only names the level. The character's level is `UnitEffectiveLevel`, as in Blizzard's colour (`SF.DangerLine`; not in the mini view, only for the current step).
- With map pins on, the minimap shows the waypoints still ahead of the current step as gold dots (Blizzard's `levelup-dot-gold`), the next one larger, joined by a dashed gold line from the player (`MapPins.WayDraw`, every 0.1 s, turned with `rotateMinimap`). The line is cut at 0.9 of the minimap radius; dots beyond it are hidden, the next one floats on the edge. A reached point goes; a round trip shows all its points from the next one on, a patrol the way to its turn and back.
- Up to three item buttons, one per item the character has in the bags: Blizzard's quest items of the step's quests first, then `use` items, the current step before its companions, each item once. Equipment steps and the hearthstone get none. The key binding uses the first button.
