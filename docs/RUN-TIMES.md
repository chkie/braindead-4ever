# Run times in the exchange

Version 1 sends nothing to other players; this exchange belonged to version 0.9. The format stays described here because exports of version 0.9 carry these records and the decoder and `tools/routekit` still read them.

Every installation measures how long its character takes for each level and each route module and shares that in the game. Every installation also keeps the run times it hears and passes them on, so one export brings the runs of many players. After the start this measures how fast the route is in real play, apart for players who follow it and players who play freely (plan "Laufzeiten im Austausch", 2026-11-02). Sharing them on the hidden channel can be switched off (settings, page "Sharing"); group and guild still get them.

Code that reads the records: `decoder/decode.mjs` (run table), `tools/routekit/runs.py` (medians). Tests: `tools/tests/test_runs.py`.

## Message `s`

One section per addon message, printable ASCII, fields separated by `;`, at most 255 bytes (the longest possible message has 78):

```
s;1;<token>;<race>;<class>;<mode>;<kind>;<section>;<version>;<seconds>;<xp>;<in order>;<level>;<day>
s;1;k3x9qa;1;1;s;l;5;0;1840;2800;100;6;20762
```

| Field | Values | Meaning |
| --- | --- | --- |
| token | six characters `0-9a-z` | rolled once per character (`BraindeadForeverCharDB.run`), from nothing else; only for one value per section and character |
| race, class | IDs | `UnitRace` and `UnitClass`, third return value |
| mode | `s`, `e`, `f` | speed route, explorer route, free play |
| kind | `l`, `m` | a level or a route module |
| section | number | the level played through, or the module number (below) |
| version | number | version of the module, 0 for levels |
| seconds | 1 or more | active play: gaps between game events count up to 5 minutes |
| xp | 0 or more | experience gained in the section |
| in order | 0 to 100 | share of the section's route steps that were done, the rest was skipped or passed |
| level | 1 to 100 | character level at the end of the section |
| day | number | server day (`GetServerTime() / 86400`), no time of day |

Messages carry no names, realms, GUIDs, the installation ID or the character ID. Readers that do not know `s` skip it without counting it as broken.

**Module number.** Messages carry no text, so a module key goes out as `djb2(key) mod 9999991 + 1` (`Proto.ModuleNumber`, `tools/routekit/runs.py` `module_number`). `tools/tests/test_runs.py` checks that all route modules have different numbers; `tools/tests/fixtures/module_numbers.json` holds cases both languages must agree on.

## Sections

- **Level:** from one level-up to the next. A level counts only when it started at a level-up, or at level 1 without XP; the level the addon first sees halfway is never reported. The seconds are saved per character and survive a /reload; a level-up seen twice reports once.
- **Module:** a run from the module's first step past its last step. It also goes out when steps were skipped; the share of done steps says how closely the player followed. The clean `split` record for the time forecast stays as it was.
- **Mode:** the route mode when the route existed, the step window was on and the guidance was not paused for at least half of the section's active seconds; otherwise `f`. Without a route for race and class every section is `f`.
- **In order:** for a module the done steps of the module; for a level the steps the route passed during the level, of which the done ones (0 when it passed none).

Each own section is written as record `run` (same fields from the token on, after kind, dt and three empty position fields), stored in the vault and sent like a find: to the group at once, to guild and channel 30 to 90 s later.

## Run vault

`BraindeadForeverCollectDB.runs`, beside the buffer of received finds, so neither pushes the other out.

