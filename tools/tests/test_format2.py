# SPDX-License-Identifier: GPL-3.0-or-later
"""Format 2 of the route format (docs/ROUTE-FORMAT.md §Format 2): the parser reads every construct of the
clean fixture, finds each prepared error with its message, keeps format 1 files strict, and lint and compile
stop at a format 2 module. Run from the repository root:

  python3 -m unittest tools.tests.test_format2
"""

import os
import shutil
import subprocess
import tempfile
import unittest

from tools.routekit import compiler, game, lint, routefmt

HERE = os.path.dirname(os.path.abspath(__file__))
GOOD = os.path.join(HERE, "fixtures", "v2", "good.route")

HEAD1 = "#module t-x\n#kind core\n#faction Horde\n#mode speed\n#levels 22-24\n#label vorläufig\n#version 1\n#sources route=0\n"
HEAD2 = HEAD1 + "#format 2\n#src route unbestätigt\n"


def msgs(text):
    return [m for _, m in routefmt.parse(text).errors]


class GoodFixture(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.mod = routefmt.parse_file(GOOD)

    def test_reads_without_errors(self):
        self.assertEqual([], self.mod.errors)
        self.assertEqual(2, self.mod.format)

    def test_every_format2_verb_occurs(self):
        verbs = {el.verb for st in self.mod.steps for el in st.elements if el.v2}
        self.assertEqual(set(routefmt.VERBS2), verbs)

    def test_every_condition_and_option_occurs(self):
        kinds = {c.kind for st in self.mod.steps for c in st.conds}
        self.assertEqual(set(routefmt.CONDS), kinds)
        opts = set()
        for st in self.mod.steps:
            opts |= set(st.opts)
        self.assertEqual(set(routefmt.STEP_FLAGS) | {"until", "after", "group"}, opts)

    def test_src_fills_provenance(self):
        st = self.mod.steps[0]
        self.assertEqual({"src": ["route"], "status": "unbestätigt"}, st.elements[0].prov)
        self.assertTrue(all(c.prov for c in st.conds))

    def test_values(self):
        s1, s2, s3, s4 = self.mod.steps[:4]
        self.assertEqual("next", s1.opts["until"])
        self.assertTrue(s1.conds[1].neg)
        el = {(e.verb, i): e for i, e in enumerate(s2.elements)}
        self.assertEqual({"map": 1420, "wx": 240.75, "wy": 1877.57, "r": 20.0, "via": True}, el[("goto", 0)].args)
        self.assertEqual({"q": 900003, "obj": 1}, el[("complete", 3)].args)
        self.assertEqual({"q": 900004, "reward": 2}, el[("turnin", 4)].args)
        self.assertEqual({"qs": [900006, 900007]}, el[("turnin", 6)].args)
        self.assertEqual({"what": "done", "all": True, "qs": [900008, 900009]}, s2.conds[0].args)
        self.assertIsNotNone(s2.conds[2].filter)
        self.assertEqual({"map": 1452, "px": 28.07, "py": 35.29, "r": 40.0, "via": True}, s3.elements[0].args)
        self.assertEqual([(46.12, 81.25), (46.09, 80.54), (46.16, 79.66)], s3.elements[4].args["points"])
        self.assertEqual({"op": "<", "n": 25}, s3.conds[0].args)
        self.assertEqual({"slot": 16, "stat": "dps", "op": "<", "value": 21.0}, s3.conds[3].args)
        self.assertEqual(("worth", {"op": ">=", "n": 10}, True), (s3.conds[7].kind, s3.conds[7].args, s3.conds[7].neg))
        self.assertEqual({"id": 576, "op": "<", "standing": "neutral"}, s3.conds[13].args)
        self.assertEqual({"n": 4, "m": 6}, s3.conds[20].args)
        self.assertEqual(("play", {"what": "group"}), (s3.conds[-1].kind, s3.conds[-1].args))
        self.assertEqual("t2-speed-core-02-1424/s1", s4.opts["until"])
        self.assertEqual(3, s4.opts["group"])
        dialog = [e.args for e in s4.elements if e.verb == "dialog"]
        self.assertEqual([{}, {"npc": 215655, "choices": [1, 1, 1]}, {"option": 138939}], dialog)

    def test_filter_alternatives(self):
        f = self.mod.steps[1].filter
        tauren_warrior, orc_shaman, orc_warrior, undead_hunter = (6, 1), (2, 7), (2, 1), (5, 3)
        self.assertTrue(f.applies(*tauren_warrior))
        self.assertTrue(f.applies(*orc_shaman))
        self.assertFalse(f.applies(*orc_warrior))
        self.assertTrue(f.applies(*undead_hunter))

    def test_format1_elements_stay_format1(self):
        s5 = self.mod.steps[5]
        self.assertEqual([False, False], [e.v2 for e in s5.elements])


class Format1StaysStrict(unittest.TestCase):
    """Every format 2 construct in a file without #format 2 is an error."""

    CASES = [
        ("@a1 lv=1\n  accept 900001 | src=polestar status=unbestätigt\n  when level <25 | src=plan status=unbestätigt\n", "Bedingung"),
        ("@a1 lv=1 opt\n  accept 900001 | src=polestar status=unbestätigt\n", "Schrittangabe"),
        ("@a1 lv=1 << race=ORC or class=HUNTER\n  accept 900001 | src=polestar status=unbestätigt\n", "Filter mit or"),
        ("@a1 lv=1\n  complete 900001.1 | src=polestar status=unbestätigt\n", "Element 'complete'"),
        ("@a1 lv=1\n  learn 3563 | src=plan status=unbestätigt\n", "unbekanntes Verb 'learn'"),
    ]

    def test_each_case_is_reported(self):
        for text, expect in self.CASES:
            with self.subTest(expect=expect):
                found = msgs(HEAD1 + text)
                self.assertTrue(any(expect in m for m in found), found)

    def test_src_header_needs_format2(self):
        found = msgs(HEAD1 + "#src route unbestätigt\n@a1 lv=1\n  accept 900001 | src=polestar status=unbestätigt\n")
        self.assertTrue(any("#src gibt es erst in #format 2" in m for m in found), found)

    def test_compose_has_no_or(self):
        comp = routefmt.parse_compose("#faction Horde\n#mode speed\nstart h-x << race=ORC or race=TROLL\n")
        self.assertTrue(comp.errors)


class Format2Errors(unittest.TestCase):
    """Prepared errors in a format 2 file, each found with its message."""

    CASES = [
        ("@a1\n  accept 900001\n  when weather rain\n", "unbekannte Bedingung 'weather'"),
        ("@a1\n  accept 900001\n  when level 25\n", "Bedingung 'level' passt nicht"),
        ("@a1\n  accept 900001\n  when rep 576 <nice\n", "Bedingung 'rep' passt nicht"),
        ("@a1\n  accept 900001\n  when gear 20 dps <1\n", "Ausrüstungsplatz 20"),
        ("@a1\n  accept 900001\n  when phase 5-3\n", "Ende vor Anfang"),
        ("@a1 until=zz\n  accept 900001\n@a2\n  accept 900002\n", "until=zz nennt keinen Schritt"),
        ("@a1 after=next\n  accept 900001\n", "after=next"),
        ("@a1\n  accept 900001\n@a2 until=next\n  accept 900002\n", "until=next am letzten Schritt"),
        ("@a1 until=a1\n  accept 900001\n@a2\n  accept 900002\n", "nennt den Schritt selbst"),
        ("@a1 group=7\n  accept 900001\n", "group=7"),
        ("@a1 opt opt\n  accept 900001\n", "doppelt"),
        ("@a1 << race=ORC or\n  accept 900001\n", "leere Alternative"),
        ("@a1\n  when level <25\n", "Schritt ohne Element"),
        ("@a1 opt\n  when level <25\n@a2\n  accept 900001\n", "Schritt ohne Element"),
        ("@a1\n  goto 1420 50%,50 r=5\n", "Argumente von 'goto' passen nicht"),
        ("@a1\n  turnin 900001 later\n", "Argumente von 'turnin' passen nicht"),
        ("@a1\n  hint Groß\n", "Argumente von 'hint' passen nicht"),
        ("@a1\n  jump zz\n", "jump zz nennt keinen Schritt"),
        ("@a1\n  accept 900001\n@a2\n  jump a1\n", "jump a1 führt zurück"),
        ("@a1\n  accept 900001\n@a2\n  unless picked a3 1\n  jump a1\n@a3\n  choose a-b c-d\n", "jump a1 führt zurück"),
        ("@a1\n  choose a b c d e f g h i j\n", "Argumente von 'choose' passen nicht"),
        ("@a1\n  choose a-b a-b\n", "choose nennt einen Text zweimal"),
        ("@a1\n  accept 900001\n  when picked a1 1\n", "picked a1 nennt keinen Schritt des Moduls mit choose"),
        ("@a1\n  choose a-b c-d\n@a2\n  when picked a1 3\n  jump a1\n", "die Frage hat nur 2 Antworten"),
    ]

    def test_each_case_is_reported(self):
        for text, expect in self.CASES:
            with self.subTest(expect=expect):
                found = msgs(HEAD2 + text)
                self.assertTrue(any(expect in m for m in found), found)

    def test_line_without_provenance_needs_src(self):
        head = HEAD1 + "#format 2\n"
        found = msgs(head + "@a1\n  accept 900001\n")
        self.assertIn("Zeile ohne Herkunft und ohne #src", found)
        found = msgs(head + "#src route\n@a1\n  accept 900001 | src=route status=unbestätigt\n")
        self.assertTrue(any("#src braucht Quellen und Status" in m for m in found), found)

    def test_clean_minimal_file_passes(self):
        self.assertEqual([], msgs(HEAD2 + "@a1 lv=22\n  accept 900001\n"))

    def test_hidden_step_without_element_marks_a_place(self):
        self.assertEqual([], msgs(HEAD2 + "@a1 lv=22\n  accept 900001\n@a2 hidden\n@a3 until=a2\n  accept 900002\n"))
        self.assertEqual([], msgs(HEAD2 + "@a1 lv=22\n  accept 900001\n@a2 hidden after=a1\n"))


SECOND = HEAD2.replace("t-x", "t2-speed-core-02-1424") + "@s1 lv=24\n  accept 900020\n"
TEXTS = {"s4-trainer": {"deDE": "Beim Lehrer lernen", "enUS": "Learn at the trainer"},
         "s4-text-1": {"deDE": "Nimm {quest:900001} an."},
         "s8-ja": {"deDE": "Ja", "enUS": "Yes"}, "s8-nein": {"deDE": "Nein", "enUS": "No"}}
HORDE_COMBOS = [(r, c) for r, c in game.all_combos() if game.faction_of(r) == game.HORDE]


def route_of(*texts):
    mods = {}
    for t in texts:
        m = routefmt.parse(t)
        mods[m.key] = m
    return mods


class LintFormat2(unittest.TestCase):
    """Format 2 rules (docs/ROUTE-FORMAT.md §Linter): the clean fixture passes, each prepared error is found
    with exactly its code."""

    @classmethod
    def setUpClass(cls):
        cls.facts = lint.Facts.load()
        with open(GOOD, encoding="utf-8") as fh:
            cls.good = fh.read()

    def lint_one(self, text, texts=TEXTS):
        return [e.code for e in lint.lint_module(routefmt.parse(text), self.facts, texts)]

    def test_good_fixture_passes_module_rules(self):
        self.assertEqual([], self.lint_one(self.good))

    def test_good_route_passes_every_combination(self):
        mods = route_of(self.good, SECOND)
        comp = routefmt.parse_compose("#faction Horde\n#mode speed\ncore t2-speed-core-01-1420 t2-speed-core-02-1424\n")
        errs = lint.lint_all(mods, [comp], self.facts, combo_list=HORDE_COMBOS, modes=("speed",), texts={"Horde": TEXTS})
        self.assertEqual([], [str(e) for e in errs])

    def test_faction_checked_in_the_modes_of_its_compose(self):
        # the Horde names speed only: no error for explorer; a faction without a COMPOSE is still an error
        mods = route_of(self.good, SECOND)
        comp = routefmt.parse_compose("#faction Horde\n#mode speed\ncore t2-speed-core-01-1420 t2-speed-core-02-1424\n")
        errs = lint.lint_all(mods, [comp], self.facts, combo_list=HORDE_COMBOS, modes=routefmt.MODES,
                             texts={"Horde": TEXTS})
        self.assertEqual([], [str(e) for e in errs])
        errs = lint.lint_all(mods, [], self.facts, combo_list=HORDE_COMBOS[:1], modes=routefmt.MODES,
                             texts={"Horde": TEXTS})
        self.assertEqual(sorted(e.msg for e in errs if e.code == "compose"),
                         sorted("keine Zusammenstellung für %s/%s/%s" % (m, game.RACES[HORDE_COMBOS[0][0]][0],
                                                                        game.CLASSES[HORDE_COMBOS[0][1]]) for m in routefmt.MODES))
        # a COMPOSE without speed: speed is still an error, the mode it names is checked
        only = routefmt.parse_compose("#faction Horde\n#mode explorer\ncore t2-speed-core-01-1420 t2-speed-core-02-1424\n")
        errs = lint.lint_all(mods, [only], self.facts, combo_list=HORDE_COMBOS[:1], modes=routefmt.MODES,
                             texts={"Horde": TEXTS})
        self.assertIn("keine Zusammenstellung für speed/%s/%s" % (game.RACES[HORDE_COMBOS[0][0]][0],
                                                               game.CLASSES[HORDE_COMBOS[0][1]]),
                      [e.msg for e in errs if e.code == "compose"])

    CASES = [
        ("@a1\n  accept 900001 | status=unbestätigt\n", "herkunft"),
        ("@a1\n  accept 900001 | src=wiki status=unbestätigt\n", "quelle"),
        ("@a1\n  accept 900001 | src=route status=bestätigt\n", "status"),
        ("@a1\n  goto 1420 9999.0,9999.0\n", "karte"),
        ("@a1\n  unless zone 306\n  accept 900001\n", "karte"),
        ("@a1\n  hint fehlt-noch\n", "text"),
        ("@a1\n  choose s8-ja fehlt-noch\n", "text"),
        ("@a1\n  text fehlt-noch\n", "text"),
        ("@a1\n  accept 5\n", "fraktion"),
        ("@a1\n  accept 900001\n@a1\n  accept 900002\n", "schritt"),
    ]

    def test_each_module_error_has_its_code(self):
        for text, code in self.CASES:
            with self.subTest(code=code):
                self.assertEqual([code], self.lint_one(HEAD2 + text))

    def test_zone_condition_on_a_map_inside_an_instance(self):
        self.assertEqual([], self.lint_one(HEAD2 + "@a1\n  unless zone 304\n  unless zone 305\n  accept 900001\n"))

    def test_optional_header_is_format1_only(self):
        self.assertEqual(["kopf"], self.lint_one(HEAD2 + "#optional beruf 900001\n@a1\n  accept 900001\n"))

    def verweis(self, *texts, keys=None):
        mods = route_of(*texts)
        keys = keys or [m for m in mods]
        out = []
        for race, cls in HORDE_COMBOS:
            out += lint.lint_route2(mods, keys, race, cls, "x")
        return sorted({e.code + " " + e.msg.split(" [")[0] for e in out})

    def test_after_a_step_the_combination_does_not_see(self):
        found = self.verweis(HEAD2 + "@a1 << class=MAGE\n  accept 900001\n@a2 after=a1\n  accept 900002\n")
        self.assertEqual(["verweis after=a1: diese Kombination sieht den Schritt nicht"], found)

    def test_jump_to_a_step_the_combination_does_not_see(self):
        found = self.verweis(HEAD2 + "@a1\n  jump a2\n@a2 << class=MAGE\n  accept 900001\n")
        self.assertEqual(["verweis jump=a2: diese Kombination sieht den Schritt nicht"], found)

    def test_reference_to_a_module_outside_the_route(self):
        found = self.verweis(HEAD2 + "@a1 until=t-y/a1\n  accept 900001\n@a2\n  accept 900002\n")
        self.assertEqual(["verweis until=t-y/a1: Modul nicht in der Route dieser Kombination"], found)

    def test_until_a_hidden_step_is_no_error(self):
        self.assertEqual([], self.verweis(HEAD2 + "@a1 until=a2\n  fly 23\n@a2 << class=MAGE\n  accept 900001\n"))

    def test_text_table(self):
        errs = lint.lint_texts({"Horde": {"a-b": {"deDE": "Text"}, "c-d": {"deDE": "Episch!", "enUS": "x"}}})
        self.assertEqual(["sperrliste", "text"], sorted(e.code for e in errs))

    def test_step_text_needs_german_only(self):
        # owner 26.12.2026: our step texts are German, an English client keeps the line the elements build
        mods = route_of(HEAD2 + "@a1\n  accept 900001\n  text a1-1\n  text a1-2\n  hint a1-h\n  text a1-h\n")
        keys = lint.text_keys(mods)
        self.assertEqual({"Horde": {"a1-1", "a1-2"}}, keys)
        table = {"Horde": {"a1-1": {"deDE": "Nimm an."}, "a1-2": {"enUS": "Accept."}, "a1-h": {"deDE": "Hinweis"}}}
        msgs = sorted(e.msg for e in lint.lint_texts(table, step_texts=keys, mixed=lint.mixed_keys(mods)))
        # a1-2 without German and with English, a1-h is step text and hint at once (and the hint needs English)
        self.assertEqual(["Schritttext 'a1-2' mit enUS: andere Clients behalten bis zur Freigabe die Zeile der Elemente",
                          "Text 'a1-2' ohne deDE", "Text 'a1-h' ist Schritttext und Hinweis oder Antwort zugleich",
                          "Text 'a1-h' ohne enUS"], msgs)
        clean = {"Horde": {"a1-1": {"deDE": "Nimm an."}, "a1-2": {"deDE": "Sprich mit ihm."}}}
        self.assertEqual([], lint.lint_texts(clean, step_texts={"Horde": {"a1-1", "a1-2"}}))
        self.assertEqual(["text"], self.lint_one(HEAD2 + "@a1\n  text a1-2\n", texts=table["Horde"]))
        self.assertEqual([], self.lint_one(HEAD2 + "@a1\n  text a1-1\n", texts=table["Horde"]))


class CompileFormat2(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with open(GOOD, encoding="utf-8") as fh:
            mods = route_of(fh.read(), SECOND)
        comp = routefmt.parse_compose("#faction Horde\n#mode speed\ncore t2-speed-core-01-1420 t2-speed-core-02-1424\n")
        cls.lua = compiler.compile_faction(game.HORDE, mods, comp, {}, {"texts": TEXTS})

    def test_layout(self):
        lua = self.lua
        self.assertIn("\tformat = 2,", lua)
        self.assertIn('{ 39, "s4-text-1", 32, 0, quests = { 900001 }, flytime = true, c = { 8 } }', lua)
        de, en = lua.split("\t\tdeDE = {")[1].split("\t\tenUS = {")
        self.assertIn('["s4-text-1"] = "Nimm {quest:900001} an.",', de)
        self.assertNotIn("s4-text-1", en.split("\t},")[0])
        self.assertIn('{ id = "s1", lv = 22, till = "", when = { { 1, { 900001 } }, { 6, 1458, neg = true } }, { 6, 0, 1411, 32, 0 } },', lua)
        self.assertIn('alt = { { r = { 6 } }, { r = { 2, 8 }, c = { 7 } }, { c = { 3 } } }', lua)
        self.assertIn("{ 5, 1452, 28.1, 35.3, 40, 32, 0, 1, pct = true, via = true }", lua)
        self.assertIn('{ 2, 900003, 32, 0, obj = 1 }', lua)
        self.assertIn('{ 3, 900006, 32, 0, any = { 900006, 900007 } }', lua)
        self.assertIn('{ 9, 16, 1, 1, 21 }', lua)
        self.assertIn('{ 15, 576, 1, 4 }', lua)
        self.assertIn('id = "s4", lv = 24, hide = true, nocheck = true, till = "t2-speed-core-02-1424/s1", group = 3', lua)
        self.assertIn('id = "s7", lv = 24, till = "*", group = 0, when = { { 21, 3567 }, { 21, 783, neg = true, c = { 11 } }, '
            '{ 23, 10, neg = true } }', lua)
        self.assertIn('{ 36, "s5", 32, 0 }', lua)
        self.assertIn('{ 37, { "s8-ja", "s8-nein" }, 32, 0 }', lua)
        self.assertIn('when = { { 22, "s8", 2 } }', lua)
        self.assertIn('["s8-nein"] = "Nein",', lua)
        self.assertIn('["s4-trainer"] = "Beim Lehrer lernen",', lua)

    def test_every_verb_has_a_code(self):
        self.assertEqual(set(routefmt.VERBS) | set(routefmt.VERBS2), set(compiler.VERB_CODE2))

    def test_stylua_parses_the_output(self):
        if not shutil.which("stylua"):
            self.skipTest("stylua not installed")
        with tempfile.NamedTemporaryFile("w", suffix=".lua", delete=False, encoding="utf-8") as fh:
            fh.write(self.lua)
        try:
            r = subprocess.run(["stylua", "--check", fh.name], capture_output=True, text=True)
            self.assertNotEqual(2, r.returncode, r.stderr)  # 2: stylua could not parse the file
        finally:
            os.unlink(fh.name)

    def test_missing_text_stops(self):
        with open(GOOD, encoding="utf-8") as fh:
            mods = route_of(fh.read())
        comp = routefmt.parse_compose("#faction Horde\n#mode speed\ncore t2-speed-core-01-1420\n")
        with self.assertRaises(ValueError):
            compiler.compile_faction(game.HORDE, mods, comp, {}, {"texts": {}})


class LevelPoints(unittest.TestCase):
    """"level >7+3960": level 7 and 3960 experience points into it (guides 1 to 22 wait for points inside a level)."""

    def cond(self, line):
        mod = routefmt.parse(HEAD2 + "@a1\n  accept 900001\n  %s\n" % line)
        self.assertEqual([], mod.errors)
        return mod.steps[0].conds[0]

    def test_parse(self):
        c = self.cond("unless level >7+3960")
        self.assertEqual((">", 7, 3960, True), (c.args["op"], c.args["n"], c.args["pts"], c.neg))
        self.assertIsNone(self.cond("when level >7").args.get("pts"))

    def test_compile_appends_points(self):
        plain = compiler._cond2(self.cond("when level >7"))
        pts = compiler._cond2(self.cond("when level >7+3960"))
        self.assertEqual(plain.replace(" }", ", 3960 }"), pts)

    def test_points_need_a_level(self):
        self.assertTrue(msgs(HEAD2 + "@a1\n  accept 900001\n  when level >+3960\n"))


class FlightKnown(LevelPoints):
    """"flight <node>": the character knows the flight point (the walk for flyers without it, Forever case 1)."""

    def test_parse_and_compile(self):
        c = self.cond("unless flight 10")
        self.assertEqual(("flight", 10, True), (c.kind, c.args["id"], c.neg))
        self.assertEqual("{ 23, 10, neg = true }", compiler._cond2(c))
        self.assertEqual("{ 23, 10 }", compiler._cond2(self.cond("when flight 10")))

    def test_bad_node(self):
        for bad in ("", "x", "10.2"):
            self.assertTrue(msgs(HEAD2 + "@a1\n  accept 900001\n  when flight %s\n" % bad), bad)

    test_compile_appends_points = test_points_need_a_level = None


class Worth(LevelPoints):
    """"worth <op><copper>": money plus the sell value of the items in the bags (a money goal from loot, Durotar s2)."""

    def test_parse_and_compile(self):
        c = self.cond("unless worth >=10")
        self.assertEqual(("worth", 10, True), (c.kind, c.args["n"], c.neg))
        self.assertEqual("{ 24, 4, 10, neg = true }", compiler._cond2(c))
        self.assertEqual("{ 24, 1, 35 }", compiler._cond2(self.cond("when worth <35")))

    def test_bad_amount(self):
        for bad in ("", "10", ">=x", ">=1.5"):
            self.assertTrue(msgs(HEAD2 + "@a1\n  accept 900001\n  when worth %s\n" % bad), bad)

    test_parse = test_compile_appends_points = test_points_need_a_level = None


class DungeonPart(LevelPoints):
    """"dungeon 2557.3": the third dungeon of area 2557 (dungeons that share an area, such as the wings of Dire Maul)."""

    def test_parse_and_compile(self):
        whole, part = self.cond("when dungeon 2557"), self.cond("when dungeon 2557.3")
        self.assertEqual((2557, None), (whole.args["id"], whole.args.get("part")))
        self.assertEqual((2557, 3), (part.args["id"], part.args["part"]))
        self.assertEqual(compiler._cond2(whole).replace("2557", "2557, 3", 1), compiler._cond2(part))

    def test_bad_part(self):
        for bad in ("2557.", "2557.0", "2557.x"):
            self.assertTrue(msgs(HEAD2 + "@a1\n  accept 900001\n  when dungeon %s\n" % bad), bad)

    test_parse = test_compile_appends_points = test_points_need_a_level = None


class Danger(unittest.TestCase):
    """"danger <level>": the highest level of the hostile creatures near the step's waypoints."""

    def test_parse_and_compile(self):
        mod = routefmt.parse(HEAD2 + "@a1\n  goto 1413 -100,-2000 via\n  goto 1413 -120,-2050\n  danger 30\n")
        self.assertEqual([], mod.errors)
        el = mod.steps[0].elements[2]
        self.assertEqual(("danger", 30), (el.verb, el.args["level"]))
        self.assertEqual("{ 38, 30, 32, 0 }", compiler._element2(el))

    def test_bad_level(self):
        for bad in ("", "0", "x", "100"):
            self.assertTrue(msgs(HEAD2 + "@a1\n  goto 1413 -100,-2000 via\n  danger %s\n" % bad), bad)


class ManualAccept(unittest.TestCase):
    """"accept <q> manual" (owner 27.12.2026): the quest automation never takes the quest."""

    def test_parse_and_compile(self):
        mod = routefmt.parse(HEAD2 + "@a1\n  accept 900001 manual\n  accept 900002\n")
        self.assertEqual([], mod.errors)
        a, b = mod.steps[0].elements
        self.assertEqual({"q": 900001, "manual": True}, a.args)
        self.assertTrue(a.v2)
        self.assertEqual("{ 1, 900001, 32, 0, manual = true }", compiler._element2(a))
        self.assertEqual("{ 1, 900002, 32, 0 }", compiler._element2(b))

    def test_bad_flag(self):
        self.assertTrue(msgs(HEAD2 + "@a1\n  accept 900001 manuell\n"))


class HearthstonePair(unittest.TestCase):
    """"pair=<id>" (owner 27.12.2026): the steps of a hearthstone pair are one choice."""

    def test_parse_and_compile(self):
        mod = routefmt.parse(HEAD2 + "@a1 until=a3 pair=a1\n  hs\n@a2 until=a3 pair=a1\n  area 976\n@a3\n  accept 900001\n")
        self.assertEqual([], mod.errors)
        self.assertEqual("a1", mod.steps[1].opts["pair"])
        self.assertIn('pair = "a1"', compiler._step2(mod.steps[1]))
        self.assertNotIn("pair", compiler._step2(mod.steps[2]))

    def test_pair_names_no_step(self):
        self.assertTrue(msgs(HEAD2 + "@a1 pair=a9\n  hs\n"))


class TurninNowaitSwitch(unittest.TestCase):
    """TURNIN_NOWAIT (owner 27.12.2026): one value turns `nowait` off in the compiled data."""

    def el(self):
        mod = routefmt.parse(HEAD2 + "@a1\n  turnin 900001 nowait\n")
        self.assertEqual([], mod.errors)
        return mod.steps[0].elements[0]

    def test_on(self):
        self.assertTrue(compiler.TURNIN_NOWAIT)
        self.assertEqual("{ 3, 900001, 32, 0, nowait = true }", compiler._element2(self.el()))

    def test_off_turns_it_back(self):
        old = compiler.TURNIN_NOWAIT
        compiler.TURNIN_NOWAIT = False
        try:
            self.assertEqual("{ 3, 900001, 32, 0 }", compiler._element2(self.el()))
        finally:
            compiler.TURNIN_NOWAIT = old


class SupplyMarker(unittest.TestCase):
    """Rule F9 (Discord 23.12.2026, review B1): `collect X for=q` marks `supply = true` when X is no item objective of
    q in Blizzard's quest data, or, for a quest that data does not describe, when the step has a vendor. The runtime
    then brings it back beside an open turn-in of q no more (ammunition for 190 at the arrow merchant)."""

    GOALS = compiler.item_goals([
        {"q": 900010, "type": 0, "obj": [{"k": "kill", "id": 683, "n": 1}]},
        {"q": 900011, "type": 0, "obj": [{"k": "item", "id": 8593, "n": 1}, {"k": "object", "id": 77, "n": 2}]},
        {"q": 900012, "obj": [{"k": "item", "id": 5, "n": 1}]},  # no quest cache record (no type): not described
    ])

    def els(self, body, goals=GOALS):
        mod = routefmt.parse(HEAD2 + "@a1\n" + body)
        self.assertEqual([], mod.errors)
        st = mod.steps[0]
        return [compiler._element2(el, compiler._supply(st, el, goals)) for el in st.elements if el.verb == "collect"]

    def test_item_goals_reads_only_items_of_described_quests(self):
        self.assertEqual({900010: set(), 900011: {8593}}, self.GOALS)

    def test_objective_item_stays_a_goal(self):
        self.assertEqual(["{ 4, 8593, 1, 32, 0, quest = 900011, obj = 1 }"], self.els("  collect 8593 1 for=900011.1\n"))

    def test_item_that_is_no_objective_is_a_supply(self):
        # error case: ammunition tied to a quest whose objective is a kill (Hunter, 08-1434 s35 for 190)
        self.assertEqual(["{ 4, 3030, 1800, 32, 0, quest = 900010, obj = 1, supply = true }"],
                         self.els("  collect 3030 1800 for=900010.1\n"))
        # an item of another quest's objective list, or another kind with the same ID, is no objective either
        self.assertEqual(["{ 4, 77, 1, 32, 0, quest = 900011, supply = true }"], self.els("  collect 77 1 for=900011\n"))

    def test_quest_without_blizzard_data_is_a_supply_only_at_a_vendor(self):
        self.assertEqual(["{ 4, 159, 10, 32, 0, quest = 900012, obj = 1, supply = true }"],
                         self.els("  vendor 2115\n  collect 159 10 for=900012.1\n"))
        self.assertEqual(["{ 4, 159, 10, 32, 0, quest = 900012, obj = 1 }"], self.els("  collect 159 10 for=900012.1\n"))

    def test_without_quest_or_goals_nothing_is_marked(self):
        self.assertEqual(["{ 4, 3030, 1800, 32, 0 }"], self.els("  vendor 2115\n  collect 3030 1800\n"))
        self.assertEqual(["{ 4, 3030, 1800, 32, 0, quest = 900010 }"], self.els("  collect 3030 1800 for=900010\n", None))

    def test_compile_faction_marks_from_extra_goals(self):
        mods = route_of(HEAD2.replace("t-x", "t2-speed-core-01-1420") + "@a1\n  accept 900010\n  collect 3030 1800 for=900010\n")
        comp = routefmt.parse_compose("#faction Horde\n#mode speed\ncore t2-speed-core-01-1420\n")
        self.assertIn("quest = 900010, supply = true }", compiler.compile_faction(game.HORDE, mods, comp, {}, {"goals": self.GOALS}))
        self.assertNotIn("supply", compiler.compile_faction(game.HORDE, mods, comp, {}, {}))


if __name__ == "__main__":
    unittest.main()


class BlockList(unittest.TestCase):
    """Typical AI phrases stay blocked, instructions with the same words pass (26.12.2026)."""

    def test_advertising_is_blocked(self):
        for text in (
            "Lass dich von der Atmosphäre verzaubern.",
            "Lass dich{warn} verzaubern{/warn}.",
            "Lasst euch verzaubern.",
            "Klick die {obj|epische Truhe} an.",
            "Geh zu {npc|Gar'thok 🙂}.",
            "Klick das {obj|GESUCHT! Schild} an!",
            "Tauche ein in die Welt.",
        ):
            self.assertTrue(lint.blocked(text), text)

    def test_instructions_pass(self):
        for text in (
            "Stirb und lass dich beim {npc|Geistheiler} wiederbeleben.",
            "Verlass dich nicht darauf.",
            "Im Wald taucht ein Trupp auf.",
            "Klick das {obj|GESUCHT! Schild} an.",
            "Lass dich fallen. Die Feuer verzaubern dich.",
        ):
            self.assertEqual(lint.blocked(text), [], text)
