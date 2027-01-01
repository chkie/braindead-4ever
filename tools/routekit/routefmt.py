# SPDX-License-Identifier: GPL-3.0-or-later
"""Parser for the Braindead 4ever route format (docs/ROUTE-FORMAT.md).

The parser only reads and reports syntax errors; every content rule lives in lint.py.
"""

import re

from . import game

VERBS = {
    # verb: (argument pattern, data element?)
    "accept": (r"(?P<q>\d+)", True),
    "complete": (r"(?P<q>\d+)", True),
    "turnin": (r"(?P<q>\d+)", True),
    "collect": (r"(?P<item>\d+)\s+(?P<n>\d+)", True),
    "goto": (r"(?P<map>\d+)\s+(?P<wx>-?\d+(?:\.\d+)?),(?P<wy>-?\d+(?:\.\d+)?)(?:\s+r=(?P<r>\d+(?:\.\d+)?))?", True),
    "travel": (r"(?P<how>walk|fly|boat|zeppelin|airship|tram|portal|hearth)\s+(?P<map>\d+)", False),
    "hs": (r"", False),
    "sethome": (r"", False),
    "fp": (r"", False),
    "train": (r"", False),
    "xp": (r"(?P<level>\d+)", False),
    "note": (r'"(?P<text>[^"]*)"', False),
}
HEADERS_REQUIRED = ("module", "kind", "faction", "mode", "levels", "label", "version", "sources")
HEADERS = set(HEADERS_REQUIRED) | {"for", "text", "optional", "format", "src"}
FORMATS = ("1", "2")

# --- format 2 (docs/ROUTE-FORMAT.md §Format 2) -------------------------------------------------------
# Patterns are tried after the format 1 pattern of the same verb; a line only format 2 can read is marked
# as format 2 and is an error in a format 1 file.
_N = r"\d+"
_F = r"-?\d+(?:\.\d+)?"
_P = r"\d+(?:\.\d+)?"
_IDS = r"\d+(?:,\d+)*"
_R = r"(?:\s+r=(?P<r>" + _P + r"))?"
_VIA = r"(?:\s+(?P<via>via))?"
STANDINGS = ("hated", "hostile", "unfriendly", "neutral", "friendly", "honored", "revered", "exalted")
VERBS2 = {
    # manual: the quest automation never takes this quest (owner 27.12.2026), the player accepts it himself
    "accept": [r"any\s+(?P<qs>" + _IDS + r")", r"(?P<q>\d+)\s+(?P<manual>manual)"],
    "complete": [r"(?P<q>\d+)\.(?P<obj>\d+)"],
    "turnin": [
        r"any\s+(?P<qs>" + _IDS + r")",
        r"(?P<q>\d+)(?:\s+reward=(?P<reward>\d+))?(?:\s+(?P<nowait>nowait))?",
    ],
    "collect": [r"(?P<item>\d+)\s+(?P<n>\d+)\s+for=(?P<q>\d+)(?:\.(?P<obj>\d+))?"],
    "goto": [
        r"(?P<map>\d+)\s+(?P<wx>" + _F + r"),(?P<wy>" + _F + r")" + _R + _VIA,
        r"(?P<map>\d+)\s+(?P<px>" + _P + r")%,(?P<py>" + _P + r")%" + _R + _VIA,
    ],
    "travel": [r"(?P<map>\d+)"],
    "area": [r"(?P<area>\d+)(?:\s+(?P<inside>inside))?"],
    "fly": [r"(?P<node>\d+)"],
    "fp": [r"(?P<node>\d+)"],
    "sethome": [r"(?P<area>\d+)"],
    "learn": [r"(?P<spell>\d+)"],
    "xp": [r"(?P<level>\d+)\+(?P<pts>\d+)"],
    "skill": [r"(?P<skill>\d+)\s+(?P<value>\d+)"],
    "rep": [r"(?P<faction>\d+)\s+(?P<standing>" + "|".join(STANDINGS) + r")"],
    "abandon": [r"(?P<q>\d+)"],
    "destroy": [r"(?P<item>\d+)"],
    "equip": [r"(?P<item>\d+)\s+(?P<slot>\d+)"],
    "bank": [r"(?P<dir>take|put)\s+(?P<items>" + _IDS + r")"],
    "stable": [r""],
    "deathskip": [r""],
    "use": [r"(?P<item>\d+)(?:\s+for=(?P<q>\d+))?"],
    "cast": [r"(?P<spell>\d+)"],
    "vendor": [r"(?P<npc>\d+)?"],
    "dialog": [r"(?:npc=(?P<npc>\d+))?(?:\s*\bchoices=(?P<choices>" + _IDS + r"))?(?:\s*\boption=(?P<option>\d+))?"],
    "target": [r"(?P<npc>\d+)"],
    "kill": [r"(?P<npc>\d+)"],
    "scan": [r"(?P<npc>\d+)"],
    "line": [r"(?P<map>\d+)(?P<points>(?:\s+" + _P + r"," + _P + r")+)"],
    "pin": [
        r"(?P<map>\d+)\s+(?P<wx>" + _F + r"),(?P<wy>" + _F + r")",
        r"(?P<map>\d+)\s+(?P<px>" + _P + r")%,(?P<py>" + _P + r")%",
    ],
    "timer": [r"(?P<secs>\d+)"],
    "hint": [r"(?P<key>[a-z0-9]+(?:-[a-z0-9]+)*)"],
    # our step text, one line of it per element (deDE only, owner 26.12.2026): in a client language with a text for
    # the step's text elements they take the place of the line the elements build; quests= drops a line to accept,
    # turn in or abandon once none of these quests has a part shown; flytime adds the flight time of the step's fly
    "text": [r"(?P<key>[a-z0-9]+(?:-[a-z0-9]+)*)(?:\s+quests=(?P<quests>" + _IDS + r"))?(?:\s+(?P<flytime>flytime))?"],
    "link": [r'"(?P<url>[^"\s]+)"'],
    "jump": [r"(?P<to>(?:[A-Za-z0-9-]+/)?[a-z0-9]+)"],
    # the highest level of the hostile creatures near the step's waypoints: the step window warns when it lies
    # 5 or more above the character
    "danger": [r"(?P<level>[1-9]\d?)"],
    # answers in the step window, one text key each (1 to 9): the step is done with an answer, or when its other
    # counted parts are done
    "choose": [r"(?P<keys>[a-z0-9]+(?:-[a-z0-9]+)*(?:\s+[a-z0-9]+(?:-[a-z0-9]+)*){0,8})"],
}
INT_ARGS = ("q", "item", "n", "map", "level", "obj", "reward", "area", "node", "spell", "pts", "skill", "value",
            "faction", "slot", "npc", "option", "secs")
