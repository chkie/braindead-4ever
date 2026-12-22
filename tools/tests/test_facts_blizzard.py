# SPDX-License-Identifier: GPL-3.0-or-later
"""Facts up to level 60, Blizzard first (tools/routekit/merge.py, PQ-1221). Run from the repository root:

  python3 -m unittest discover -s tools/tests -t .

Counter-checks: Blizzard's value wins over a released one; without Blizzard the released value stays
unchanged; a quest that was not released gets no third-party value; a released "unknown" never turns
into a third-party state; "all races" in the quest cache states no side; a giver Blizzard was not seen
at follows the observed ones; the committed facts hold third-party values only as released;
the importer keeps XP class, multiplier and quest kind of the quest cache; a coordinate recorded on
the city map of the same continent backs a route point, one on another continent does not.
"""

import copy
import json
import os
import re
import subprocess
import tempfile
import unittest

from tools.routekit import compiler, geo, lint, merge, routefmt, services
from tools.routekit.importers import eglink
from tools.routekit.io import read_jsonl, repo_path

HERE = os.path.dirname(os.path.abspath(__file__))
FIX = os.path.join(HERE, "fixtures")
HORDE = [2, 5, 6, 8, 96]


def frames():
    return geo.Frames(read_jsonl(os.path.join(FIX, "ui_map.jsonl")))


RELEASED = {
    "q": 500,
    "level": {"v": 30, "src": ["polestar", "eglink"]},
    "min": {"v": 25, "src": ["eglink", "att"]},
    "races": {"v": HORDE, "src": ["polestar"]},
    "side": {"v": "H", "src": ["polestar"], "roots": 1},
    "classes": {"v": [1], "src": ["polestar"]},
    "xp": {"v": 2450, "src": ["polestar"]},
    "start": {"v": [{"k": "npc", "id": 233}, {"k": "npc", "id": 261}], "src": ["polestar"]},
    "startPos": {"v": [1429, -150.0, -8900.0], "src": ["polestar"], "seen": ["polestar"], "roots": 1},
    "obj": [{"k": "kill", "id": 7, "n": 1, "count": 10, "pos": [1429, -100.0, -8800.0], "src": ["polestar"]},
            {"k": "kill", "id": 8, "n": 2, "count": 1, "pos": [1429, -120.0, -8820.0], "src": ["polestar"]},
            {"k": "event", "n": 3, "src": ["polestar"]}],
    "pre": {"v": [], "src": ["polestar", "att"], "state": "secured", "basis": "two-roots-silent"},
    "zone": 1429,
}


