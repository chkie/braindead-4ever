# SPDX-License-Identifier: GPL-3.0-or-later
"""Compiler: data/routes/<faction> -> Braindead4Ever/Routes/Data_<Faction>.lua (docs/ROUTE-FORMAT.md
§Compiled form), the flight network of data/facts -> Braindead4Ever/Routes/Data_Flights.lua
for the flight legs in the exchange (§Flights in the exchange), and the giver and turn-in NPC of
every quest -> Braindead4Ever/Routes/Data_Npcs.lua (§NPCs of the step texts). The output is
deterministic, so CI can rebuild it and compare."""

import filecmp
import json
import os
import tempfile

from . import game, routefmt
from .io import read_jsonl, repo_path

FORMAT = 1
# Whether a `turnin … nowait` keeps its meaning in the compiled data: the turn-in shows and holds the step only while
# its quest is in the log and complete (owner 27.12.2026, TM-1227; RT:Waits). False switches this off in
# one place: every such turn-in then holds its step like any other.
TURNIN_NOWAIT = True
VERB_CODE = {
    "accept": 1,
    "complete": 2,
    "turnin": 3,
    "collect": 4,
    "goto": 5,
    "travel": 6,
    "hs": 7,
    "sethome": 8,
    "fp": 9,
    "train": 10,
    "xp": 11,
    "note": 12,
}
HOW_CODE = {"walk": 1, "fly": 2, "boat": 3, "zeppelin": 4, "airship": 5, "tram": 6, "portal": 7, "hearth": 8}
SRC_BIT = {"polestar": 1, "att": 2, "eglink": 4, "own": 8, "plan": 16, "route": 32}
STATUS_CODE = {"unbestätigt": 0, "bestätigt": 1}


def _lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def _num(x):
    if isinstance(x, float):
        return ("%.1f" % x).rstrip("0").rstrip(".") if x != int(x) else str(int(x))
    return str(x)


def _ids(filt_races, filt_classes):
    parts = []
    if filt_races is not None:
        parts.append("r = { %s }" % ", ".join(str(r) for r in sorted(filt_races)))
    if filt_classes is not None:
        parts.append("c = { %s }" % ", ".join(str(c) for c in sorted(filt_classes)))
    return parts


def _src_mask(src):
    m = 0
    for s in src:
        m |= SRC_BIT[s]
    return m


def _element(el):
    v = el.verb
    a = el.args
    vals = [VERB_CODE[v]]
    if v in ("accept", "complete", "turnin"):
        vals.append(a["q"])
    elif v == "collect":
        vals += [a["item"], a["n"]]
    elif v == "goto":
        vals += [a["map"], a["wx"], a["wy"], a.get("r", 10.0)]
    elif v == "travel":
        vals += [HOW_CODE[a["how"]], a["map"]]
    elif v == "xp":
        vals.append(a["level"])
    elif v == "note":
        vals.append(_lua_str(a["text"]))
    vals += [_src_mask(el.src), STATUS_CODE[el.status]]
    if v == "goto":
        vals.append(int(el.prov.get("roots", 1)))
    out = [_num(x) if not isinstance(x, str) else x for x in vals]
    if el.filter is not None:
        out += _ids(el.filter.races, el.filter.classes)
    return "{ " + ", ".join(out) + " }"


# Compiled form 2 (docs/ROUTE-FORMAT.md §Compiled form 2): new elements continue the codes of format 1.
VERB_CODE2 = dict(VERB_CODE, learn=13, use=14, cast=15, vendor=16, destroy=17, abandon=18, bank=19, equip=20,
                  stable=21, deathskip=22, dialog=23, target=24, kill=25, scan=26, line=27, pin=28, timer=29,
                  hint=30, link=31, area=32, fly=33, skill=34, rep=35, jump=36, choose=37, danger=38,
                  text=39)
COND_CODE = {"level": 5, "zone": 6, "area": 7, "item": 8, "gear": 9, "money": 10, "cooldown": 11, "aura": 12,
             "home": 13, "skill": 14, "rep": 15, "dungeon": 16, "rules": 17, "realm": 18, "play": 19, "phase": 20,
             "spell": 21, "picked": 22, "flight": 23, "worth": 24}
QUEST_COND = {"log": 1, "done": 2, "complete": 3, "open": 4}
OP_CODE = {"<": 1, "<=": 2, "=": 3, ">=": 4, ">": 5}
STAT_CODE = {"dps": 1, "armor": 2, "quality": 3}
STANDING_CODE = {s: i + 1 for i, s in enumerate(routefmt.STANDINGS)}
PLAY_CODE = {"auction": 1, "selffound": 2, "group": 3}