FLOAT_ARGS = ("wx", "wy", "r", "px", "py")
LIST_ARGS = ("qs", "items", "choices", "quests")
FLAG_ARGS = ("nowait", "via", "inside", "flytime", "manual")

# Step options of format 2: flags and key=value.
STEP_FLAGS = ("opt", "loop", "pin", "hidden", "nocheck", "solo")
OPS = ("<=", ">=", "<", ">", "=")
_OP = r"(?P<op><=|>=|<|>|=)"
# Conditions of format 2: "when <cond>" / "unless <cond>".
CONDS = {
    "quest": r"(?P<what>log|done|complete|open)\s+(?P<all>all:)?(?P<qs>" + _IDS + r")",
    "level": _OP + r"(?P<n>\d+)(?:\+(?P<pts>\d+))?",
    "zone": r"(?P<id>\d+)",
    "area": r"(?P<id>\d+)",
    "item": r"(?P<id>\d+)\s+" + _OP + r"(?P<n>\d+)",
    "gear": r"(?P<slot>\d+)\s+(?P<stat>dps|armor|quality)\s+" + _OP + r"(?P<value>" + _P + r")",
    "money": _OP + r"(?P<n>\d+)",
    "worth": _OP + r"(?P<n>\d+)",  # money plus the sell value of the grey items in the bags
    "cooldown": r"(?P<what>item|spell)\s+(?P<id>\d+)\s+" + _OP + r"(?P<n>\d+)",
    "aura": r"(?P<id>\d+)",
    "home": r"(?P<id>\d+)",
    "skill": r"(?P<id>\d+)\s+" + _OP + r"(?P<n>\d+)",
    "rep": r"(?P<id>\d+)\s+" + _OP + r"(?P<standing>" + "|".join(STANDINGS) + r")",
    "dungeon": r"(?P<id>\d+)(?:\.(?P<part>[1-9]\d*))?",  # part: dungeons that share an area (wings)
    "rules": r"(?P<what>hardcore)",
    "realm": r"(?P<what>hardcore)",
    "play": r"(?P<what>auction|selffound|group)",
    "phase": r"(?P<n>\d+)(?:-(?P<m>\d+))?",
    "picked": r"(?P<step>[a-z0-9]+)\s+(?P<n>[1-9])",  # the player gave answer n at the question of <step>
    "spell": r"(?P<id>\d+)",
    "flight": r"(?P<id>\d+)",  # the character knows the flight point (nodeID of the client)
}
# #optional <kind> <questIDs>: quests the route offers with a choice instead of requiring them (owner
# 2026-11-10, Camping 101: "als Hinweis ... deutlich wegklickbar"); the only kind is "beruf".
OPTIONAL_KINDS = ("beruf",)
KINDS = ("start", "core", "class")
MODES = ("speed", "explorer")
LABELS = ("vorläufig", "stabil")
STATUS = ("unbestätigt", "bestätigt")