class QuestRecord(unittest.TestCase):
    def test_blizzard_wins_where_it_gives_a_value(self):
        e = {"level": 31, "min": 25, "racesMask": 0, "type": 0, "start": [{"k": "npc", "id": 261}],
             "startPos": [[1429, -151.0, -8901.0]],
             "obj": [{"k": "talk", "id": 7, "n": 1, "count": 5}, {"k": "item", "id": 99, "n": 2, "count": 1}]}
        rec = merge.quest_record(500, e, RELEASED, frames())
        self.assertEqual({"v": 31, "src": ["eglink"]}, rec["level"])
        self.assertEqual({"v": 25, "src": ["eglink", "att"]}, rec["min"])
        # "all races" in the cache states no side: the released values stay
        self.assertEqual(RELEASED["races"], rec["races"])
        self.assertEqual("H", rec["side"]["v"])
        self.assertEqual(RELEASED["classes"], rec["classes"])
        self.assertEqual(RELEASED["xp"], rec["xp"])
        # the giver Blizzard saw first, the released one it did not see follows
        self.assertEqual([{"k": "npc", "id": 261}, {"k": "npc", "id": 233}], rec["start"]["v"])
        # Blizzard's point; the released one is 1.4 yards away and agrees
        self.assertEqual(["eglink", "polestar"], rec["startPos"]["src"])
        self.assertEqual([1429, -151.0, -8901.0], rec["startPos"]["v"])
        # objectives: Blizzard's list and counts; the released position stays with the same ID
        self.assertEqual([("talk", 7, 5, [1429, -100.0, -8800.0]), ("item", 99, 1, None), ("event", None, None, None)],
                         [(o["k"], o.get("id"), o.get("count"), o.get("pos")) for o in rec["obj"]])
        self.assertEqual([{"k": "kill", "id": 8, "pos": [1429, -120.0, -8820.0], "src": ["polestar"]}], rec["places"])
        self.assertEqual([{"id": 99, "count": 1, "src": ["eglink"]}], rec["items"])
        self.assertEqual(RELEASED["pre"], rec["pre"])

    def test_named_races_of_blizzard_state_the_side(self):
        rec = merge.quest_record(500, {"level": 30, "racesMask": (1 << 5) | (1 << 7)}, RELEASED, frames())
        self.assertEqual("eglink", rec["races"]["src"][0])
        self.assertEqual({"v": "H", "src": ["eglink", "polestar"], "roots": 2}, rec["side"])

    def test_without_blizzard_the_released_record_stays(self):
        rec = merge.quest_record(500, None, RELEASED, frames())
        for k in ("level", "min", "races", "side", "classes", "xp", "start", "startPos", "obj", "pre", "zone"):
            self.assertEqual(RELEASED[k], rec[k], k)

    def test_a_quest_not_released_carries_blizzard_only(self):
        rec = merge.quest_record(5000, {"level": 45, "min": 40, "racesMask": 0, "factions": {"Horde": 3}, "type": 81}, None, frames())
        self.assertEqual({"v": None, "src": ["eglink"]}, rec["races"])
        self.assertNotIn("side", rec)
        self.assertNotIn("classes", rec)
        self.assertNotIn("xp", rec)
        self.assertEqual("unknown", rec["pre"]["state"])
        self.assertEqual(81, rec["type"])

    def test_released_unknown_stays_unknown(self):
        # a third-party state the facts did not release never comes in (99048: Blizzard's level put it
        # into the band where silence counted)
        r0 = dict(RELEASED, pre={"v": [], "src": [], "state": "unknown"})
        self.assertEqual("unknown", merge.quest_record(500, {"level": 9}, r0, frames())["pre"]["state"])

    def test_own_observation_and_findings_still_count(self):
        rec = merge.quest_record(5000, {"level": 45}, None, frames(), own={"pre": [[4999]], "basis": "observed"})
        self.assertEqual(("secured", [[4999]]), (rec["pre"]["state"], rec["pre"]["v"]))
        rec = merge.quest_record(5000, {"level": 45}, None, frames(), finding={"hold": "not offered"})
        self.assertEqual({"why": "not offered"}, rec["held"])

    def test_no_level_or_above_60(self):
        self.assertIsNone(merge.quest_record(5000, {"racesMask": 0}, None, frames()))
        self.assertIsNone(merge.quest_record(5000, {"level": 61}, None, frames()))


class CommittedFacts(unittest.TestCase):
    def test_third_party_values_only_as_released(self):
        released = merge.released_facts()
        bad = []
        for r in read_jsonl(repo_path("data", "facts", "quests.jsonl")):
            r0 = released.get(r["q"], {})
            for k, v in r.items():
                if not isinstance(v, dict) or not v.get("src") or k in ("pre", "startPos", "endPos"):
                    continue
                if not {"eglink", "own", "finding"} & set(v["src"]) and v != r0.get(k):
                    bad.append((r["q"], k))
            for o in r.get("obj", []) + r.get("places", []):
                if "eglink" not in o.get("src", []) and o not in r0.get("obj", []) and dict(o, n=None) not in [dict({x: y for x, y in p.items() if x in o}, n=None) for p in r0.get("obj", [])]:
                    bad.append((r["q"], "obj"))
            if r["pre"].get("state") != "unknown" and not {"own", "finding"} & set(r["pre"].get("src", [])) and r["pre"] != r0.get("pre"):
                bad.append((r["q"], "pre"))
        self.assertEqual([], bad[:10])

    def test_horde_route_quests_with_a_blizzard_level_have_one(self):
        cache = {r["q"]: r for r in read_jsonl(repo_path("data", "sources", "eglink", "quests.jsonl"))}
        with open(repo_path("Braindead4Ever", "Routes", "Data_Horde.lua"), encoding="utf-8") as fh:
            text = fh.read()
        block = text[text.index("\tquests = {") :]
        block = block[: block.index("\n\t},")]
        missing = [int(q) for q, lv in re.findall(r"\[(\d+)\] = \{ (\d+),", block) if lv == "0" and (cache.get(int(q)) or {}).get("level")]
        self.assertEqual([], missing)


