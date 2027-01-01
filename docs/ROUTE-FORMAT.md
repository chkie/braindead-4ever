# Route format

Braindead 4ever's routes live in the repository as readable text files (`data/routes/**/*.route`). A compiler turns them into compact Lua tables (`Braindead4Ever/Routes/Data_<Faction>.lua`) that the addon loads. A linter checks every file and every one of the 56 race and class combinations before a merge. This document is the specification; the tools in `tools/routekit` implement it.

Format version: 2 (2026-12-18). Format 2 adds to format 1 and changes none of it: a file without the header line `#format 2` is a format 1 file and reads as before ([Format 2](#format-2)).

## Pipeline

```
foreign data (cloned outside the repo)
        |  python3 -m tools.routekit import
        v
data/sources/<source>/   ----merge---->  data/facts/quests.jsonl, dungeons, finds, times,
                                         npcs, flightnodes, flightedges (+ FACTS.json)

data/routes/<faction>/*.route + COMPOSE        (the source form of the route data)
        |  lint (all 56 combinations, against data/facts)
        |  compile
        v
Braindead4Ever/Routes/Data_<Faction>.lua
```

The route files are the source form of the compiled data: they are read and changed as text, and `compile` turns them into the Lua tables. Everything needed for that is in this repository. The tools that plan and measure the routes are kept outside it; they are not needed to lint, compile or change a route.

| Command (from the repository root) | What it does |
| --- | --- |
| `python3 -m tools.routekit import --polestar DIR --eglink DIR --att DIR` | reads the three sources from local clones and writes `data/sources/` |
| `python3 -m tools.routekit merge` | merges the sources into `data/facts/` with sources and status per value |
| `python3 -m tools.routekit lint [FILES]` | checks route files; without arguments all files, all 56 combinations and the facts on service NPCs and flights |
| `python3 -m tools.routekit compile` | writes `Braindead4Ever/Routes/Data_Alliance.lua` and `Data_Horde.lua` |
| `python3 -m tools.routekit check` | lint, then compile into a temporary folder and compare with the committed files (CI) |

The tools need Python 3.11 or later (standard library only). Reading All The Things needs Lua 5.1 (`scripts/setup.sh` installs it in `.tools/`).

## Sources

Only these sources may provide data (decision FD-1101 of 2026-11-01):

| Key | Source | Licence | Used for |
| --- | --- | --- | --- |
| `polestar` | Polestar forever-db, tables only (not the Polestar guides) | GPL-3.0-only | quests, levels, races and classes, givers, turn-ins, prerequisites, objectives, spawn points, map frames; service NPCs (role and class from the title, faction template, spawn points) |
| `att` | All The Things, Forever database | MIT | givers, coordinates, prerequisites, races, classes, required level; flight points with their flight master |
| `check` | cross-check of stated prerequisites (`data/sources/check/SOURCE.json`) | – | only our own quest IDs: which prerequisite group of which root is refuted; no data of the reference |
| `eglink` | EG Link output (Efficient Games) | CC BY 4.0 | measured giver and turn-in positions, faction per quest, levels and race mask, start positions; service NPCs (window opened, side, where players stood), flights (flight points of each trip, flight seconds), the XP turn-ins paid |
| `client` | World of Warcraft: Forever client tables (Blizzard Entertainment), read per client build as wago.tools exports them | – | quest XP per quest level and XP class (table QuestXP) |
| `own` | our own measurements | GPL-3.0-or-later | everything, once the data collector delivers |
| `plan` | route logic written by the team | GPL-3.0-or-later | travel steps, notes, planned levels; never IDs or coordinates |
| `route` | the Horde route of Braindead 4ever for levels 1 to 60 in format 2 | GPL-3.0-only | format 2 modules: quests, their order, waypoints, step conditions, dungeon switches; quest XP, prerequisites and minimum levels still come from the sources above |

No other addon, database or website is a source; their data never goes into a file. Credits and licence texts: `NOTICE`.

No names or texts from the game go into the repository: quest and item names come from the client at runtime (`C_QuestLog.GetTitleForQuestID`), in the player's language.

## Facts (`data/facts/quests.jsonl`)

One JSON object per quest. Every field that holds a value from a source has the form `{"v": value, "src": [sources that agree]}`; positions also have `seen` (all sources that gave a position) and `roots`. Every record has `"status": "unbestätigt"`.

Rules applied by `merge` (decided 2026-11-01, revisable; Blizzard first since 2026-12-21):

0. **Blizzard first.** For every field the value EG Link recorded from the game wins (quest cache: level, minimum level, race mask, quest kind, XP class, objectives in the order of the quest log; quest windows: giver, ender and their positions). A field EG Link gives no value for keeps the value the facts released with 0.9 hold (tag `v0.9.13`, `FACTS.json` `rules.released`), unchanged; a quest that was not released carries EG Link values and our own observations only (classes and prerequisite state stay empty or `unknown`). A race mask of "all races" in the quest cache states no restriction and no side. Givers and enders EG Link saw come first, released ones it did not see follow. A released objective with the same ID as one of EG Link's keeps its position; released event objectives are added; the positions of the other released objectives stay under `places` (where the creature or object is). Rules 1 to 4 and 6 describe how the released values came about.
1. **Roots.** `polestar`, `att` and `eglink` count as separate roots. For a new quest (ID 70000 and above) Polestar and EG Link agreeing count as one root, because Polestar takes part of its new-quest data from EG Link.
2. **Positions.** EG Link (measured) wins over Polestar (spawn point) over ATT (map percent). Positions agree within 10 yards. On the four maps whose frame changed in Forever (Mulgore 1412, Eastern Plaguelands 1423, Redridge Mountains 1433, Stormwind City 1453) map-percent coordinates are not used. The zone of a bare world point is the zone frame that contains it, preferring the quest's ATT zone and then the zone most quests of the same Polestar `zone_area` were measured in.
3. **Prerequisites.** Groups of quest IDs; one ID per group is enough. Breadcrumb quests are never required. Before the decision, groups listed in `data/sources/check/prereq.jsonl` are dropped: a group one root states for a Classic quest, which our other root lists without it and a reference database does not know as a prerequisite either (two against one). The record keeps them under `pre.refuted` (basis `check-refuted` when none is left). The state is
   - `secured` when at least one root states the prerequisites and no root states something else (a root that names a subset agrees), or when a Classic quest (ID below 70000) has none in any root, or when a new quest has none in both Polestar and ATT in a level band where both roots state prerequisites for at least half of the new quests they list (measured: levels 1 to 10 only, see `data/facts/FACTS.json`);
   - `conflict` when roots state different prerequisites;
   - `unknown` otherwise.
4. **Levels.** Quest level from EG Link, then Polestar; minimum level from EG Link, then ATT, then Polestar; Polestar's placeholder minimum level 1 for quests above level 5 is ignored.
5. **Band.** Quests up to quest level 60 (until 0.9: minimum level up to 30, quest level up to 34).
6. **XP.** `xp` is the full quest XP: the client table QuestXP at the quest level and XP class (`xpd` of EG Link's quest cache) times the multiplier (`xpm`, a 32-bit float as in the client), rounded as the client does (to 5 up to 100, to 10 up to 500, to 25 up to 1000, else to 50); XP class 0 pays nothing. When the turn-ins EG Link measured in the newest build that measured the quest (characters at most 5 levels above it, not at the level cap) paid less, that value counts (`basis: "turn-in"`); bonuses of a character only add. Without level or XP class the released value stays. The addon applies the level reduction itself and prefers the client's value while the quest is in the log (`docs/ROUTE-RUNTIME.md`).

## Prerequisites from follow-up chains (`data/facts/chains.jsonl`)

For quests of the route that have no record in `quests.jsonl`, prerequisites come from the game's follow-up chains: the quest cache names quest q as the follow-up of quest p (`nextQuestId`, EG Link). One JSON object per quest: `{"q": q, "pre": [[p, ...]], "src": ["eglink"], "field": "nextQuestId", "build": newest build read}`. The group holds every quest whose follow-up is q; one of them is enough.

Breadcrumbs are left out, and so are chains the route itself does not follow (it gives q without a predecessor before it). A quest gets its group when the route hands one of its predecessors in before the accept. The compiler adds these groups after the facts' groups (§Compiled form, `quests`).

## Service NPCs and flights (`data/facts/npcs.jsonl`, `flightnodes.jsonl`, `flightedges.jsonl`)

Facts for the plan elements `train`, `sethome` and `fp` and for planning flights (added 2026-11-03, Welle 10). The routes use them since 0.9.1 for their `train`, `sethome`, `hs`, `fp` and `travel fly` steps; the facts themselves are not in the compiled data. `merge` writes them (`tools/routekit/services.py`); every value has `src`, every record `"status": "unbestätigt"`.

**Service NPCs**, one record per role and NPC, sorted by NPC ID:

```json
{"id": 198, "role": {"v": "trainer", "src": ["polestar"]},
 "class": {"v": 8, "src": ["polestar"]}, "side": {"v": "A", "src": ["polestar"]},
 "pos": {"v": [1429, -188, -8851.5], "src": ["polestar"], "seen": ["polestar"], "roots": 1},
 "zone": 1429, "status": "unbestätigt"}
```

- `role`: `trainer` (class trainer), `innkeeper` or `flightmaster`. Polestar chooses by title (`<Class> Trainer`, `Innkeeper`, `Gryphon Master`, `Wind Rider Master`, `Hippogryph Master`, `Flight Master`, `Bat Handler`); EG Link by the window a player opened (`Binder`, `TaxiNode`, a trainer list of trainer type 0); ATT by the flight master of a flight point. Titles and names are read, never written.
- `class` (trainers only): classID from Polestar's title. A trainer without it is left out: EG Link's trainer type 0 also covers pet trainers, weapon masters and riding instructors (measured 2026-11-03).
- `side`: `A`, `H` or `B` (both). EG Link (as the game showed it) wins over ATT (races of the flight point) over Polestar. Polestar's side is derived from the faction template: per template, the quests NPCs with it give and take count by quest side; one side when at least 95 % of the one-faction quests have it and there are at least 3, both sides when both factions have such quests and quests for both are at least half of all, otherwise none. On the merge of 2026-11-03 all 50 NPCs with an EG Link side and all 32 with an ATT side agreed with the derived side. A source that states another side goes to `alt`.
- `pos`: as for quests, EG Link (where a player stood at the open window) before Polestar (spawn point) before ATT (map percent, not on the four changed maps); agreement within 10 yards. Polestar takes part of its Forever data from EG Link, so for service NPCs the two count as one root.
- `zone`: the uiMap. A bare world point (Polestar) lies in several zone rectangles at zone borders (Darkshire inside the frame of Deadwind Pass, Ratchet inside Durotar's); it takes the map of another source within 50 yards, else the zone that most EG Link positions within 150 yards name, else the smallest frame.
- `node` (flight masters): the flight point, from EG Link and ATT.
- Only NPCs in a route zone are kept: the zones in `tools/routekit/game.py` `ZONES` (the zones of levels 1 to 34 and the capitals; `FACTS.json` `rules.serviceZones`).

**Flight points**, one record per point (`node` is the flight point ID the client reports as `nodeID`): `src` (sources that name the point), `masters` (flight master NPC IDs), `side`, `pos` (the flight master's position, else ATT's coordinate), `zone`. All points of the sources are kept, also outside the route zones, so a trip through a point outside them can be planned.

**Flight legs**, one record per direct leg, directed, key `<from>><to>`:

```json
{"key": "10>11", "from": 10, "to": 11, "src": ["eglink"], "trips": 1,
 "seconds": {"v": 112, "src": ["eglink"], "flights": 4}, "status": "unbestätigt"}
```

- A leg exists only when a source flew it: two consecutive flight points of a trip in EG Link (`flights.json`, `hops`) or in our own records. No leg is derived from anything else, also not the way back. The stops of a trip depend on the points the character knows (EG Link saw 22>80 both through 25 and through 77 and 25); every sequence seen counts.
- `seconds` measured: the median of the flights of a trip flown without a stop (one sequence of two points), our own before EG Link; trips with the Legacy talent Frequent Flier do not count.
- `seconds` model value: `{"v": n, "basis": "model"}`, the straight distance between the two flight points times the median seconds per yard of all measured legs (`FACTS.json` `flightModel`; 2026-11-03: 0.0484 s per yard over 25 legs, about 20.7 yards per second). Leaving one measured leg out at a time, the model missed it by 22 % in the median and 34 % at most; the measured legs of nine trips with stops added up to the measured trip within 0 to 7 % (median 0.6 %), so a trip with stops costs the sum of its legs. Measured values replace the model value at the next merge.
- Whole trips (`data/facts/flighttrips.jsonl`): `{"key": "11>21>20>18", "path": [11, 21, 20, 18], "seconds": {"v": 572, "src": ["eglink"], "flights": 3}, "status": "unbestätigt"}`, one record per trip with stops that was seen with this one sequence of flight points only, without Frequent Flier; the median of its flights, our own before EG Link. Single trips stray from the sum of their legs (82 trips measured 2026-12-21: median -2 s, -158 to +90 s); where the whole trip is measured, its value replaces the sum.

Own measurements come from the data collector (records `taxilegs`, `flight`, `land`, docs/STATUS.md) through `observe` into `data/sources/own/flights.jsonl` (same layout as EG Link's, legs from the flight master's map as `leg:<a>><b>`); landings outside 5 to 1800 seconds are dropped (chosen values). Legs and seconds other players sent in the game in version 0.9 come along in its exports (below) and go into the same file: legs as `leg:<a>><b>`, seconds as `net:<a>><b>`, counted with the own ones.

**In the addon:** `Routes/Data_Flights.lua` holds the flight points with their positions, every leg with its seconds (measured or model value, 0 without a value) and the measured whole trips (`trips`, keyed by their flight points), generated by `compile` from `flightnodes.jsonl`, `flightedges.jsonl`, `flighttrips.jsonl` and `FACTS.json` `flightModel`. `Routes/FlightTime.lua` shows the flight time in the flight step from them (docs/ROUTE-RUNTIME.md §Flight time). Tests: `tools/tests/test_services.py`, `spec/flight_time_spec.lua`.

## Flights in the exchange

Version 1 sends nothing to other players; this exchange belonged to version 0.9. The format stays described here because exports of version 0.9 carry these records and the decoder and `tools/routekit` still read them.

Flight legs and measured flight seconds reach other players in the game and with them every export, without adding traffic to the hidden channel (plan "Flugdaten im Austausch", Welle 11, 2026-11-03; owner, 2026-11-03: why do the flight data stay with the player instead of going through the exchange?). Before, they stayed in the own records. In the addon they are not used for the route yet; routes come from the facts above.

Code that reads them: `decoder/decode.mjs` (`--flights`), `observe` in `tools/routekit`.

**Message `h`**, one directed leg, printable ASCII:

```
h;1;<from>;<to>;<seconds>
h;1;2;5;135
```

`from` and `to` are flight point IDs as the client reports them in `nodeID`; `seconds` is one flight from `from` to `to` without a stop, from the choice at the flight master to the landing, or 0 when only the connection was seen (a leg of the flight master's map, or seconds that cannot be checked). Nothing else: no map, no position, no name, no token, no time. Readers that do not know `h` skip it without counting it as broken.

**Flight vault** (`BraindeadForeverCollectDB.flights`): per leg the independent sources and measured flights this client knows, the last five measured seconds and whether the player saw it; the flight points seen at the player's own flight masters; the received messages taken, for the export (2000, the oldest give way). Sender names live in session tables only.

- **Sources:** the own observation (once), each other player once per leg and session, the facts (once). **Measures:** own and received seconds plus the flights the facts measured.
- **Checks:** both flight points in the facts or seen at an own flight master; not a leg to itself and not across two continents; seconds from 5 to 1800 and from 0.3 to 3 times the model value (straight distance of the facts' points times `secondsPerYard`, 0.0484 on 2026-11-03). A leg that fails is dropped. Seconds that cannot be checked (a point without a position in the facts) count as the connection only. A 5-second flight over the 3.0 km of 22>38 (model 159 s) is dropped.
- **Saturation:** a message about a leg goes out (sent or relayed) only while it adds something for others: the connection while the client knows it from fewer than 3 sources, seconds while it has fewer than 3 sources or fewer than 5 measured flights. So the flight messages fall as the network becomes known.

**Sending.** A flight without a stop that passes the checks and adds something is offered like a find: to the group at once, to guild and channel 30 to 90 s later (once per leg and session). The legs of a flight master's map and what came from group or guild are relayed on the hidden channel only, each leg once per session, the player's own legs first, then the newest, one message per 10 s at most, only while no own find is due there and the queue is less than half full, and never in a fight or an instance. A leg heard on the channel in this session is not relayed. On the channel every flight message needs a credit of the find pool of the channel budget ([RUN-TIMES.md](RUN-TIMES.md) §Channel budget): flight legs take no share of their own, so the channel carries no more than before; they use credits no own find is waiting for. A received leg counts towards the sender's limit of 40 finds in 5 minutes.

**Export.** The PM1 export carries the received messages taken and not exported yet under the key `flights`, `flightsFrom` is the sequence number of the first, so overlapping exports count each message once. `node decoder/cli.mjs --flights < export.txt` writes them as CSV (`from,to,seconds`); `observe` adds them to `data/sources/own/flights.jsonl` (above). A measurement relayed to several exporting players counts once per export.

**Chosen values**

| Value | Where | Setting |
| --- | --- | --- |
| Sources after which a connection is not sent | `Flights.SOURCES_MIN` | 3 |
| Measured flights after which seconds are not sent | `Flights.MEASURES_MIN` | 5 |
| Model band | `Flights.MODEL_LOW`, `Flights.MODEL_HIGH` | 0.3 to 3 times the model value |
| Seconds of a flight | `Flights.SECONDS_MIN`, `Flights.SECONDS_MAX` | 5 to 1800 (as `observe`) |
| Relay gap | `Flights.RELAY_GAP` | 10 s |
| Legs, flight points seen, messages kept for the export | `Flights.LEGS_MAX`, `NODES_MAX`, `EXPORT_MAX` | 1000, 500, 2000 |

## NPCs of the step texts

Accept and turn-in steps name the quest giver and the turn-in NPC (M4). `compile` writes `Braindead4Ever/Routes/Data_Npcs.lua` from `data/facts/quests.jsonl`: per faction a function (only the played faction's table is built), per quest `{ giver, sources, turn-in, sources, status }`.

```lua
ns.NpcFacts.Alliance = function()
	return {
		[33] = { 196, 3, 196, 1, 0 },   -- giver NPC, sources bit field, turn-in NPC, sources, status
		[2] = { 0, 0, 12696, 5, 0 },    -- 0: the sources name no single NPC (an item starts quest 2)
	}
end
```

- NPC IDs only, never names: the addon takes the name from the client in the player's language (creature cache or learned when the player meets the NPC, `Braindead4Ever/UI/NpcNames.lua`), so no English name shows in another client.
- An NPC is kept only when the fact names exactly one NPC and nothing else (no item, no object); with two givers the step stays without a name.
- Every quest the faction can take (side of the faction, both or unknown), not only the quests of the routes, so a route change needs no new table. Sources and status as in the facts (bit field as for elements, status 0 = unbestätigt).

Tests: `spec/ui_npcnames_spec.lua`, `tools/tests/test_routekit.py` (`Compiler`).

## Route files

UTF-8, one module per file, `data/routes/<faction>/<module>.route`. `--` starts a comment (outside quotes).

### Header

```
#module  a-speed-start-elwynn      unique key: letters, digits, hyphens
#kind    start                     start | core | class
#faction Alliance                  Alliance | Horde
#mode    speed                     speed | explorer
#levels  1-10                      planned level band
#for     race=HUMAN                optional module filter
#text    Wald von Elwynn           optional description (block list applies)
#label   vorläufig                 vorläufig | stabil
#version 1                         integer, raised on every change of content
#sources polestar=2026.10.1@463c52c att=f8d538a eglink=572beca
#optional beruf 97915 97916        optional: quests the route offers with a choice (kind beruf)
```

`#optional <kind> <quest IDs>` names quests of the module that the route offers instead of requiring them (owner 2026-11-10: Camping 101 in every start zone, "deutlich wegklickbar", both modes). The only kind is `beruf` (profession quests). Every ID must be a quest the module accepts; the steps stay as they are. The compiler writes `optional = { beruf = { … } }` into the module; the runtime asks once per module (docs/ROUTE-RUNTIME.md §Optional quests).

`#label stabil` is reserved for sections with 20 measured runs whose median moved less than 5 % between two weekly releases (Plan, stable rule). Until the data collector delivers, every module is `vorläufig`.

### Steps

```
@a783 lv=1 << race=HUMAN class=WARRIOR !return "Klassenquest"
  accept 783                         | src=polestar,att status=unbestätigt
  goto 1429 -136.5,-8933.5 r=10      | src=polestar,att status=unbestätigt roots=2
```

- `@<id>`: step ID chosen by the author, unique in the module, never renumbered. Progress is stored by module key and step ID, never by line. The builder uses `a<quest>` (accept), `c<quest>` (objectives), `t<quest>` (turn-in) and `r<uiMapID>` (travel).
- `lv=<n>`: planned level at this step.
- `<< filter`: who sees the step (below).
- `!return "<reason>"`: the step goes back into a zone the route has left before; the reason is required.

### Elements

| Element | Meaning | Source required |
| --- | --- | --- |
| `accept <quest>` | take the quest | data source |
| `complete <quest>` | finish all objectives | data source |
| `turnin <quest>` | hand the quest in | data source |
| `collect <item> <count>` | have the items in the bags | data source |
| `goto <uiMapID> <wx>,<wy> [r=<yards>]` | go to a world position; `wx` is the west axis (second value of `UnitPosition`), `wy` the north axis (first value) | data source |
| `travel <how> <uiMapID>` | change zone; `how` is walk, fly, boat, zeppelin, airship, tram, portal or hearth | `plan` or data |
| `hs`, `sethome`, `fp`, `train` | use or set the hearthstone, get a flight path, visit the trainer | `plan` or data |
| `xp <level>` | reach a level | `plan` or data |
| `note "<text>"` | a hint for the step, infinitive style | `plan` |

Every element ends with `| src=<sources> status=<status>`, optionally `roots=<n>` on `goto`. `status` is `unbestätigt` or `bestätigt`; `bestätigt` needs `own` in `src`.

A step's zone is the target of its last `travel` element, else the map of its `goto`. Several `goto` in one step must be in the same zone.

### Filters

`race=` and `class=` with comma-separated tokens; a leading `!` negates the whole list. Dimensions are combined with AND, tokens with OR.

| Race token | raceID | Class token | classID |
| --- | --- | --- | --- |
| HUMAN | 1 | WARRIOR | 1 |
| DWARF | 3 | PALADIN | 2 |
| NIGHTELF | 4 | HUNTER | 3 |
| GNOME | 7 | ROGUE | 4 |
| SKYBORNE_A | 95 | PRIEST | 5 |
| ORC | 2 | SHAMAN | 7 |
| UNDEAD | 5 | MAGE | 8 |
| TAUREN | 6 | WARLOCK | 9 |
| TROLL | 8 | DRUID | 11 |
| SKYBORNE_H | 96 | | |

Both Skyborne races report `raceFile` "Skyborne"; the addon tells them apart by raceID (brain chapter 14). The allowed combinations are the 56 rows of the client table `CharBaseInfo` (`tools/routekit/game.py`).

### Composition (`data/routes/<faction>/COMPOSE`)

```
#faction Alliance
#mode speed
start a-speed-start-elwynn << race=HUMAN
core  a-speed-core-01-1436 a-speed-core-02-1432 ...
insert after a-speed-core-01-1436 a-speed-class-human-priest-01 << race=HUMAN class=PRIEST
```

The route of a combination: the first `start` module whose filter applies, then for each anchor (`start`, then every core module in order) the core module itself and the `insert` modules after it whose filter applies. A mode without any `start` line begins with its first core module (version 1 starts at level 22).

## Format 2

Format 2 (2026-12-18) carries the Horde route for levels 1 to 60 of version 1: steps that apply only under conditions, steps that run beside others, round trips, waypoints, dungeon switches and helper steps. Everything of format 1 stays valid in a format 2 file. Parser (`tools/routekit/routefmt.py`), linter and compiler read format 2; the runtime follows with the version 1 routes.

### Header

```
#format  2                         required for everything in this section
#src     route unbestätigt         sources and status of every line without its own "| src=... status=..."
```

`#src` holds the sources (comma-separated, as in `src=`) and the status. A line with its own provenance keeps it. Both lines are format 2 only.

### Step options

```
@k0412 lv=31 opt until=k0415 << race=TAUREN or race=ORC,TROLL class=SHAMAN or class=HUNTER
```

| Option | Meaning |
| --- | --- |
| `opt` | optional step: the route passes it without asking when none of its parts can be done for the character |
| `until=<id>` | companion step: shown beside the following steps until step `<id>` is done, or until its own counted parts are done; it never holds up the steps it accompanies |
| `until=next` | as `until=<id>`, with the next step of the module |
| `until=end` | companion step that ends only with its own counted parts, at the latest with the module |
| `after=<id>` | the step comes only after step `<id>` of the same module is done |
| `loop` | the step's `goto` points form a round trip that repeats (a patrol, an area to clear); with a `target` or `scan` NPC, an `accept` or `turnin` and no `kill`, `collect`, `use` or `complete` the arrow walks it back and forth (docs/ROUTE-RUNTIME.md) |
| `pin` | the step stays on top of the step window until its own parts are done |
| `hidden` | the step is not shown; it runs in the background (detection only). A hidden step may have no element: it marks a place in the module that `until=`, `after=` or `jump` name, and it counts as done (with `after=` once that step is done) |
| `nocheck` | the player cannot check the step by hand |
| `group=<n>` | the step needs a group of `n` players (2 to 5) |
| `group` | the step is group content; the size is not given |
| `solo` | the step can be done alone although it belongs to group content |
| `pair=<id>` | the step belongs to a hearthstone pair whose first step is `<id>`: neighbouring steps with `unless cooldown item 6948 >0` and `when cooldown item 6948 >0` are one choice (docs/ROUTE-RUNTIME.md) |

`<id>` names a step of the same module, `<module>/<id>` a step of another module of the route. A step can carry several options; `until=` and `after=` at most once each.

**Filter alternatives.** In format 2 a filter can list alternatives separated by `or`; the step applies when one of them applies. Each alternative is a filter as in format 1. The example applies to every Tauren, to Orc and Troll Shamans and to every Hunter.

### Conditions

A condition is a line of its own in a step, before or between its elements. `when` holds when the condition holds, `unless` when it does not. A step applies only while all its conditions hold; how the runtime treats a step whose condition does not hold is part of the runtime rules (docs/ROUTE-RUNTIME.md). A condition line may carry its own filter (`<< …`) and provenance like an element.

```
  when quest log 440                  | src=route status=unbestätigt
  unless zone 1458
  when level <25
  when item 4831 >=1
```

| Condition | Holds when |
| --- | --- |
| `quest log <ids>` | one of the quests is in the quest log |
| `quest done <ids>` | one of the quests is handed in |
| `quest complete <ids>` | one of the quests is in the log with all objectives done |
| `quest open <ids>` | one of the quests can still be taken: neither handed in nor in the log |
| `level <op><n>` | the character's level compares as given; `level <op><n>+<points>` compares level and the points into it (`unless level >7+3960`) |
| `zone <uiMapID>` | the character is in this zone (or in a map inside it) |
| `area <areaID>` | the character is in this area (subzone) |
| `item <itemID> <op><n>` | the count in the bags compares as given |
| `gear <slot> <stat> <op><value>` | the item in inventory slot `slot` (1 to 19) compares as given; `stat` is `dps`, `armor` or `quality` (0 poor to 5 legendary); an empty slot counts as 0 |
| `money <op><copper>` | the character's money compares as given |
| `worth <op><copper>` | the character's money plus the sell value of the grey items in the bags compares as given, what the merchant step sells; other items and the gear worn do not count (a step that ends once the loot is worth an amount: `unless worth >=10`) |
| `cooldown item <itemID> <op><seconds>`, `cooldown spell <spellID> <op><seconds>` | the remaining cooldown compares as given |
| `aura <spellID>` | the character has the aura |
| `home <areaID>` | the hearthstone is bound to this area |
| `skill <skillLineID> <op><n>` | the profession or riding skill compares as given (not learned: 0) |
| `rep <factionID> <op><standing>` | the reputation compares as given; standing is `hated`, `hostile`, `unfriendly`, `neutral`, `friendly`, `honored`, `revered` or `exalted` |
| `dungeon <areaID>[.<part>]` | the player chose to do this dungeon (dungeon switch); the area ID of the dungeon, as the area the player enters at its portal or as the client's zone of its dungeon quests; `.part` (1, 2, …) tells apart dungeons that share one area, such as the wings of Dire Maul (`dungeon 2557.1`) |
| `rules hardcore` | the character plays under hardcore rules |
| `realm hardcore` | the realm is a hardcore realm |
| `play auction` | the player uses the auction house |
| `play selffound` | the player plays without trade |
| `play group` | the player follows the group version of a place where the route also has a solo version (a step with the option `solo`); steps with the option `group` and no solo version beside them carry no such condition |
| `phase <n>` or `phase <n>-<m>` | the content phase of the range is on the realm (version 1: Forever has all content, ranges that reach phase 4 hold) |
| `spell <spellID>` | the character knows the spell |
| `picked <id> <n>` | the player gave answer `<n>` (1 to 9) at the `choose` of step `<id>` of the same module; `unless picked` holds with another answer or none |
| `flight <node>` | the character knows flight point `<node>` (`nodeID` of the client, asked with `C_TaxiMap.GetTaxiNodesForMap` on the player's continent); a point the client cannot tell about (another continent) counts as known |

`<ids>` is a comma-separated list of quest IDs; `all:` before the list (`quest done all:549,1066`) needs all of them instead of one. `<op>` is one of `<`, `<=`, `=`, `>=`, `>` and is always written. Quest, item, spell, zone, area, faction, skill line and instance values are game IDs.

### Elements

Format 2 extends some elements of format 1 and adds new ones. The column "counted" says whether the runtime waits for the element (as in format 1) or shows it as help.

| Element | Meaning | Counted |
| --- | --- | --- |
| `accept any <ids>` | take one of the quests (repeatable quests) | yes |
| `accept <quest> manual` | take the quest; the quest automation never takes it, at no accept of the route (owner 27.12.2026), the player accepts it himself | yes |
| `complete <quest>.<n>` | finish objective `n` (from 1) of the quest; `complete <quest>` stays "all objectives" | yes |
| `turnin <quest> [reward=<n>] [nowait]` | hand the quest in; `reward` is the reward to choose (from 1); `nowait`: the step shows the turn-in and waits for it only while its quest is in the log and complete (owner 27.12.2026; `TURNIN_NOWAIT` in `tools/routekit/compiler.py` switches `nowait` off) | yes; with `nowait` only while the quest is complete |
| `turnin any <ids>` | hand in one of the quests (repeatable quests) | yes |
| `collect <item> <count> [for=<quest>[.<n>]]` | as format 1; `for` names the quest (and objective) the items are for | yes |
| `goto <uiMapID> <wx>,<wy> [r=<yards>] [via]` | as format 1; `via` marks a waypoint on the way to the next `goto`, passed by walking by | no |
| `goto <uiMapID> <x>%,<y>% [r=<yards>] [via]` | the same in map percent, for maps without a known frame | no |
| `travel <uiMapID>` | change zone without a fixed way; `travel <how> <uiMapID>` stays | yes |
| `area <areaID> [inside]` | reach the area; `inside`: inside the instance portal | yes |
| `fly <node>` | take a flight to flight point `node` (`nodeID` of the client) | yes |
| `fp <node>` | get the flight path of `node`; `fp` stays | yes |
| `sethome <areaID>` | bind the hearthstone to the area; `sethome` stays | yes |
| `learn <spellID>` | learn the spell (trainer, book, pet) | yes |
| `xp <level>+<points>` | reach the level and that many points into it; `xp <level>` stays | yes |
| `skill <skillLineID> <value>` | raise the skill to the value | yes |
| `rep <factionID> <standing>` | reach the standing | yes |
| `abandon <quest>` | abandon the quest | yes |
| `destroy <item>` | delete the item from the bags | yes |
| `equip <item> <slot>` | equip the item in the inventory slot | yes |
| `bank take <items>`, `bank put <items>` | take the items out of the bank or put them in (comma-separated item IDs) | yes |
| `stable` | hunter: stable the pet or take it out | no |
| `deathskip` | die on purpose and revive at the spirit healer to travel | no |
| `use <item> [for=<quest>]` | button for the item; `for` treats it as an item of that quest | no |
| `cast <spellID>` | cast the spell (or click the object that casts it) | no |
| `vendor [<npc>]` | sell, repair and restock, at the NPC when given | no; a step with no counted element waits for the merchant window (owner 27.12.2026) |
| `dialog [npc=<npc>] [choices=<n>,...] [option=<id>]` | choose dialog options (by position or by option ID) | no |
| `target <npc>` | target button for the NPC | no |
| `kill <npc>` | the creature to kill, marked on the map and as target | no |
| `scan <npc>` | warn when the creature is near | no |
| `line <uiMapID> <x>,<y> <x>,<y> ...` | a path on the map, in map percent | no |
| `pin <uiMapID> <wx>,<wy>`, `pin <uiMapID> <x>%,<y>%` | an extra map pin | no |
| `timer <seconds>` | a countdown (an event the player waits for) | no |
| `hint <key>` | a hint text from the text table, in the player's language | no |
| `link "<url>"` | a link the player can copy | no |
| `jump <id>`, `jump <module>/<id>` | when the step becomes current and its conditions hold, the route goes on at step `<id>`, a later step; the steps between count as passed. Inside the module a step with `when picked` may jump back: the steps from `<id>` on are open again and answers given there are cleared | no |
| `danger <level>` | the highest level of the hostile creatures near the step's waypoints; the step window warns when it lies 5 or more above the character | no |
| `choose <key> ...` | the step window offers 1 to 9 answers, one text key of the text table each; the answer is remembered and the step is done, also without an answer when its other counted parts are done | yes |
| `text <key> [quests=<ids>] [flytime]` | one line of our step text (German only for now). Where the client's language has a text for every text element of the step, these lines stand in the step window in place of the line the elements build, one below the other, with the first open objective and its counter below them; other clients keep the line of the elements. `quests=` drops the line once none of these quests has a part left in the step (accept done, quest gone); `flytime` adds the flight time of the step's `fly`. Placeholders `{quest:N}`, `{item:N}`, `{spell:N}`, `{area:N}`, `{npc:N\|label}`, `{mob:N\|label}` (name from the client, else the label), `{npc\|label}`, `{mob\|label}`, `{item\|label}`, `{obj\|label}` (the label) and `{warn}…{/warn}` (red) | no |

NPC, item, spell, flight point and area values are game IDs; names come from the client at runtime.

**When a step is done.** A step is done when its counted elements are done (counted elements of quests that fall away do not count). A step without counted elements is done when the character reaches its last `goto` that is not `via`, within its radius (`r`, default 10 yards); without such a `goto` the player checks it. An `opt` step without counted elements runs beside the next step of the module and never holds the route; a `hidden` step without counted elements and without such a `goto` counts as done. Details: docs/ROUTE-RUNTIME.md §Format 2.

**Text table** (`data/routes/<faction>/TEXTS`): one line per text and language, `<key> <locale> "<text>"`, for example `hint-ring deDE "…"`. `key` is lowercase letters, digits and hyphens; every key a `hint` or `choose` names needs `deDE` and `enUS`; a key a `text` names has `deDE` only (owner 26.12.2026: English clients keep the line of the elements until the English step texts come) and no `hint` or `choose` names it. The block list (linter rule `sperrliste`) applies to the table.

## Building blocks and modes

- **Start modules**: one per start zone and faction (Elwynn Forest, Dun Morogh, Teldrassil, Durotar, Mulgore, Tirisfal Glades, Zephras Isle for each faction). Start zones per race are measured by EG Link (`data/sources/eglink/starts.jsonl`). Class quests inside the start zone are steps with a class filter.
- **Core route**: one per faction, split into zone blocks with a level band each. Class quests that stay inside a block's zone are steps with a class filter.
- **Class inserts**: per race and class, the class quests in zones the route does not visit (capitals, Moonglade); placed after the start module or after the core block whose level band reaches the quest's minimum level. Their travel steps carry `!return "Klassenquest"`.
- **Speed** (`#mode speed`): no breadcrumbs, no quest with a conflicting prerequisite. A quest whose prerequisite no source knows (`unknown`) is in only when its giver stands within 60 yards of a step of the same module that accepts or turns in a quest with secured prerequisites, a place the route visits anyway; the runtime lists it under `unsure` and skips it when it is not offered. A quest started by an item is in only when Polestar's item sources name a creature or object that drops the item; its `accept` step leads to where the item drops.
- **Explorer** (`#mode explorer`): also quests with an unknown or conflicting prerequisite and breadcrumbs. Known prerequisites are still enforced.

These are computed routes, not played ones. Until our own measurements arrive, the planned levels (`lv`) stay planning values. How the routes measure: [ROUTE-METRICS.md](ROUTE-METRICS.md).

## Linter

Run per file and per combination (56 combinations, both modes). Each error has a code:

| Code | Rule |
| --- | --- |
| `syntax`, `kopf`, `schritt` | syntax, required header lines, unique step IDs, no empty step |
| `herkunft` | every element names its sources (`src=`) |
| `quelle` | only sources allowed by FD-1101; data elements need a data source |
| `beleg` | the named sources really hold the quest (data/facts), and a `goto` lies within 10 yards of a position those sources give for a quest of the step, or, in a step with `train`, `sethome`, `fp` or `travel fly` (the flight lands at a flight master), for a class trainer, innkeeper or flight master (or flight point) whose side is not the other faction |
| `status` | status given; `bestätigt` only with `own` |
| `label` | no section is `stabil` without measurements |
| `sperrliste` | block list in notes and `#text`: typical AI phrases (for example "tauche ein", "nahtlos", "mühelos", "episch"), exclamation marks, emoji |
| `karte` | a `goto` lies on its map (catches swapped axes); known travel targets |
| `fraktion` | quest belongs to the module's faction |
| `filter` | a quest only some races or classes can take has a filter that is not wider; per combination: every accepted quest is available to it |
| `stufe` | planned level within `#levels`; minimum level not above the planned level; quest level at most 2 above it |
| `speed` | Speed modules contain no quest without a secured prerequisite, except one with an unknown prerequisite whose accept lies within 60 yards of a step of the module that accepts or turns in a quest with secured prerequisites |
| `reihenfolge` | per combination: accept before objectives and turn-in, no quest taken twice |
| `vorquest` | per combination: a prerequisite is handed in before the follow-up is accepted |
| `gegenstand` | per combination: a quest with items to bring is handed in only after `complete` or `collect` of all items |
| `reise` | per combination: every zone change has a `travel` element |
| `ruecksprung` | per combination: no return into a zone left earlier without `!return "<reason>"` |
| `compose` | every combination gets a route; modules exist and match faction and mode |

**Format 2 modules.** The route decides what the player does (version 1); the content rules `beleg`, `stufe`, `speed`, `vorquest`, `filter`, `gegenstand`, `reise`, `ruecksprung` and `reihenfolge` apply to format 1 modules only. For a format 2 module the linter checks `syntax`, `kopf` (no `#optional`), `schritt`, `herkunft`, `quelle` (data sources, `plan` and `route`), `status`, `sperrliste`, `karte` (also for `pin`, `line`, `travel` and `when zone`), `fraktion` (an accepted quest the facts know as the other faction's) and:

| Code | Rule |
| --- | --- |
| `text` | every `hint` and `choose` key has a `deDE` and an `enUS` line in the text table, every `text` key a `deDE` line and no other; no key is named by `text` and by `hint` or `choose`; the table itself parses |
| `verweis` | per combination: a step with `after=` and every `jump` name a step this combination sees; `until=`, `after=` and `jump` into another module name a module of the combination's route; a `jump` into another module goes forward |

A step with `until=` whose target the combination does not see stays a companion until its own counted parts are done.

Without file arguments the linter also checks the facts on service NPCs and flights, with the same codes: `herkunft` (a value without `src` that is not marked `"basis": "model"`), `quelle` (a source FD-1101 does not allow), `status`, `karte` (position on its uiMap, `zone` equal to that map, service NPCs in a route zone), `beleg` (legs and flight masters name known flight points), `fakt` (unknown role, trainer without class). Counter-checks for each in `tools/tests/test_services.py`.

Acceptance (Plan, work package 5): ten prepared errors in `tools/tests/fixtures/bad` (one per rule: herkunft, quelle, sperrliste, gegenstand, vorquest, ruecksprung, reise, filter, speed, label) are each found with exactly their code; the clean route in `tools/tests/fixtures/good` passes. The fixtures use made-up quest IDs (900001 and up).

## Compiled form

`Braindead4Ever/Routes/Data_<Faction>.lua` sets `ns.RouteData.<Faction>` to a function that returns the data, so only the played faction's tables are built. `Braindead4Ever/Routes/Routes.lua` puts a route together (`ns.Routes.Steps(faction, mode, raceID, classID)`).

```lua
{
  format = 1, faction = "Alliance", sources = "...",
  modules = {
    ["a-speed-start-elwynn"] = {
      kind = "start", mode = "speed", levels = { 1, 10 }, label = "vorläufig", version = 1,
      r = { 1 },                             -- module filter: raceIDs (r) and classIDs (c)
      ready = 10,                            -- class inserts only (ME-1106): minimum level of the first quest it accepts
      steps = {
        { id = "a783", lv = 1, c = { 1 }, ret = nil, <element>, <element>, ... },
      },
    },
  },
  compose = { speed = { starts = { { key = "...", r = { 1 } } }, core = { "..." },
                        inserts = { { after = "start", key = "...", r = { 1 }, c = { 5 } } } },
              explorer = { ... } },
  quests = {                                 -- every quest the faction's modules name
    [6] = { 5, 340, { { 18 } } },            -- quest level, full XP, prerequisite groups (facts, then chains)
    [783] = { 1, 40 },                       -- no prerequisites: no third value
  },
}
```

Added with Welle 4 (additive, format stays 1):

```lua
  unsure = { 3116, 3117, ... },              -- route and dungeon quests whose prerequisites no source secures
  dungeons = { [63] = { area = 1581, min = 10, lo = 15, hi = 24, entrance = { 1436, 1539.7, -11327.3 },
                        quests = { 166, 167 } } },
  dquests = { [166] = { 22, 14, 3975, 1436, 1045, -10509, pre = { { 155 } }, r = { 1 }, c = { 9 } } },
                                             -- quest level, min level, full XP (Forever rule), giver uiMap, wx, wy
  finds = { { 4, 100, 1429, 2760, 8840 } },  -- type (1 quest, 2 treasure, 3 book, 4 rare, 5 flight path,
                                             -- 6 place), ID, uiMap, x, y pairs (hundredths of a percent)
  times = { ["a-speed-start-elwynn"] = { 20, 3600 } },  -- real runs, median seconds (own data)
  classic = { 2, 5, 6, ... },                -- quest IDs the facts know as Classic (not new in Forever)
  maps = { [1411] = 1, [1453] = 0 },         -- continent of every uiMap of goto points and dungeon givers
```

Interface for Welle 7 (additive, format stays 1; filled by the route builder of Welle 6b, until then absent):

```lua
  alts = {                                   -- alternative modules per switch point (docs/ROUTE-RUNTIME.md §Replanning)
    ["a-speed-core-01-1436"] = {             -- the module that starts at the switch point
      { key = "<module key>", plan = 16, map = 1437, gain = 900 },
    },                                       -- module key (in `modules`, own r/c filter), planned level,
  },                                         -- uiMap it leads to, seconds saved against the replaced module
```

`quests` (added 2026-11-01, additive, format stays 1) comes from `data/facts`: quest level (0 if unknown), full quest XP (0 if unknown) and the prerequisite groups of `pre` (one quest per group is enough; breadcrumbs are never in it). The route runtime uses it for skipping follow-up quests and for the XP balance.

Elements are flat arrays `{ verb, arguments..., sources, status [, roots] }`:

| Verb | Code | Layout |
| --- | --- | --- |
| accept, complete, turnin | 1, 2, 3 | `{ code, questID, sources, status }` |
| collect | 4 | `{ 4, itemID, count, sources, status }` |
| goto | 5 | `{ 5, uiMapID, wx, wy, radius, sources, status, roots }` |
| travel | 6 | `{ 6, how, uiMapID, sources, status }`; how: 1 walk, 2 fly, 3 boat, 4 zeppelin, 5 airship, 6 tram, 7 portal, 8 hearth |
| hs, sethome, fp, train | 7, 8, 9, 10 | `{ code, sources, status }` |
| xp | 11 | `{ 11, level, sources, status }` |
| note | 12 | `{ 12, "text", sources, status }` |

`sources` is a bit field: 1 polestar, 2 att, 4 eglink, 8 own, 16 plan. `status`: 0 unbestätigt, 1 bestätigt. An element with its own filter has `r`/`c` fields as well.

The compiled files are generated; CI recompiles and fails if they differ from the committed ones.

### Compiled form 2

Data with a format 2 module has `format = 2`; everything of format 1 keeps its layout. Step options become step fields, conditions a list `when`, filter alternatives a list `alt`:

```lua
{ id = "k0412", lv = 31, opt = true, till = "k0415", after = nil, loop = nil, pin = nil, hide = nil,
  nocheck = nil, group = nil, solo = nil, pair = nil, -- till = "" for until=next, "*" for until=end; group = 0 without size
  alt = { { r = { 6 } }, { r = { 2, 8 }, c = { 7 } }, { c = { 3 } } },
  when = { { 1, { 440 } }, { 6, 1458, neg = true }, { 5, 1, 25 } },
  <element>, ... }
```

Conditions are arrays `{ kind, arguments... }`, `neg = true` for `unless`, `all = true` for `all:`, `r`/`c` for a filter of their own. `op` is 1 `<`, 2 `<=`, 3 `=`, 4 `>=`, 5 `>`.

| Kind | Code | Layout |
| --- | --- | --- |
| quest log, done, complete, open | 1, 2, 3, 4 | `{ code, { questIDs } }` |
| level | 5 | `{ 5, op, n }` |
| zone, area | 6, 7 | `{ code, id }` |
| item | 8 | `{ 8, itemID, op, n }` |
| gear | 9 | `{ 9, slot, stat, op, value }`; stat 1 dps, 2 armor, 3 quality |
| money | 10 | `{ 10, op, copper }` |
| cooldown | 11 | `{ 11, what, id, op, seconds }`; what 1 item, 2 spell |
| aura, home | 12, 13 | `{ code, id }` |
| skill | 14 | `{ 14, skillLineID, op, n }` |
| rep | 15 | `{ 15, factionID, op, standing }`; standing 1 hated to 8 exalted |
| dungeon | 16 | `{ 16, areaID }`, with a part `{ 16, areaID, part }` |
| rules, realm | 17, 18 | `{ code }` (hardcore) |
| play | 19 | `{ 19, what }`; what 1 auction, 2 selffound, 3 group |
| phase | 20 | `{ 20, from, to }` |
| spell | 21 | `{ 21, spellID }` |
| picked | 22 | `{ 22, "id", n }` |
| flight | 23 | `{ 23, node }` |
| worth | 24 | `{ 24, op, copper }` |

New elements continue the codes of format 1; extended elements keep their code and get named fields:

| Element | Code | Layout |
| --- | --- | --- |
| accept, turnin `any` | 1, 3 | `{ code, firstQuestID, sources, status, any = { questIDs } }` |
| accept `manual` | 1 | `manual = true` |
| complete `.n` | 2 | `{ 2, questID, sources, status, obj = n }` |
| turnin options | 3 | `reward = n`, `nowait = true` (only while `TURNIN_NOWAIT` is true) |
| collect `for` | 4 | `quest = questID`, `obj = n`; `supply = true` when the item is no item objective of the quest in Blizzard's quest data (`data/sources/eglink/quests.jsonl`) or, for a quest that data does not describe, the step has a `vendor`: the item only supplies the quest (ammunition, water, a rune) |
| goto `via`, percent | 5 | `via = true`; `pct = true` (wx, wy then hold x, y in percent) |
| travel without a way | 6 | how 0 |
| fp, sethome with a value | 9, 8 | `node = n`, `area = n` |
| xp `+points` | 11 | `pts = n` |
| learn | 13 | `{ 13, spellID, sources, status }` |
| use | 14 | `{ 14, itemID, sources, status, quest = questID }` |
| cast | 15 | `{ 15, spellID, sources, status }` |
| vendor | 16 | `{ 16, npcID or 0, sources, status }` |
| destroy | 17 | `{ 17, itemID, sources, status }` |
| abandon | 18 | `{ 18, questID, sources, status }` |
| bank | 19 | `{ 19, what, { itemIDs }, sources, status }`; what 1 take, 2 put |
| equip | 20 | `{ 20, itemID, slot, sources, status }` |
| stable, deathskip | 21, 22 | `{ code, sources, status }` |
| dialog | 23 | `{ 23, npcID or 0, sources, status, choices = { n, ... }, option = id }` |
| target, kill, scan | 24, 25, 26 | `{ code, npcID, sources, status }` |
| line | 27 | `{ 27, uiMapID, { x, y, x, y, ... }, sources, status }` |
| pin | 28 | `{ 28, uiMapID, wx, wy, sources, status }`, `pct = true` in percent |
| timer | 29 | `{ 29, seconds, sources, status }` |
| hint | 30 | `{ 30, "key", sources, status }`; texts in `texts = { deDE = { [key] = "…" }, enUS = { … } }` of the data, only the client's language is kept |
| link | 31 | `{ 31, "url", sources, status }` |
| area | 32 | `{ 32, areaID, sources, status, inside = true }` |
| fly | 33 | `{ 33, node, sources, status }` |
| skill | 34 | `{ 34, skillLineID, value, sources, status }` |
| rep | 35 | `{ 35, factionID, standing, sources, status }` |
| jump | 36 | `{ 36, "id", sources, status }`; `"<module>/<id>"` for a step of another module |
| choose | 37 | `{ 37, { "key", ... }, sources, status }` |
| danger | 38 | `{ 38, level, sources, status }` |
| text | 39 | `{ 39, "key", sources, status, quests = { questID, ... }, flytime = true }`; the text in `texts.deDE` |

`sources` gets the bit 32 for `route`.

## Licence of the data

`data/sources/polestar`, `data/facts`, `data/routes` and the compiled files contain Polestar data and are GPL-3.0-only, without the Ace3 permission of `LICENSE-EXCEPTION.md`. `data/sources/eglink` is CC BY 4.0, `data/sources/att` MIT. `tools` is our own work under GPL-3.0-or-later. Details: `NOTICE`.