class Filter:
    """race=TOKENS class=TOKENS, each list optionally negated with a leading '!'.
    Dimensions are ANDed, tokens within a dimension ORed. With allow_or (format 2 steps and elements),
    alternatives separated by "or" are ORed; each alternative is a filter of its own (alts)."""

    def __init__(self, text, allow_or=False):
        self.text = text.strip()
        self.races = None  # set of raceIDs that pass
        self.classes = None
        self.errors = []
        self.alts = None  # format 2: list of Filter, one of them must apply
        if allow_or and re.search(r"(^|\s)or(\s|$)", self.text):
            parts = re.split(r"(?:^|\s+)or(?:\s+|$)", self.text)
            self.alts = []
            for p in parts:
                if not p.strip():
                    self.errors.append("leere Alternative im Filter '%s'" % self.text)
                    continue
                f = Filter(p)
                self.errors.extend(f.errors)
                self.alts.append(f)
            return
        for part in self.text.split():
            m = re.fullmatch(r"(race|class)=(!?)([A-Z_,]+)", part)
            if not m:
                self.errors.append("unbekannter Filter '%s'" % part)
                continue
            dim, neg, tokens = m.groups()
            table = game.RACE_BY_TOKEN if dim == "race" else game.CLASS_BY_TOKEN
            ids = set()
            for t in tokens.split(","):
                if t not in table:
                    self.errors.append("unbekanntes Filter-Token '%s'" % t)
                else:
                    ids.add(table[t])
            universe = set(game.RACES) if dim == "race" else set(game.CLASSES)
            if neg:
                ids = universe - ids
            if dim == "race":
                self.races = ids if self.races is None else self.races & ids
            else:
                self.classes = ids if self.classes is None else self.classes & ids

    def applies(self, race, cls):
        if self.alts is not None:
            return any(f.applies(race, cls) for f in self.alts)
        return (self.races is None or race in self.races) and (self.classes is None or cls in self.classes)


class Element:
    def __init__(self, verb, args, line, filt=None, prov=None, v2=False):
        self.verb = verb
        self.args = args
        self.line = line
        self.filter = filt
        self.prov = prov or {}
        self.v2 = v2  # only format 2 reads it

    @property
    def src(self):
        return self.prov.get("src", [])

    @property
    def status(self):
        return self.prov.get("status")


class Condition:
    """Format 2: "when <kind> ..." (neg False) or "unless <kind> ..." (neg True)."""

    def __init__(self, kind, args, neg, line, filt=None, prov=None):
        self.kind = kind
        self.args = args
        self.neg = neg
        self.line = line
        self.filter = filt
        self.prov = prov or {}

    @property
    def src(self):
        return self.prov.get("src", [])

    @property
    def status(self):
        return self.prov.get("status")


