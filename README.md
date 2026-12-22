# Braindead 4ever

Braindead 4ever is a free leveling guide addon for World of Warcraft: Forever. Its working title was Pathmark.

**Status:** on [CurseForge](https://www.curseforge.com/wow/addons/braindead-4ever) since WoW: Forever launched on November 5, 2026. Version 1.0 is in beta: Horde routes for levels 1 to 60, Alliance routes for levels 1 to 30. Alliance routes from level 30 up will follow in later updates. What changed in each version is in [CHANGELOG.md](CHANGELOG.md), along with the known issues.

## What it is for

- Step-by-step routes, Horde from level 1 to 60 and Alliance from level 1 to 30, free of charge with no paid tier.
- A step window in place of Blizzard's quest tracker, an arrow to the target, and the waypoints of the step on the map and the minimap.
- Start at any level, even with a character you've already played. The addon finds the step that fits your level and quest log.
- For each dungeon on the route, the step window asks whether you want to run it. The route goes on with or without it.
- Automation for the route, each part off until you turn it on: accept and turn in quests, take the flight, sell junk and repair, set your hearthstone, deposit and withdraw bank items.
- A quiet mode button that hides whispers, guild and public channels while you level.
- Interface in English and German.

## How it is built

Every change has to pass automated tests, linting, a type check, a format check and a secret scan before it can be merged. I develop Braindead 4ever on my own. I play parts of each release in the Forever client before it goes out, but not every feature, and a beta can go out before I have played it.

Quest IDs, levels, coordinates and flight times come from the game's own data, from sources with a known license or from measurements in the game. Each value carries its source; the sources and their licenses are listed in [NOTICE](NOTICE).

## Recording and export

Braindead 4ever records what you do while leveling, in your own game folder: quests accepted and turned in with their location, experience, kills, objects you loot, rare enemies, flight masters, the flights you take and similar finds. Nothing in it names your character, your realm, your guild or other players, and no chat is recorded. Times are stored relative to the session, and the date only as a day.

Braindead 4ever sends nothing to other players in the game.

`/bdexport` opens your data as text you can copy, for bug reports and playtests. Nothing leaves the game unless you copy it. `/bd4 report` creates a problem report with no names in it.

## Help and problem reports

Discord: discord.gg/ujjEM9NE5D. Right-click the minimap button or the step window and choose "Report a problem" (or type `/bd4 report`): the window shows a text without names to copy, and the link to our Discord. Post the text in the channel #bug-reports. Bugs can also be reported as an [issue](https://github.com/chkie/braindead-4ever/issues) here. The Credits page in the settings shows the link as well.

## Repository layout

| Path | Content |
| --- | --- |
| `Braindead4Ever/` | the addon as it goes into `Interface/AddOns` |
| `spec/` | offline tests (busted, Lua 5.1) with stand-ins for the WoW API |
| `types/` | type stubs for the Lua Language Server |
| `docs/STATUS.md` | every feature with its status and the probe checks it needs |
| `decoder/` | reads an export text in the browser or in Node |
| `scripts/` | local setup and checks |
| `data/` | route data: imported sources, merged facts, route files ([format](docs/ROUTE-FORMAT.md)) |
| `tools/` | route tools: importers, linter, compiler (Python 3, Lua 5.1) |
| `NOTICE` | credits and licences of the data from other projects |

The route files in `data/routes` are the source form of the compiled route data in `Braindead4Ever/Routes/Data_*.lua`; everything needed to rebuild it from them is in this repository. The tools that plan and measure the routes are kept outside it.

How to set up the tools and run the checks: [CONTRIBUTING.md](CONTRIBUTING.md).

## License

GPL-3.0-or-later with an additional permission for the Ace3 libraries, see [LICENSE](LICENSE) and [LICENSE-EXCEPTION.md](LICENSE-EXCEPTION.md).

World of Warcraft, Warcraft and Blizzard Entertainment are trademarks or registered trademarks of Blizzard Entertainment, Inc. in the U.S. and/or other countries. Braindead 4ever is not affiliated with or endorsed by Blizzard Entertainment.
