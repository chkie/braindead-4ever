# SPDX-License-Identifier: GPL-3.0-or-later
"""Format 2 of the route format (docs/ROUTE-FORMAT.md §Format 2): the parser reads every construct of the
clean fixture, finds each prepared error with its message, keeps format 1 files strict, and lint and compile
stop at a format 2 module. Run from the repository root:

  python3 -m unittest tools.tests.test_format2
"""

import os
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
        self.assertEqual({"id": 576, "op": "<", "standing": "neutral"}, s3.conds[12].args)
        self.assertEqual({"n": 4, "m": 6}, s3.conds[19].args)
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
        ("@a1\n  goto 1420 50%,50 r=5\n", "Argumente von 'goto' passen nicht"),
        ("@a1\n  turnin 900001 later\n", "Argumente von 'turnin' passen nicht"),
        ("@a1\n  hint Groß\n", "Argumente von 'hint' passen nicht"),
        ("@a1\n  jump zz\n", "jump zz nennt keinen Schritt"),
        ("@a1\n  accept 900001\n@a2\n  jump a1\n", "jump a1 führt zurück"),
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


class LintAndCompileStop(unittest.TestCase):
    def test_lint_reports_format(self):
        mod = routefmt.parse_file(GOOD)
        errs = lint.lint_module(mod, None)
        self.assertEqual(["format"], [e.code for e in errs])

    def test_compile_refuses(self):
        mod = routefmt.parse_file(GOOD)
        comp = routefmt.parse_compose("#faction Horde\n#mode speed\nstart %s << race=ORC\n" % mod.key)
        with self.assertRaises(ValueError):
            compiler.compile_faction(game.HORDE, {mod.key: mod}, comp)


if __name__ == "__main__":
    unittest.main()