class Step:
    def __init__(self, sid, line, lv=None, filt=None, ret=None):
        self.id = sid
        self.line = line
        self.lv = lv
        self.filter = filt
        self.ret = ret  # reason for returning to a zone left earlier
        self.elements = []
        self.opts = {}  # format 2 step options: flag -> True, "until"/"after" -> step ID, "next" or "end", "group" -> n (0: size not given), "pair" -> step ID
        self.conds = []  # format 2 conditions


class Module:
    def __init__(self, path):
        self.path = path
        self.header = {}
        self.header_lines = {}
        self.steps = []
        self.errors = []  # (line, message)
        self.filter = None

    @property
    def key(self):
        return self.header.get("module")

    @property
    def faction(self):
        return self.header.get("faction")

    @property
    def mode(self):
        return self.header.get("mode")

    @property
    def kind(self):
        return self.header.get("kind")

    @property
    def format(self):
        """1 or 2 (#format; without it 1)."""
        return 2 if self.header.get("format") == "2" else 1

    def optional(self):
        """{kind: [questID, ...]} of the #optional line, {} without one; None when it does not parse."""
        v = self.header.get("optional")
        if v is None:
            return {}
        parts = v.split()
        if len(parts) < 2 or not all(p.isdigit() for p in parts[1:]):
            return None
        return {parts[0]: [int(p) for p in parts[1:]]}

    def levels(self):
        m = re.fullmatch(r"(\d+)-(\d+)", self.header.get("levels", ""))
        return (int(m.group(1)), int(m.group(2))) if m else None


PROV_RE = re.compile(r"\|\s*(?P<prov>.*)$")
STEP_RE = re.compile(r"^@(?P<id>[a-z0-9]+)(?P<rest>.*)$")


def _strip_comment(line):
    # "--" starts a comment unless it sits inside a quoted note text.
    out, inq = [], False
    i = 0
    while i < len(line):
        c = line[i]
        if c == '"':
            inq = not inq
        if not inq and line.startswith("--", i):
            break
        out.append(c)
        i += 1
    return "".join(out).rstrip()


def _parse_prov(text):
    prov = {}
    for part in text.split():
        if "=" not in part:
            return None, "Herkunftsangabe '%s' ist kein key=value" % part
        k, v = part.split("=", 1)
        if k == "src":
            prov["src"] = [s for s in v.split(",") if s]
        elif k in ("status", "roots"):
            prov[k] = v
        else:
            return None, "unbekannter Herkunftsschlüssel '%s'" % k
    return prov, None


def _convert(args):
    out = {}
    for k, v in args.items():
        if v is None:
            continue
        if k in INT_ARGS:
            out[k] = int(v)
        elif k in FLOAT_ARGS:
            out[k] = float(v)
        elif k in LIST_ARGS:
            out[k] = [int(x) for x in v.split(",")]
        elif k in FLAG_ARGS:
            out[k] = True
        elif k == "points":
            out[k] = [tuple(float(x) for x in p.split(",")) for p in v.split()]
        else:
            out[k] = v
    return out


def _parse_element(body, fmt):
    """(verb, args, v2) or (None, message, None). In a format 1 file a verb only format 2 knows is unknown."""
    verb, _, rest = body.partition(" ")
    rest = rest.strip()
    if fmt != 2 and verb not in VERBS:
        hint = " (gibt es erst in #format 2)" if verb in VERBS2 else ""
        return None, "unbekanntes Verb '%s'%s" % (verb, hint), None
    if verb in VERBS:
        m = re.fullmatch(VERBS[verb][0], rest)
        if m:
            return verb, _convert(m.groupdict()), False
    if verb in VERBS2:
        for pat in VERBS2[verb]:
            m = re.fullmatch(pat, rest)
            if m:
                return verb, _convert(m.groupdict()), True
    if verb not in VERBS and verb not in VERBS2:
        return None, "unbekanntes Verb '%s'" % verb, None
    return None, "Argumente von '%s' passen nicht: '%s'" % (verb, rest), None