- At most 5000 sections; the oldest give way first.
- One section per (token, kind, section). The same text again is a duplicate. A different text for the same key drops the stored one too and blocks the key (at most 2000 blocked keys, then the list starts over). Own sections stay with their owner.
- Plausibility band (brain chapter 21 §3.4): seconds at most 48 h; a level at least 60 s, a module at least 20 s; XP per hour at most 1.5 times the solo self-found record pace of Classic Era (speedrun.com): 1 to 20 in 5:02:59 (33,111 XP/h, limit 49,666) below level 20, 1 to 60 in 44:39:29 (91,466 XP/h, limit 137,199) from level 20. A level counts at least the XP of the Classic curve for that level, whatever the message says. A level section ends above its level; a day in the future is dropped.
- Per sender and session: at most 40 run messages in 5 minutes, at most 150 tokens the sender brings in that this client did not know (its originals). A sender over a limit is muted for run times in that session; its finds are not affected. Sender names live in session tables only.

## Relaying

Each session (login or /reload) every section of the vault may go out once, over the hidden channel only: own sections first, then the newest. A section heard on the channel in this session is not relayed, because everybody online heard it already. Sections from the group or the guild join the list, because the channel has not heard them. The exchange asks for one section per second and relays one per 10 s at most, only while no own message is due for the channel and the queue is less than half full, and only with a credit of the channel budget (below). Nothing is relayed in a fight or in an instance.

## Channel budget

Every message on the hidden channel reaches every player in it. Without a limit, what each player receives grows with the number of players: the first spread simulation (200 clients) had every client receive about one message per second, and 5,000 players online in one channel would have meant about 100 per second. The owner's frame (2026-11-02: "no performance problems, Blizzard does not complain, the addon must stay lean"; 2026-11-06: "it must not disturb, cost performance or break a policy; it need not be as small as possible") and the measured cost below give the limits:

- A client receives at most 1 channel message per second on average and at most 120 in any 60 s, for 100, 1,000, 5,000 and 20,000 players, also with 10 s between a credit and its chat line. Until 0.9.6 the limits were 0.5 and 60; on a channel with few players that left most finds off it.
- Receiving costs next to nothing; reading happens in slices outside fights and instances and not at a low frame rate.
- Relays go out only outside fights and instances.

The budget covers both kinds of channel messages, run sections and finds. The version notice (message `a`, Welle 9: major, minor, patch, pre-release flag; once per session on the channel) needs a credit of the finds pool like a find, so it adds nothing to the channel's traffic. Flight legs (message `h`, Welle 11, [ROUTE-FORMAT.md](ROUTE-FORMAT.md) §Flights in the exchange) need a credit of the finds pool too, relays only while no own find is waiting. Group and guild are not part of it.

**Estimate of the players** (`Collector/Budget.lua`). Each client estimates how many players send on the channel and takes only its share of a fixed total: `SHARE[pool] / estimate` messages per second for runs (0.6 in total) and finds (0.4 in total). The estimate is an upper bound, the smaller of two:

- **Repeats:** of the players heard in the last hour, how many were heard at least twice. If every player sends a Poisson number of messages, the share of repeated players fixes the messages per player and with it the number of players. The bound takes the low end of a one-sided 90 % interval for the repeats (Wilson-Hilferty), so it errs towards more players. No repeat at all means 5,000 players (`SENDERS_MAX`), which is also the upper bound of every estimate. A player counts once however much it sends, so a flooding sender moves the estimate by one repeat at most.
- **Traffic:** every client sends at least `SHARE / SENDERS_MAX` per second, so the channel's messages per second times `SENDERS_MAX / SHARE` bound the players from above (90 % end of the Poisson interval). This gets a quiet channel going: there, repeats would take hours.