def _filter_ids(f):
    """r/c fields of a filter; with alternatives (format 2) alt = { {r, c}, ... }."""
    if f is None:
        return []
    if f.alts is not None:
        return ["alt = { %s }" % ", ".join("{ %s }" % ", ".join(_ids(a.races, a.classes)) for a in f.alts)]
    return _ids(f.races, f.classes)


def item_goals(records):
    """{quest: set of item IDs} of the item objectives Blizzard's quest cache gives (EG Link quest facts,
    data/sources/eglink/quests.jsonl), for every quest the cache describes (its record has a `type`)."""
    return {r["q"]: {o["id"] for o in r.get("obj") or () if o.get("k") == "item" and "id" in o}
            for r in records if "type" in r}


def _supply(st, el, goals):
    """Whether `collect <item> <n> for=<quest>` of step st only supplies the quest (ammunition, water, a rune, a
    weapon the route ties to a quest near it) and is no objective of it (rule F9, docs/ROUTE-RUNTIME.md): the item is
    no item objective of the quest at Blizzard; for a quest Blizzard's data does not describe, the step has a
    merchant part. Nothing is marked without goals."""
    if goals is None or el.verb != "collect" or "q" not in el.args:
        return False
    items = goals.get(el.args["q"])
    if items is None:
        return any(e.verb == "vendor" for e in st.elements)
    return el.args["item"] not in items


def _element2(el, supply=False):
    """An element of a format 2 module: { code, arguments..., sources, status [, roots] } plus named fields;
    supply: the collect for a quest is no objective of it (_supply)."""
    v, a = el.verb, el.args
    vals, named = [VERB_CODE2[v]], []
    if v in ("accept", "turnin") and "qs" in a:
        vals.append(a["qs"][0])
        named.append("any = { %s }" % ", ".join(str(q) for q in a["qs"]))
    elif v in ("accept", "complete", "turnin", "abandon"):
        vals.append(a["q"])
    elif v == "collect":
        vals += [a["item"], a["n"]]
    elif v == "goto":
        if "px" in a:
            vals += [a["map"], a["px"], a["py"], a.get("r", 10.0)]
            named.append("pct = true")
        else:
            vals += [a["map"], a["wx"], a["wy"], a.get("r", 10.0)]
    elif v == "travel":
        vals += [HOW_CODE[a["how"]] if "how" in a else 0, a["map"]]
    elif v == "xp":
        vals.append(a["level"])
    elif v == "note":
        vals.append(_lua_str(a["text"]))
    elif v in ("learn", "cast"):
        vals.append(a["spell"])
    elif v in ("use", "destroy"):
        vals.append(a["item"])
    elif v == "vendor":
        vals.append(a.get("npc", 0))
    elif v == "bank":
        vals += [1 if a["dir"] == "take" else 2, "{ %s }" % ", ".join(str(i) for i in a["items"])]
    elif v == "equip":
        vals += [a["item"], a["slot"]]
    elif v == "dialog":
        vals.append(a.get("npc", 0))
    elif v in ("target", "kill", "scan"):
        vals.append(a["npc"])
    elif v == "line":
        vals += [a["map"], "{ %s }" % ", ".join(_num(x) for p in a["points"] for x in p)]
    elif v == "pin":
        if "px" in a:
            vals += [a["map"], a["px"], a["py"]]
            named.append("pct = true")
        else:
            vals += [a["map"], a["wx"], a["wy"]]
    elif v == "timer":
        vals.append(a["secs"])
    elif v in ("hint", "text"):
        vals.append(_lua_str(a["key"]))
    elif v == "link":
        vals.append(_lua_str(a["url"]))
    elif v == "area":
        vals.append(a["area"])
    elif v == "fly":
        vals.append(a["node"])
    elif v == "skill":
        vals += [a["skill"], a["value"]]
    elif v == "rep":
        vals += [a["faction"], STANDING_CODE[a["standing"]]]
    elif v == "jump":
        vals.append(_lua_str(a["to"]))
    elif v == "danger":
        vals.append(a["level"])
    elif v == "choose":
        vals.append("{ %s }" % ", ".join(_lua_str(k) for k in a["keys"].split()))
    vals += [_src_mask(el.src), STATUS_CODE[el.status]]
    if v == "goto":
        vals.append(int(el.prov.get("roots", 1)))
    if v == "complete" and "obj" in a:
        named.append("obj = %d" % a["obj"])
    if v == "accept" and a.get("manual"):
        named.append("manual = true")
    if v == "turnin":
        if "reward" in a:
            named.append("reward = %d" % a["reward"])
        if a.get("nowait") and TURNIN_NOWAIT:
            named.append("nowait = true")
    if v == "collect" and "q" in a:
        named.append("quest = %d" % a["q"])
        if "obj" in a:
            named.append("obj = %d" % a["obj"])
        if supply:
            named.append("supply = true")
    if v == "goto" and a.get("via"):
        named.append("via = true")
    if v == "fp" and "node" in a:
        named.append("node = %d" % a["node"])
    if v == "sethome" and "area" in a:
        named.append("area = %d" % a["area"])
    if v == "xp" and "pts" in a:
        named.append("pts = %d" % a["pts"])
    if v == "use" and "q" in a:
        named.append("quest = %d" % a["q"])
    if v == "dialog":
        if "choices" in a:
            named.append("choices = { %s }" % ", ".join(str(c) for c in a["choices"]))
        if "option" in a:
            named.append("option = %d" % a["option"])
    if v == "area" and a.get("inside"):
        named.append("inside = true")
    if v == "text":
        if "quests" in a:
            named.append("quests = { %s }" % ", ".join(str(q) for q in a["quests"]))
        if a.get("flytime"):
            named.append("flytime = true")
    out = [_num(x) if not isinstance(x, str) else x for x in vals] + named + _filter_ids(el.filter)
    return "{ " + ", ".join(out) + " }"