def _parse_condition(body):
    """(kind, args) or (None, message)."""
    kind, _, rest = body.partition(" ")
    if kind not in CONDS:
        return None, "unbekannte Bedingung '%s'" % kind
    m = re.fullmatch(CONDS[kind], rest.strip())
    if not m:
        return None, "Bedingung '%s' passt nicht: '%s'" % (kind, rest.strip())
    args = {k: v for k, v in m.groupdict().items() if v is not None}
    for k in ("id", "n", "m", "slot", "pts", "part"):
        if k in args:
            args[k] = int(args[k])
    if "value" in args:
        args["value"] = float(args["value"])
    if "qs" in args:
        args["qs"] = [int(x) for x in args["qs"].split(",")]
    if "all" in args:
        args["all"] = True
    if kind == "gear" and not 1 <= args["slot"] <= 19:
        return None, "Ausrüstungsplatz %d liegt nicht zwischen 1 und 19" % args["slot"]
    if kind == "phase" and "m" in args and args["m"] < args["n"]:
        return None, "Phase %d-%d: Ende vor Anfang" % (args["n"], args["m"])
    return kind, args


def _parse_step_opts(tokens, no, mod):
    """lv and format 2 options of a step line; returns (lv, opts, v2 used)."""
    lv, opts, v2 = None, {}, False
    for tok in tokens:
        lm = re.fullmatch(r"lv=(\d+)", tok)
        if lm:
            lv = int(lm.group(1))
            continue
        km = re.fullmatch(r"(until|after)=((?:[A-Za-z0-9-]+/)?[a-z0-9]+)", tok)
        pm = re.fullmatch(r"pair=([a-z0-9]+)", tok)
        gm = re.fullmatch(r"group=(\d+)", tok)
        if tok in STEP_FLAGS:
            key, val = tok, True
        elif tok == "group":
            key, val = "group", 0
        elif km:
            key, val = km.group(1), km.group(2)
            if key == "after" and val in ("next", "end"):
                mod.errors.append((no, "after=%s nennt keinen früheren Schritt" % val))
                continue
        elif pm:
            key, val = "pair", pm.group(1)
        elif gm:
            key, val = "group", int(gm.group(1))
            if not 2 <= val <= 5:
                mod.errors.append((no, "group=%d: eine Gruppe hat 2 bis 5 Spieler" % val))
                continue
        else:
            mod.errors.append((no, "unbekannte Schrittangabe '%s'" % tok))
            continue
        if key in opts:
            mod.errors.append((no, "Schrittangabe '%s' doppelt" % key))
            continue
        opts[key] = val
        v2 = True
    return lv, opts, v2


def parse(text, path="<route>"):
    mod = Module(path)
    step = None
    v2_lines = []  # (line, what): constructs only format 2 reads
    for no, raw in enumerate(text.splitlines(), 1):
        line = _strip_comment(raw)
        if not line.strip():
            continue
        if line.startswith("#"):
            m = re.fullmatch(r"#(\w+)\s+(.*)", line.strip())
            if not m:
                mod.errors.append((no, "Kopfzeile ohne Wert"))
                continue
            k, v = m.group(1), m.group(2).strip()
            if k not in HEADERS:
                mod.errors.append((no, "unbekannte Kopfzeile #%s" % k))
            elif step is not None:
                mod.errors.append((no, "Kopfzeile #%s nach dem ersten Schritt" % k))
            elif k in mod.header:
                mod.errors.append((no, "Kopfzeile #%s doppelt" % k))
            else:
                mod.header[k] = v
                mod.header_lines[k] = no
                if k == "for":
                    mod.filter = Filter(v)
                    for e in mod.filter.errors:
                        mod.errors.append((no, e))
                elif k == "format" and v not in FORMATS:
                    mod.errors.append((no, "unbekanntes Format '%s'" % v))
                elif k == "src":
                    v2_lines.append((no, "#src"))
            continue
        sm = STEP_RE.match(line.strip())
        if sm:
            rest = sm.group("rest")
            ret = None
            rm = re.search(r'!return\s+"([^"]+)"', rest)
            if rm:
                ret = rm.group(1)
                rest = rest[: rm.start()] + rest[rm.end() :]
            elif "!return" in rest:
                mod.errors.append((no, "!return ohne Grund in Anführungszeichen"))
                rest = rest.replace("!return", "")
            filt = None
            if "<<" in rest:
                rest, ftext = rest.split("<<", 1)
                filt = Filter(ftext, allow_or=True)
                for e in filt.errors:
                    mod.errors.append((no, e))
                if filt.alts is not None:
                    v2_lines.append((no, "Filter mit or"))
            lv, opts, v2 = _parse_step_opts(rest.split(), no, mod)
            if v2:
                v2_lines.append((no, "Schrittangabe"))
            step = Step(sm.group("id"), no, lv, filt, ret)
            step.opts = opts
            mod.steps.append(step)
            continue
        if step is None:
            mod.errors.append((no, "Element vor dem ersten Schritt"))
            continue
        body = line.strip()
        prov = None
        pm = PROV_RE.search(body)
        if pm:
            prov, err = _parse_prov(pm.group("prov"))
            if err:
                mod.errors.append((no, err))
            body = body[: pm.start()].strip()
        filt = None
        if "<<" in body:
            body, ftext = body.split("<<", 1)
            body = body.strip()
            filt = Filter(ftext, allow_or=True)
            for e in filt.errors:
                mod.errors.append((no, e))
            if filt.alts is not None:
                v2_lines.append((no, "Filter mit or"))
        word, _, rest = body.partition(" ")
        if word in ("when", "unless"):
            kind, args = _parse_condition(rest.strip())
            if kind is None:
                mod.errors.append((no, args))
                continue
            step.conds.append(Condition(kind, args, word == "unless", no, filt, prov))
            v2_lines.append((no, "Bedingung"))
            continue
        verb, args, v2 = _parse_element(body, mod.format)
        if verb is None:
            mod.errors.append((no, args))
            continue
        step.elements.append(Element(verb, args, no, filt, prov, v2))
        if v2:
            v2_lines.append((no, "Element '%s'" % verb))
    _finish_format(mod, v2_lines)
    return mod