class Importer(unittest.TestCase):
    def test_xp_class_multiplier_and_kind_from_the_cache(self):
        with tempfile.TemporaryDirectory() as src, tempfile.TemporaryDirectory() as out:
            build = os.path.join(src, "data", "wowf", "1.60.1.1")
            os.makedirs(build)
            meta = {"license": "CC BY 4.0"}
            quests = {
                "100": {"level": 40, "minLevel": 35, "raceMask": "ffffffffffffffff", "questInfoId": 81,
                        "rewards": {"xpDifficulty": 5, "xpMultiplier": 1.95}},
                "101": {"level": 12, "minLevel": 10, "raceMask": "ffffffffffffffff", "rewards": {}},
            }
            with open(os.path.join(build, "quests.enUS.json"), "w", encoding="utf-8") as fh:
                json.dump({"meta": meta, "quests": quests}, fh)
            subprocess.run(["git", "init", "-q", src], check=True)
            subprocess.run(["git", "-C", src, "-c", "user.name=t", "-c", "user.email=t@t", "add", "."], check=True)
            subprocess.run(["git", "-C", src, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "t"], check=True)
            eglink.run(src, out)
            got = {r["q"]: r for r in read_jsonl(os.path.join(out, "quests.jsonl"))}
        self.assertEqual((5, 1.95, 81), (got[100]["xpd"], got[100]["xpm"], got[100]["type"]))
        self.assertEqual(0, got[101]["type"])
        self.assertNotIn("xpd", got[101])


class QuestXp(unittest.TestCase):
    """XP from Blizzard's client table QuestXP (merge.quest_xp), measured against the turn-ins of EG Link."""

    TABLE = {11: [0, 60, 150, 290, 440, 600, 730, 880, 0, 0], 27: [0, 345, 865, 1725, 2590, 3450, 2750, 0, 0, 0]}

    def test_table_times_multiplier_rounded_as_the_client(self):
        self.assertEqual({"v": 600, "src": ["client", "eglink"]}, merge.quest_xp({"level": 11, "xpd": 5}, self.TABLE))
        # 2750 x 2.1 is 5775 in exact numbers, the client's 2.1 is a 32-bit float slightly below: 5750 (quest 378)
        self.assertEqual(5750, merge.quest_xp({"level": 27, "xpd": 6, "xpm": 2.1}, self.TABLE)["v"])
        self.assertEqual([5, 350, 340, 1000, 1000, 1750], [merge._client_round(v) for v in (6.4, 345.0, 337.5, 990.0, 1010.0, 1725.0)])

    def test_xp_class_zero_pays_nothing(self):
        self.assertEqual(0, merge.quest_xp({"level": 11, "xpd": 0}, self.TABLE)["v"])
        self.assertEqual(0, merge.quest_xp({"level": 12, "xpd": 0, "xpSeen": {"v": 0, "build": "1"}}, self.TABLE)["v"])

    def test_a_lower_turn_in_wins_a_higher_one_is_a_bonus(self):
        e = {"level": 11, "xpd": 7, "xpSeen": {"v": 850, "build": "1.60.1.2"}}
        self.assertEqual({"v": 850, "src": ["eglink"], "basis": "turn-in"}, merge.quest_xp(e, self.TABLE))
        e["xpSeen"]["v"] = 906
        self.assertEqual(875, merge.quest_xp(e, self.TABLE)["v"])

    def test_no_level_or_xp_class_no_value(self):
        self.assertIsNone(merge.quest_xp({"level": 11}, self.TABLE))
        self.assertIsNone(merge.quest_xp({"level": 0, "xpd": 5}, self.TABLE))
        self.assertIsNone(merge.quest_xp({"level": 12, "xpd": 5}, self.TABLE))

    def test_blizzard_replaces_the_released_xp_and_keeps_it_where_silent(self):
        r0 = dict(RELEASED, xp={"v": 650, "src": ["polestar"]})
        self.assertEqual({"v": 600, "src": ["client", "eglink"]},
                         merge.quest_record(500, {"level": 11, "xpd": 5}, r0, frames(), xp_table=self.TABLE)["xp"])
        r0["xp"]["v"] = 600
        self.assertEqual(["client", "eglink", "polestar"],
                         merge.quest_record(500, {"level": 11, "xpd": 5}, r0, frames(), xp_table=self.TABLE)["xp"]["src"])
        self.assertEqual(r0["xp"], merge.quest_record(500, {"level": 11}, r0, frames(), xp_table=self.TABLE)["xp"])

    def test_importer_takes_the_newest_build_that_measured_the_quest(self):
        def turn_ins(rows):
            return {"meta": {"license": "CC BY 4.0"}, "quests": {"421": rows}}

        with tempfile.TemporaryDirectory() as src, tempfile.TemporaryDirectory() as out:
            for build, rows in (("1.60.1.70450", [{"level": 12, "xp": 850}]),
                                ("1.60.1.70862", [{"level": 12, "xp": 875}, {"level": 30, "xp": 200},
                                                  {"level": 13, "xp": 100, "xpDisabled": True}]),
                                ("1.60.1.71139", [{"level": 20, "xp": 300}])):
                d = os.path.join(src, "data", "wowf", build)
                os.makedirs(d)
                with open(os.path.join(d, "turn_ins.json"), "w", encoding="utf-8") as fh:
                    json.dump(turn_ins(rows), fh)
            d = os.path.join(src, "data", "wowf", "1.60.1.70450")
            with open(os.path.join(d, "quests.enUS.json"), "w", encoding="utf-8") as fh:
                json.dump({"meta": {"license": "CC BY 4.0"}, "quests": {"421": {"level": 11, "rewards": {"xpDifficulty": 7}}}}, fh)
            subprocess.run(["git", "init", "-q", src], check=True)
            subprocess.run(["git", "-C", src, "-c", "user.name=t", "-c", "user.email=t@t", "add", "."], check=True)
            subprocess.run(["git", "-C", src, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "t"], check=True)
            eglink.run(src, out)
            got = {r["q"]: r for r in read_jsonl(os.path.join(out, "quests.jsonl"))}
        # 71139 measured only a character 9 levels above (reduced XP); 70862 is the newest with a full turn-in
        self.assertEqual({"v": 875, "build": "1.60.1.70862"}, got[421]["xpSeen"])