def _cond2(c):
    """A condition: { kind, arguments... } with neg/all and its own filter."""
    a, k = c.args, c.kind
    if k == "quest":
        vals = [QUEST_COND[a["what"]], "{ %s }" % ", ".join(str(q) for q in a["qs"])]
    else:
        vals = [COND_CODE[k]]
        if k in ("level", "money", "worth"):
            vals += [OP_CODE[a["op"]], a["n"]]
            if a.get("pts"):  # "level >7+3960": level 7 and 3960 points into it
                vals.append(a["pts"])
        elif k in ("zone", "area", "aura", "home", "dungeon", "spell", "flight"):
            vals.append(a["id"])
            if k == "dungeon" and a.get("part"):  # "dungeon 1583.2": the second dungeon of area 1583
                vals.append(a["part"])
        elif k in ("item", "skill"):
            vals += [a["id"], OP_CODE[a["op"]], a["n"]]
        elif k == "gear":
            vals += [a["slot"], STAT_CODE[a["stat"]], OP_CODE[a["op"]], a["value"]]
        elif k == "cooldown":
            vals += [1 if a["what"] == "item" else 2, a["id"], OP_CODE[a["op"]], a["n"]]
        elif k == "rep":
            vals += [a["id"], OP_CODE[a["op"]], STANDING_CODE[a["standing"]]]
        elif k == "play":
            vals.append(PLAY_CODE[a["what"]])
        elif k == "phase":
            vals += [a["n"], a.get("m", a["n"])]
        elif k == "picked":
            vals += [_lua_str(a["step"]), a["n"]]
    out = [_num(x) if not isinstance(x, str) else x for x in vals]
    if c.neg:
        out.append("neg = true")
    if a.get("all"):
        out.append("all = true")
    out += _filter_ids(c.filter)
    return "{ " + ", ".join(out) + " }"


def _step2(st, goals=None):
    head = ["id = %s" % _lua_str(st.id)]
    if st.lv is not None:
        head.append("lv = %d" % st.lv)
    o = st.opts
    for flag, field in (("opt", "opt"), ("loop", "loop"), ("pin", "pin"), ("hidden", "hide"), ("nocheck", "nocheck"), ("solo", "solo")):
        if o.get(flag):
            head.append("%s = true" % field)
    if "until" in o:
        head.append("till = %s" % _lua_str({"next": "", "end": "*"}.get(o["until"], o["until"])))
    if "after" in o:
        head.append("after = %s" % _lua_str(o["after"]))
    if "group" in o:
        head.append("group = %d" % o["group"])
    if "pair" in o:
        head.append("pair = %s" % _lua_str(o["pair"]))
    head += _filter_ids(st.filter)
    if st.ret:
        head.append("ret = %s" % _lua_str(st.ret))
    if st.conds:
        head.append("when = { %s }" % ", ".join(_cond2(c) for c in st.conds))
    return "\t\t\t\t{ %s, %s }," % (", ".join(head), ", ".join(_element2(el, _supply(st, el, goals)) for el in st.elements))


def _texts(table):
    """texts = { deDE = { [key] = "…" }, enUS = { … } } of the keys the modules name."""
    lines = ["\ttexts = {"]
    for loc in ("deDE", "enUS"):
        lines.append("\t\t%s = {" % loc)
        for key in sorted(table):
            if loc in table[key]:
                lines.append("\t\t\t[%s] = %s," % (_lua_str(key), _lua_str(table[key][loc])))
        lines.append("\t\t},")
    lines.append("\t},")
    return lines