Credits come at random moments (a Poisson process of the client's rate); a pool holds at most one, and a channel message takes one. Run messages wait for a credit, finds wait 60 s and are then left off the channel. A hard stop sits on top: when 120 channel messages arrived in the last 60 s, nobody sends, held credits are dropped and waiting chat lines hold back. In the simulation the estimate alone keeps the limits at every size (at 20,000 clients 1.05 times the players online). With `SENDERS_MAX` 1,000 the estimate would stop at 0.22 times the players online there and the stop would carry the whole load (plausibility check 2026-11-06, round 6).

**Member count of the channel.** Forever has `GetChannelDisplayInfo` (with a count), `GetNumChannelMembers` and the event `CHANNEL_COUNT_UPDATE` (Ketho BlizzardInterfaceResources, branch forever, `Resources/GlobalAPI.lua` and `Events.lua`, read 2026-11-02). Blizzard's channel pane shows the count only for group channels and fills it after `SetSelectedDisplayChannel` asks the server for the roster (wow-ui-source forever ca8368f, `Blizzard_Channels/Mainline/ChannelFrame.lua`, `ChannelList.lua`); `GetNumChannelMembers` has no documentation. Asking for the roster of a channel with thousands of players would load the server and change the player's channel pane, so the estimate uses the messages only. Sender names stay in memory for the hour of the window and are never saved.

**Receiving.** `CHAT_MSG_ADDON` checks the prefix and puts the raw text with its arrival time into one of two inboxes (channel; group and guild), 200 messages each, the oldest give way. The exchange's one-second ticker reads at most 10 messages and at most 1 ms per second, and only when the player is not fighting, not in an instance and the frame rate is at least 20 (ChatThrottleLib's floor). The estimate takes each message at its arrival time. While the channel inbox holds unread messages, nothing goes on the channel.

## Export and analysis

The PM1 export (`/bd4 export`) carries the vault's sections not exported yet under the key `runs`, as message texts. `node decoder/cli.mjs --runs < export.txt` writes the run table as CSV:

```
token,race,class,mode,kind,section,version,seconds,xp,in_order,level,day,source
```

`source` is `own` for the exporting player's own `run` records and `net` for the vault; one row per token, kind and section, conflicting values drop both. `python3 -m tools.routekit runs CSV... [--json OUT]` gives the median seconds and XP per hour per section, class, mode and group: **follows** (mode `s` or `e`, at least 80 % in order), **free** (mode `f`) and **partial** (the rest). Module numbers are mapped back to their keys from `data/routes`.

## Chosen values

| Value | Where | Setting |
| --- | --- | --- |
| Vault size | `Runs.VAULT_MAX` | 5000 sections |
| Relay gap | `Runs.RELAY_GAP` | 10 s |
| Run messages per sender | `Runs.SENDER_MAX`, `Runs.SENDER_WINDOW` | 40 in 300 s |
| New tokens per sender and session | `Runs.NEW_TOKENS_MAX` | 150 (simulation peak before the channel budget 66, 76 over four more seeds) |
| Blocked keys | `Runs.BLOCKED_MAX` | 2000 |
| Shortest level, module | `Runs.MIN_LEVEL_SECS`, `Runs.MIN_MODULE_SECS` | 60 s, 20 s |
| Longest section | `Runs.MAX_SECS` | 48 h |
| Margin over the record pace | `Runs.RECORD_MARGIN` | 1.5 |
| Guided share for the route mode | `Routes/Guide.lua` `ModeOf` | half of the active seconds |
| Following the route | `tools/routekit/runs.py` `FOLLOW_MIN` | 80 % in order |
| Channel shares | `Budget.SHARE` | runs 0.6, finds 0.4 messages per second on the whole channel |
| Estimate window | `Budget.WINDOW` | 3600 s |
| Most players assumed | `Budget.SENDERS_MAX` | 5,000, also the upper bound of every estimate |
| Confidence of the bounds | `Budget.Z` | one-sided 90 % |
| Estimate reused for | `Budget.REFRESH` | 30 s |
| Hard stop | `Budget.BUSY` | 120 channel messages in 60 s |
| Remembered channel messages | `Budget.EVENTS_MAX` | 2000 |
| Find waits for the channel | `Exchange.FIND_WAIT` | 60 s |
| Inbox | `Exchange.INBOX_MAX` | 200 messages each for channel and for group and guild |
| Reading per second | `Exchange.SLICE`, `Exchange.SLICE_MS` | 10 messages, 1 ms |
| Lowest frame rate for reading | `Exchange.MIN_FPS` | 20 |