def _finish_format(mod, v2_lines):
    """Format 1: every format 2 construct is an error. Format 2: #src fills missing provenance, every line
    needs provenance, until=/after= name a step of the module, no empty step."""
    if mod.format != 2:
        for no, what in v2_lines:
            mod.errors.append((no, "%s gibt es erst in #format 2" % what))
        return
    default = None
    if "src" in mod.header:
        parts = mod.header["src"].split()
        if len(parts) != 2 or parts[1] not in STATUS:
            mod.errors.append((mod.header_lines["src"], "#src braucht Quellen und Status, z. B. '#src route unbestätigt'"))
        else:
            default = {"src": [s for s in parts[0].split(",") if s], "status": parts[1]}
    ids = {st.id for st in mod.steps}
    pos = {st.id: i for i, st in enumerate(mod.steps)}
    by_id = {st.id: st for st in mod.steps}
    for i, st in enumerate(mod.steps):
        for key in ("until", "after"):
            target = st.opts.get(key)
            if target == "end" and key == "until":
                continue  # companion until its own parts are done or the module ends
            if target is None or target == "next":
                if target == "next" and i == len(mod.steps) - 1:
                    mod.errors.append((st.line, "until=next am letzten Schritt des Moduls"))
                continue
            if "/" in target:
                continue  # a step of another module: the linter checks it against the route
            if target not in ids:
                mod.errors.append((st.line, "%s=%s nennt keinen Schritt des Moduls" % (key, target)))
            elif target == st.id:
                mod.errors.append((st.line, "%s=%s nennt den Schritt selbst" % (key, target)))
        pair = st.opts.get("pair")
        if pair is not None and pair not in ids:
            mod.errors.append((st.line, "pair=%s nennt keinen Schritt des Moduls" % pair))
        answered = any(c.kind == "picked" and not c.neg for c in st.conds)
        for el in st.elements:
            to = el.args.get("to") if el.verb == "jump" else None
            if to is not None and "/" not in to:
                if to not in ids:
                    mod.errors.append((el.line, "jump %s nennt keinen Schritt des Moduls" % to))
                elif pos[to] <= i and not answered:
                    mod.errors.append((el.line, "jump %s führt zurück; ein Sprung geht nur nach vorn, zurück nur nach "
                                                "einer Antwort (when picked)" % to))
            if el.verb == "choose" and len(set(el.args["keys"].split())) != len(el.args["keys"].split()):
                mod.errors.append((el.line, "choose nennt einen Text zweimal"))
        for c in st.conds:
            if c.kind != "picked":
                continue
            tgt = c.args["step"]
            asks = [el for el in by_id[tgt].elements if el.verb == "choose"] if tgt in by_id else []
            if not asks:
                mod.errors.append((c.line, "picked %s nennt keinen Schritt des Moduls mit choose" % tgt))
            elif c.args["n"] > len(asks[0].args["keys"].split()):
                mod.errors.append((c.line, "picked %s %d: die Frage hat nur %d Antworten"
                                   % (tgt, c.args["n"], len(asks[0].args["keys"].split()))))
        if not st.elements and not st.opts.get("hidden"):
            # a hidden step without elements marks a place (target of until=, after=, jump): it counts as done, or
            # waits for its after= (docs/ROUTE-FORMAT.md, "When a step is done")
            mod.errors.append((st.line, "Schritt ohne Element"))
        for x in st.elements + st.conds:
            if not x.prov:
                if default is None:
                    mod.errors.append((x.line, "Zeile ohne Herkunft und ohne #src"))
                else:
                    x.prov = dict(default)