def _ready(m, facts):
    """ME-1106: the level from which the game offers the first quest a class insert accepts (its
    minimum level, else its quest level); the runtime gives the level hint from then on. None when
    the insert accepts nothing the facts know."""
    for st in m.steps:
        for el in st.elements:
            if el.verb == "accept":
                rec = facts.get(el.args["q"]) or {}
                v = (rec.get("min") or {}).get("v") or (rec.get("level") or {}).get("v")
                return int(v) if v else None
    return None


def _module(m, facts=None, goals=None):
    lv = m.levels()
    lines = ["\t\t[%s] = {" % _lua_str(m.key)]
    lines.append(
        "\t\t\tkind = %s, mode = %s, levels = { %d, %d }, label = %s, version = %s,"
        % (_lua_str(m.kind), _lua_str(m.mode), lv[0], lv[1], _lua_str(m.header["label"]), m.header["version"])
    )
    ready = _ready(m, facts or {}) if m.kind == "class" else None
    if ready:
        lines.append("\t\t\tready = %d," % ready)
    if m.filter is not None:
        lines.append("\t\t\t" + ", ".join(_ids(m.filter.races, m.filter.classes)) + ",")
    for kind, ids in sorted((m.optional() or {}).items()):
        lines.append("\t\t\toptional = { %s = { %s } }," % (kind, ", ".join(str(q) for q in ids)))
    lines.append("\t\t\tsteps = {")
    if m.format == 2:
        lines += [_step2(st, goals) for st in m.steps]
        lines.append("\t\t\t},")
        lines.append("\t\t},")
        return lines
    for st in m.steps:
        head = ["id = %s" % _lua_str(st.id)]
        if st.lv is not None:
            head.append("lv = %d" % st.lv)
        if st.filter is not None:
            head += _ids(st.filter.races, st.filter.classes)
        if st.ret:
            head.append("ret = %s" % _lua_str(st.ret))
        els = [_element(el) for el in st.elements]
        lines.append("\t\t\t\t{ %s, %s }," % (", ".join(head), ", ".join(els)))
    lines.append("\t\t\t},")
    lines.append("\t\t},")
    return lines


def _compose(comp):
    lines = ["\tcompose = {"]
    for mode in routefmt.MODES:
        c = comp.modes.get(mode)
        if not c:
            continue
        lines.append("\t\t%s = {" % mode)
        lines.append("\t\t\tstarts = {")
        for f, key in c["starts"]:
            lines.append("\t\t\t\t{ key = %s, %s }," % (_lua_str(key), ", ".join(_ids(f.races, f.classes)) or "r = nil"))
        lines.append("\t\t\t},")
        lines.append("\t\t\tcore = { %s }," % ", ".join(_lua_str(k) for k in c["core"]))
        lines.append("\t\t\tinserts = {")
        for f, after, key in c["inserts"]:
            ids = _ids(f.races, f.classes)
            lines.append("\t\t\t\t{ after = %s, key = %s%s }," % (_lua_str(after), _lua_str(key), ", " + ", ".join(ids) if ids else ""))
        lines.append("\t\t\t},")
        lines.append("\t\t},")
    lines.append("\t},")
    return lines


def _quest_ids(fmods):
    ids = set()
    for m in fmods:
        for st in m.steps:
            for el in st.elements:
                if el.verb in ("accept", "complete", "turnin"):
                    ids.update([el.args["q"]] if "q" in el.args else el.args["qs"])
    return ids


def _quests(fmods, facts, chains=None):
    """Quest facts the addon needs at runtime (docs/ROUTE-FORMAT.md §Compiled form, quests):
    level, XP and prerequisite groups of every quest the faction's modules name. chains: prerequisite
    groups from the game's follow-up chains (data/facts/chains.jsonl) {quest: [[id, ...], ...]}, added
    after the groups of the quest's facts."""
    lines = ["\tquests = {"]
    for q in sorted(_quest_ids(fmods)):
        rec = facts.get(q, {})
        level = (rec.get("level") or {}).get("v") or 0
        xp = (rec.get("xp") or {}).get("v") or 0
        groups = [sorted(g) for g in (rec.get("pre") or {}).get("v") or [] if g]
        for g in (chains or {}).get(q, ()):
            if g and sorted(g) not in groups:
                groups.append(sorted(g))
        vals = [str(level), str(xp)]
        if groups:
            vals.append("{ %s }" % ", ".join("{ %s }" % ", ".join(str(x) for x in g) for g in groups))
        lines.append("\t\t[%d] = { %s }," % (q, ", ".join(vals)))
    lines.append("\t},")
    return lines