class MeasuredTrips(unittest.TestCase):
    """Whole trips with stops (services.trip_facts): only the one sequence seen for a trip, without the
    Frequent Flier talent; our own measurement before EG Link."""

    def trips(self, data):
        saved = services._read
        services._read = lambda src, name: data.get(src, [])
        try:
            return services.trip_facts()
        finally:
            services._read = saved

    def test_trip_with_stops_measured_once(self):
        got = self.trips({"eglink": [
            {"key": "1>3", "paths": [[1, 2, 3]], "seconds": {"100": 2, "110": 1}},
            {"key": "1>4", "paths": [[1, 2, 4], [1, 3, 4]], "seconds": {"90": 1}},
            {"key": "1>5|frequentFlier:1", "paths": [[1, 2, 5]], "seconds": {"80": 1}, "talent": "frequentFlier:1"},
            {"key": "1>2", "paths": [[1, 2]], "seconds": {"50": 1}},
        ]})
        self.assertEqual([{"key": "1>2>3", "path": [1, 2, 3], "seconds": {"v": 100, "src": ["eglink"], "flights": 3}, "status": "unbestätigt"}], got)

    def test_own_before_eglink(self):
        got = self.trips({"eglink": [{"key": "1>3", "paths": [[1, 2, 3]], "seconds": {"100": 1}}],
                          "own": [{"key": "1>3", "paths": [[1, 2, 3]], "seconds": {"120": 1}}]})
        self.assertEqual((120, ["own"]), (got[0]["seconds"]["v"], got[0]["seconds"]["src"]))

    def test_compiled_by_path(self):
        trips = self.trips({"eglink": [{"key": "1>3", "paths": [[1, 2, 3]], "seconds": {"100": 1}}]})
        text = compiler.compile_flights([], [], {"secondsPerYard": 0.05}, {}, trips)
        self.assertIn('["1>2>3"] = 100,', text)


class SamePlaceOnAnotherMap(unittest.TestCase):
    """A city map and the zone around it share the world coordinates of their continent."""

    def facts(self, city_continent):
        frames = read_jsonl(os.path.join(FIX, "ui_map.jsonl"))
        frames.append({"ui_map": 1453, "map": city_continent, "top": -8700, "bottom": -9000, "left": 0, "right": -300})
        recs = read_jsonl(os.path.join(FIX, "facts.jsonl"))
        for r in recs:
            if r["q"] == 900001:
                r["startPos"] = {"v": [1453, -150.0, -8902.0], "src": ["eglink"], "seen": ["eglink", "polestar"], "roots": 1}
                r["endPos"] = copy.deepcopy(r["startPos"])
        return lint.Facts(recs, geo.Frames(frames))

    def errors(self, facts):
        path = os.path.join(FIX, "good", "t-speed-start-elwynn.route")
        mod = routefmt.parse_file(path)
        with open(os.path.join(FIX, "good", "COMPOSE"), encoding="utf-8") as fh:
            comp = routefmt.parse_compose(fh.read(), "COMPOSE")
        errs = lint.lint_all({mod.key: mod}, [comp], facts, combo_list=[(1, 1)], modes=("speed",))
        return [e for e in errs if e.code == "beleg" and e.line <= 15]

    def test_same_continent_backs_the_point(self):
        self.assertEqual([], [str(e) for e in self.errors(self.facts(0))])

    def test_other_continent_does_not(self):
        self.assertTrue(self.errors(self.facts(1)))


if __name__ == "__main__":
    unittest.main()