def parse_file(path):
    with open(path, encoding="utf-8") as fh:
        return parse(fh.read(), path)


# --- composition file -------------------------------------------------------------------------


class Compose:
    """data/routes/<faction>/COMPOSE: which modules make the route for a race and class.

    #faction Alliance
    #mode speed
    start a-speed-start-elwynn << race=HUMAN
    core a-speed-core-01-1436 a-speed-core-02-1432 ...
    insert after a-speed-core-01-1436 a-speed-class-human-warrior-01 << race=HUMAN class=WARRIOR

    The route of a combination is: the first start module whose filter applies, then for each
    anchor ("start", then every core module in order) the core module and the inserts that
    follow it and apply.
    """

    def __init__(self, path):
        self.path = path
        self.errors = []
        self.faction = None
        self.modes = {}  # mode -> {"starts": [(Filter, key)], "core": [keys], "inserts": [(Filter, after, key)]}

    def route(self, mode, race, cls):
        """Module keys in order for one combination, or None if no start module applies."""
        c = self.modes.get(mode)
        if not c:
            return None
        start = [k for f, k in c["starts"] if f.applies(race, cls)]
        if c["starts"] and not start:
            return None
        out = start[:1]
        for anchor in ["start"] + c["core"]:
            if anchor != "start":
                out.append(anchor)
            for f, after, key in c["inserts"]:
                if after == anchor and f.applies(race, cls):
                    out.append(key)
        return out or None


def parse_compose(text, path="<compose>"):
    comp = Compose(path)
    cur = None
    for no, raw in enumerate(text.splitlines(), 1):
        line = _strip_comment(raw).strip()
        if not line:
            continue
        if line.startswith("#"):
            m = re.fullmatch(r"#(\w+)\s+(.*)", line)
            if not m:
                comp.errors.append((no, "Kopfzeile ohne Wert"))
                continue
            k, v = m.groups()
            if k == "faction":
                comp.faction = v
            elif k == "mode":
                if v not in MODES:
                    comp.errors.append((no, "unbekannter Modus '%s'" % v))
                cur = comp.modes.setdefault(v, {"starts": [], "core": [], "inserts": []})
            else:
                comp.errors.append((no, "unbekannte Kopfzeile #%s" % k))
            continue
        if cur is None:
            comp.errors.append((no, "Zeile vor #mode"))
            continue
        body, _, ftext = line.partition("<<")
        parts = body.split()
        f = Filter(ftext) if ftext.strip() else Filter("")
        comp.errors.extend((no, e) for e in f.errors)
        if parts and parts[0] == "start" and len(parts) == 2:
            cur["starts"].append((f, parts[1]))
        elif parts and parts[0] == "core" and len(parts) >= 2 and not ftext.strip():
            cur["core"].extend(parts[1:])
        elif parts and parts[0] == "insert" and len(parts) == 4 and parts[1] == "after":
            cur["inserts"].append((f, parts[2], parts[3]))
        else:
            comp.errors.append((no, "unbekannte Zeile '%s'" % line))
    return comp