def _unsure(fmods, facts, extra_ids=()):
    """Quest IDs whose prerequisites are not secured (unknown or conflicting): the runtime marks
    their chain as incomplete until our own observations confirm it."""
    ids = sorted(q for q in _quest_ids(fmods) | set(extra_ids) if (facts.get(q, {}).get("pre") or {}).get("state", "unknown") != "secured")
    lines = ["\tunsure = {"]
    for i in range(0, len(ids), 12):
        lines.append("\t\t%s," % ", ".join(str(q) for q in ids[i : i + 12]))
    lines.append("\t},")
    return lines


# Dungeon hint (docs/ROUTE-RUNTIME.md §Dungeon hint). Chosen values, not measured: the level band of
# an instance starts DUNGEON_BELOW levels under the median quest level (at least at the instance's
# minimum level) and ends DUNGEON_ABOVE levels over the highest quest level.
DUNGEON_BELOW = 3
DUNGEON_ABOVE = 2
# Forever: "Dungeon quests now reward 50% less extra experience beyond normal quest values"
# (Beta Development Notes #4, brain chapter 14 §4.3). The normal value of a quest level is the
# median full XP of the ordinary quests (Polestar type 0) of that level.
DUNGEON_EXTRA_FACTOR = 0.5


def _normal_xp(facts):
    by_level = {}
    for r in facts.values():
        lv, xp = (r.get("level") or {}).get("v"), (r.get("xp") or {}).get("v")
        if r.get("type") == 0 and lv and xp:
            by_level.setdefault(lv, []).append(xp)
    out = {}
    for lv, xs in by_level.items():
        xs = sorted(xs)
        out[lv] = xs[len(xs) // 2]
    return out


def forever_dungeon_xp(full, level, normal):
    """Full XP of a dungeon quest after the Forever rule: the part above a normal quest of the same
    level is halved. Without a normal value the full XP stays (no invented reduction)."""
    base = normal.get(level)
    if not full or base is None or full <= base:
        return full or 0
    return int(round((base + DUNGEON_EXTRA_FACTOR * (full - base)) / 5.0)) * 5


def _side_ok(r, faction):
    side = (r.get("side") or {}).get("v")
    return side in ("B", faction[0])


def _dungeon_tables(faction, facts, dungeons):
    """dungeons = { [instance] = { area, min, lo, hi, entrance, quests } } and dquests = { [quest] =
    { level, min, xp, uiMap, wx, wy [, pre] [, r] [, c] } } for the faction. Quests without a known
    giver position or started by an item are left out: the hint names givers on the way."""
    normal = _normal_xp(facts)
    dl, ql, used = ["\tdungeons = {"], ["\tdquests = {"], set()
    for d in sorted(dungeons, key=lambda d: d["id"]):
        qs = []
        for q in d["quests"]:
            r = facts.get(q)
            if not r or not _side_ok(r, faction) or r.get("startItem") or not r.get("startPos"):
                continue
            races = (r.get("races") or {}).get("v")
            if races is not None and not set(races) & set(game.races_of(faction)):
                continue
            qs.append(r)
        if not qs:
            continue
        levels = sorted((r.get("level") or {}).get("v") or (r.get("min") or {}).get("v") or 1 for r in qs)
        median = levels[len(levels) // 2]
        lo = max(d.get("min") or 1, median - DUNGEON_BELOW)
        hi = levels[-1] + DUNGEON_ABOVE
        parts = ["area = %d" % d["area"]] if d.get("area") is not None else []
        parts += ["min = %d" % (d.get("min") or 1), "lo = %d" % lo, "hi = %d" % hi]
        if d.get("entrance"):
            e = d["entrance"]
            parts.append("entrance = { %d, %s, %s }" % (e[0], _num(e[1]), _num(e[2])))
        parts.append("quests = { %s }" % ", ".join(str(r["q"]) for r in qs))
        dl.append("\t\t[%d] = { %s }," % (d["id"], ", ".join(parts)))
        for r in qs:
            if r["q"] in used:
                continue
            used.add(r["q"])
            lv = (r.get("level") or {}).get("v") or 0
            mn = (r.get("min") or {}).get("v") or lv or 1
            xp = forever_dungeon_xp((r.get("xp") or {}).get("v") or 0, lv, normal)
            m, w, n = r["startPos"]["v"]
            vals = [str(lv), str(mn), str(xp), str(m), _num(w), _num(n)]
            groups = [sorted(g) for g in (r.get("pre") or {}).get("v") or [] if g]
            if groups:
                vals.append("pre = { %s }" % ", ".join("{ %s }" % ", ".join(str(x) for x in g) for g in groups))
            races = (r.get("races") or {}).get("v")
            if races is not None and not set(game.races_of(faction)) <= set(races):
                vals.append("r = { %s }" % ", ".join(str(x) for x in sorted(set(races) & set(game.races_of(faction)))))
            classes = (r.get("classes") or {}).get("v")
            if classes is not None:
                vals.append("c = { %s }" % ", ".join(str(x) for x in sorted(classes)))
            ql.append("\t\t[%d] = { %s }," % (r["q"], ", ".join(vals)))
    dl.append("\t},")
    ql.append("\t},")
    return dl, ql, used


FIND_CODE = {"quest": 1, "treasure": 2, "book": 3, "rare": 4, "flightpath": 5, "place": 6}


def _finds(faction, finds):
    """Discovery catalog: { type, id, uiMap, x1, y1, x2, y2, ... } with x, y in hundredths of a percent;
    only the points on the first point's map."""
    lines = ["\tfinds = {"]
    for f in sorted(finds, key=lambda f: f["key"]):
        if f.get("side") not in (None, faction[0]):
            continue
        m = f["pos"][0][0]
        pts = [p for p in f["pos"] if p[0] == m]
        vals = [str(FIND_CODE[f["type"]]), str(f["id"]), str(m)] + ["%d, %d" % (p[1], p[2]) for p in pts]
        lines.append("\t\t{ %s }," % ", ".join(vals))
    lines.append("\t},")
    return lines


def _times(times):
    """Measured module times: { [module] = { runs, median seconds } } (own data, docs/ROUTE-RUNTIME.md)."""
    lines = ["\ttimes = {"]
    for t in sorted(times, key=lambda t: t["module"]):
        lines.append("\t\t[%s] = { %d, %d }," % (_lua_str(t["module"]), t["runs"], t["seconds"]))
    lines.append("\t},")
    return lines


def _classic(facts):
    """Quest IDs the facts know as Classic quests (not new in Forever). The explorer logic counts an
    accepted quest as a discovery only when it is neither one of these nor a route or dungeon quest."""
    ids = sorted(q for q, r in facts.items() if not r.get("new"))
    lines = ["\tclassic = {"]
    for i in range(0, len(ids), 16):
        lines.append("\t\t%s," % ", ".join(str(q) for q in ids[i : i + 16]))
    lines.append("\t},")
    return lines


def _maps(fmods, dquest_maps, frames):
    """Continent (instance) of every uiMap the faction's goto points and dungeon quest givers use:
    { [uiMap] = instance }. The dungeon hint measures distances in world yards, which only compare on
    the same continent (brain chapter 07 §2)."""
    ui = set(dquest_maps)
    for m in fmods:
        for st in m.steps:
            for el in st.elements:
                if el.verb == "goto" and "px" not in el.args:
                    ui.add(el.args["map"])
    lines = ["\tmaps = {"]
    pairs = ["[%d] = %d" % (u, frames[u]) for u in sorted(ui) if frames.get(u) is not None]
    for i in range(0, len(pairs), 8):
        lines.append("\t\t%s," % ", ".join(pairs[i : i + 8]))
    lines.append("\t},")
    return lines


def compile_faction(faction, mods, comp, facts=None, extra=None):
    """extra: dungeons, finds, times, chains, frames, (format 2) texts {key: {locale: text}} of the faction and goals
    (item_goals: the item objectives of Blizzard's quest data, which mark collect elements that only supply a quest)."""
    fmods = sorted((m for m in mods.values() if m.faction == faction), key=lambda m: m.key)
    fmt = 2 if any(m.format == 2 for m in fmods) else FORMAT
    sources = sorted({m.header.get("sources", "") for m in fmods})
    out = [
        "-- SPDX-License-Identifier: GPL-3.0-only",
        "-- Generated by tools/routekit (compile) from data/routes/%s. Do not edit; change the route" % faction.lower(),
        "-- files and run: python3 -m tools.routekit compile. Layout: docs/ROUTE-FORMAT.md.",
        "-- Data from Polestar forever-db (GPL-3.0-only), from Efficient Games' EG Link output (CC BY 4.0,",
        "-- changed: reduced to quest facts) and from All The Things (MIT). Credits and licences: NOTICE.",
        "-- Every value has the status \"unbestätigt\" until our own measurements confirm it.",
        "local _, ns = ...",
        "ns.RouteData = ns.RouteData or {}",
        "-- A function, so the tables are only built for the faction that is played.",
        "ns.RouteData.%s = function()" % faction,
        "\treturn {",
        "\tformat = %d," % fmt,
        "\tfaction = %s," % _lua_str(faction),
        "\tsources = %s," % _lua_str(" | ".join(sources)),
        "\tmodules = {",
    ]
    for m in fmods:
        out += _module(m, facts, (extra or {}).get("goals"))
    out.append("\t},")
    out += _compose(comp)
    chains = {r["q"]: r["pre"] for r in (extra or {}).get("chains") or []}
    out += _quests(fmods, facts or {}, chains)
    extra = extra or {}
    if fmt == 2:
        keys = {el.args["key"] for m in fmods for st in m.steps for el in st.elements if el.verb in ("hint", "text")}
        keys |= {k for m in fmods for st in m.steps for el in st.elements if el.verb == "choose"
                 for k in el.args["keys"].split()}
        table = (extra.get("texts") or {})
        missing = sorted(k for k in keys if k not in table)
        if missing:
            raise ValueError("Texte fehlen in der Texttabelle: %s" % ", ".join(missing[:10]))
        out += _texts({k: table[k] for k in keys})
    dl, ql, dq = _dungeon_tables(faction, facts or {}, extra.get("dungeons", []))
    out += _unsure(fmods, facts or {}, dq)
    out += dl + ql
    out += _finds(faction, extra.get("finds", []))
    out += _times([t for t in extra.get("times", []) if t["module"].startswith(faction[0].lower() + "-")])
    out += _classic(facts or {})
    dmaps = [(facts or {})[q]["startPos"]["v"][0] for q in dq]
    out += _maps(fmods, dmaps, extra.get("frames", {}))
    out += ["\t}", "end", ""]
    return "\n".join(out)


def compile_flights(nodes, edges, model, frames, trips=()):
    """Flight facts for the flight time of a flight step (Routes/FlightTime.lua): { secondsPerYard,
    nodes = { [node] = { instance, west, north } (yards, {} without a position) }, legs = { ["from>to"]
    = seconds of one flight without a stop, measured or model value, 0 without a value }, trips = {
    ["from>stop>...>to"] = measured seconds of the whole trip } }. Both factions."""
    out = [
        "-- SPDX-License-Identifier: GPL-3.0-only",
        "-- Generated by tools/routekit (compile) from data/facts/flightnodes.jsonl, flightedges.jsonl and",
        "-- FACTS.json. Do not edit; run: python3 -m tools.routekit merge, then compile. Layout and use:",
        "-- docs/ROUTE-FORMAT.md §Service NPCs and flights. Data from Polestar forever-db (GPL-3.0-only), from",
        "-- Efficient Games' EG Link output (CC BY 4.0, changed: reduced to flight points and flown legs) and",
        "-- from All The Things (MIT). Credits and licences: NOTICE.",
        "local _, ns = ...",
        "ns.FlightFacts = {",
    ]
    per_yard = (model or {}).get("secondsPerYard")
    out.append("\tsecondsPerYard = %s," % (repr(float(per_yard)) if per_yard else "nil"))
    out.append("\tnodes = {")
    for r in sorted(nodes, key=lambda r: r["node"]):
        pos = (r.get("pos") or {}).get("v")
        inst = frames.get(pos[0]) if pos else None
        if pos and inst is not None:
            out.append("\t\t[%d] = { %d, %d, %d }," % (r["node"], inst, round(pos[1]), round(pos[2])))
        else:
            out.append("\t\t[%d] = {}," % r["node"])
    out.append("\t},")
    out.append("\tlegs = {")
    for e in sorted(edges, key=lambda e: (e["from"], e["to"])):
        secs = (e.get("seconds") or {}).get("v")
        out.append('\t\t["%d>%d"] = %d,' % (e["from"], e["to"], round(secs) if secs else 0))
    out.append("\t},")
    out.append("\ttrips = {")
    for t in sorted(trips, key=lambda t: t["path"]):
        out.append('\t\t["%s"] = %d,' % (t["key"], round(t["seconds"]["v"])))
    out.append("\t},")
    out += ["}", ""]
    return "\n".join(out)


def _single_npc(field):
    """The NPC of a giver or turn-in fact, (id, sources), when the sources name exactly one NPC and
    nothing else (no item, no object): with two givers the step could name the wrong one, so it stays
    without a name. (0, 0) otherwise."""
    v = (field or {}).get("v") or []
    if len(v) == 1 and v[0].get("k") == "npc" and isinstance(v[0].get("id"), int):
        return v[0]["id"], _src_mask(field.get("src") or [])
    return 0, 0


def compile_npcs(facts):
    """Quest giver and turn-in NPC per quest for the step texts (M4, docs/ROUTE-FORMAT.md §NPCs of the
    step texts): ns.NpcFacts.<Faction> = function() return { [quest] = { giver, sources, turn-in,
    sources, status } } end. NPC IDs only: the names come from the client in the player's language,
    never from this file. Every quest of the facts the faction can take (side of the faction, both
    sides or none known), not only the route's quests, so a new route needs no new compile of this
    table."""
    out = [
        "-- SPDX-License-Identifier: GPL-3.0-only",
        "-- Generated by tools/routekit (compile) from data/facts/quests.jsonl. Do not edit; run: python3 -m",
        "-- tools.routekit merge, then compile. Layout and use: docs/ROUTE-FORMAT.md §NPCs of the step texts.",
        "-- NPC IDs only, no names. Data from Polestar forever-db (GPL-3.0-only), from Efficient Games' EG Link",
        "-- output (CC BY 4.0, changed: reduced to giver and turn-in NPC IDs) and from All The Things (MIT).",
        "-- Credits and licences: NOTICE.",
        "local _, ns = ...",
        "ns.NpcFacts = ns.NpcFacts or {}",
    ]
    letters = {game.ALLIANCE: "A", game.HORDE: "H"}
    for faction in (game.ALLIANCE, game.HORDE):
        out.append("-- A function, so the table is only built for the faction that is played.")
        out.append("ns.NpcFacts.%s = function()" % faction)
        out.append("\treturn {")
        for q in sorted(facts):
            r = facts[q]
            side = (r.get("side") or {}).get("v")
            if side not in (letters[faction], "B", None):
                continue
            giver, gsrc = _single_npc(r.get("start"))
            turnin, tsrc = _single_npc(r.get("end"))
            if not giver and not turnin:
                continue
            status = STATUS_CODE[r.get("status", "unbestätigt")]
            out.append("\t\t[%d] = { %d, %d, %d, %d, %d }," % (q, giver, gsrc, turnin, tsrc, status))
        out.append("\t}")
        out.append("end")
    out.append("")
    return "\n".join(out)


def _write(target_dir):
    from . import lint

    mods, comps = lint.load_routes()
    facts = {r["q"]: r for r in read_jsonl(repo_path("data", "facts", "quests.jsonl"))}
    extra = {}
    for name in ("dungeons", "finds", "times", "chains"):
        path = repo_path("data", "facts", name + ".jsonl")
        extra[name] = read_jsonl(path) if os.path.exists(path) else []
    frames = repo_path("data", "sources", "polestar", "ui_map.jsonl")
    extra["frames"] = {r["ui_map"]: r["map"] for r in read_jsonl(frames)} if os.path.exists(frames) else {}
    extra["goals"] = item_goals(read_jsonl(repo_path("data", "sources", "eglink", "quests.jsonl")))
    texts, _ = lint.load_texts()
    written = []
    for faction in (game.ALLIANCE, game.HORDE):
        comp = next(c for c in comps if c.faction == faction)
        path = os.path.join(target_dir, "Data_%s.lua" % faction)
        with open(path, "w", encoding="utf-8", newline="\n") as fh:
            fh.write(compile_faction(faction, mods, comp, facts, dict(extra, texts=texts.get(faction, {}))))
        written.append(path)
    nodes = read_jsonl(repo_path("data", "facts", "flightnodes.jsonl"))
    edges = read_jsonl(repo_path("data", "facts", "flightedges.jsonl"))
    with open(repo_path("data", "facts", "FACTS.json"), encoding="utf-8") as fh:
        model = json.load(fh).get("flightModel")
    path = os.path.join(target_dir, "Data_Flights.lua")
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        trips_path = repo_path("data", "facts", "flighttrips.jsonl")
        trips = read_jsonl(trips_path) if os.path.exists(trips_path) else []
        fh.write(compile_flights(nodes, edges, model, extra["frames"], trips))
    written.append(path)
    path = os.path.join(target_dir, "Data_Npcs.lua")
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(compile_npcs(facts))
    written.append(path)
    return written


def run():
    out = repo_path("Braindead4Ever", "Routes")
    os.makedirs(out, exist_ok=True)
    files = _write(out)
    return {os.path.basename(f): os.path.getsize(f) for f in files}


def check():
    """Compile into a temp dir and compare with the committed files: exit 1 on drift."""
    with tempfile.TemporaryDirectory() as tmp:
        files = _write(tmp)
        bad = []
        for f in files:
            committed = repo_path("Braindead4Ever", "Routes", os.path.basename(f))
            if not os.path.exists(committed) or not filecmp.cmp(f, committed, shallow=False):
                bad.append(os.path.basename(f))
        if bad:
            print("compiled route data out of date: %s (run python3 -m tools.routekit compile)" % ", ".join(bad))
            return 1
    print("compiled route data up to date")
    return 0
