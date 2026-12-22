# SPDX-License-Identifier: GPL-3.0-or-later
"""Merge the per-source facts into data/facts/quests.jsonl.

Rules (DR 20 §5, decided and revisable; documented in docs/ROUTE-FORMAT.md §Facts):
- Blizzard first (PQ-1221, owner 2026-12-21): for every field the value of EG Link (what the game
  sent the client) wins. A field EG Link gives no value for keeps the value of the facts released with
  0.9 (RELEASED), unchanged; a quest that was not released carries Blizzard values and our own
  observations only (quest_record). The rules below describe how the released values came about;
  prereq_state and apply_finding still decide our own observations and game findings.
- Every value names its sources (`src`) and starts with status "unbestätigt".
- Roots: polestar, att and eglink count as separate roots, except that Polestar and EG Link
  agreeing on a new Forever quest (ID >= 70000) count as one root, because Polestar takes
  part of its new-quest data from EG Link (Polestar NOTICE.md).
- Positions agree when they are at most 10 yards apart. On the four maps with a changed
  frame (1412, 1423, 1433, 1453) map-percent coordinates (ATT) are not used.
- Prerequisites are "secured" when at least one root states them and no root states a
  different set, or for a Classic quest (ID < 70000) when no root states any (the Classic
  databases behind Polestar list chains completely). A new quest no root gives a
  prerequisite for has the state "unknown" and stays out of the Speed route.
- Cross-check (data/sources/check/prereq.jsonl, owner 2026-11-05: nothing unchecked): a
  prerequisite group a root states is dropped before the decision when the check refutes it
  (Classic quest, the reference lists no ID of the group); the record keeps it under
  `pre.refuted`. A quest whose stated groups are all refuted counts as having none.
- Game findings (data/sources/check/findings.jsonl): a prerequisite seen in the game is added
  (`src` "finding"); a quest the game did not offer for an unknown reason is held (`held`) and
  stays out of every route.
- Our own observations (data/sources/own/prereq.jsonl, written by `observe` from player
  exports) count as the root "own": confirmed prerequisites like a stated set, a confirmed
  "none" secures a quest that no other root states anything for.
- Dungeons (data/facts/dungeons.jsonl) come from the ATT instance files; their quests are
  the quests ATT lists under the instance plus Polestar dungeon quests (type 81) of the
  instance's area. The discovery catalog (data/facts/finds.jsonl) is ATT's treasures, books,
  rares and flight paths; map-percent coordinates on the four changed maps are left out.
- Service NPCs (class trainers, innkeepers, flight masters) and the flight network
  (data/facts/npcs.jsonl, flightnodes.jsonl, flightedges.jsonl) follow the rules in services.py.
"""

import collections
import copy
import os
import struct

from . import game, geo, services
from .io import read_json, read_jsonl, repo_path, write_json, write_jsonl

AGREE_YARDS = 10.0
MAX_MIN_LEVEL = 60
MAX_LEVEL = 60
# PQ-1221 (owner 2026-12-21): Blizzard first. A value of Polestar or ATT stays only where Blizzard
# (EG Link) gives none for that field and only as the facts released with 0.9 hold it (tag RELEASED).
RELEASED = "v0.9.13"
EXCLUDED_TYPES = {1, 41, 62, 81, 82, 83, 84}  # group, PvP, raid, dungeon and other special types


def released_facts(tag=RELEASED):
    """{quest: record} of data/facts/quests.jsonl as released with `tag` (read from git)."""
    import json
    import subprocess

    out = subprocess.run(
        ["git", "-C", repo_path(), "show", "%s:data/facts/quests.jsonl" % tag], capture_output=True, text=True
    )
    if out.returncode != 0:
        raise SystemExit("merge: released facts %s not readable: %s" % (tag, out.stderr.strip()))
    return {r["q"]: r for r in (json.loads(line) for line in out.stdout.splitlines() if line.strip())}


def _side_of(races):
    fs = {game.faction_of(r) for r in races}
    return "B" if len(fs) == 2 else ("A" if game.ALLIANCE in fs else "H")


def _same(field, v):
    """Sources of a released field that state the value v, without EG Link (it is named first)."""
    return [s for s in field.get("src", []) if s != "eglink"] if isinstance(field, dict) and field.get("v") == v else []


def _client_round(v):
    """Round quest XP as the client does: to 5 up to 100, 10 up to 500, 25 up to 1000, else to 50, half up."""
    step = 5 if v <= 100 else 10 if v <= 500 else 25 if v <= 1000 else 50
    return int((v + step / 2) // step * step)


def _f32(x):
    """The value as the client holds it: a 32-bit float (xpMultiplier 2.1 is 2.0999999...)."""
    return struct.unpack("f", struct.pack("f", x))[0]


def quest_xp(e, table):
    """XP of a quest from Blizzard (PQ-1221): the client table QuestXP at the quest level and XP class times the
    multiplier, rounded as the client does; XP class 0 is no XP. A turn-in that paid less in the newest build that
    measured the quest wins (bonuses of a character only add). None when the quest cache gives no level or XP
    class, or the table has no row for the level."""
    lvl, xpd = e.get("level"), e.get("xpd")
    if not lvl or xpd is None:
        return None
    if xpd == 0:
        v = 0
    elif lvl in table:
        v = _client_round(table[lvl][xpd] * _f32(e.get("xpm", 1.0)))
    else:
        return None
    seen = e.get("xpSeen")
    if seen and seen["v"] < v:
        return {"v": seen["v"], "src": ["eglink"], "basis": "turn-in"}
    return {"v": v, "src": ["client", "eglink"]}


def quest_record(q, e, r0, frames, own=None, refuted=None, finding=None, xp_table=None):
    """Facts of one quest (PQ-1221). e: the EG Link record (what the game sent the client), r0: the record
    as the facts released with 0.9 hold it. Blizzard's value wins in every field it gives; a field it does
    not give keeps the released value unchanged; a quest that was not released carries Blizzard's values
    and our own observations only. None for a quest without a level or above level 60."""
    e = e or {}
    r0 = r0 or {}
    lvl, mn = e.get("level"), e.get("min")
    if not r0 and lvl is None and mn is None:
        return None
    if (lvl is not None and lvl > MAX_LEVEL) or (mn is not None and mn > MAX_MIN_LEVEL):
        return None
    rec = {"q": q, "new": game.is_new_quest(q), "status": "unbestätigt"}

    def keep(name):
        if name in r0:
            rec[name] = copy.deepcopy(r0[name])

    for name, v in (("level", lvl), ("min", mn)):
        if v is not None:
            rec[name] = {"v": v, "src": ["eglink"] + _same(r0.get(name), v)}
        else:
            keep(name)

    # races and side: a race mask that names races states both; "all races" in the quest cache says
    # nothing about the faction (the giver decides it)
    eg_races = game.races_from_mask(e["racesMask"]) if e.get("racesMask") is not None else False
    if eg_races:
        v = sorted(eg_races)
        rec["races"] = {"v": v, "src": ["eglink"] + _same(r0.get("races"), v)}
        side = _side_of(eg_races)
        agree = ["eglink"] + _same(r0.get("side"), side)
        rec["side"] = {"v": side, "src": agree, "roots": _roots(q, agree)}
    else:
        keep("races")
        keep("side")
        if "races" not in rec and eg_races is None:
            rec["races"] = {"v": None, "src": ["eglink"]}
    if "type" in e:
        rec["type"] = e["type"]
    else:
        keep("type")
    for name in ("classes", "repeatable", "breadcrumb", "instance", "startItem", "startDrop"):
        keep(name)
    xp = quest_xp(e, xp_table or {})
    if xp is not None:
        xp["src"] += [s for s in _same(r0.get("xp"), xp["v"]) if s not in xp["src"]]
        rec["xp"] = xp
    else:
        keep("xp")

    # giver, ender: the ones Blizzard was seen at first; a released one Blizzard was not seen at is no
    # contradiction (BQ-1219: a missing entry in one of Blizzard's lists is Blizzard without a value)
    for name in ("start", "end"):
        if e.get(name):
            v = list(e[name])
            src = ["eglink"]
            old = r0.get(name)
            if old:
                if any(x in v for x in old["v"]):
                    src += [s for s in old.get("src", []) if s != "eglink"]
                v += [x for x in old["v"] if x not in v]
            rec[name] = {"v": v, "src": src}
        else:
            keep(name)

    # positions: Blizzard's measured point; the released one's sources agree within AGREE_YARDS
    for name in ("startPos", "endPos"):
        pos = _pick_position(q, _cands(frames, e.get(name), None, None), None, ()) if e.get(name) else None
        old = r0.get(name)
        if pos:
            if old:
                ov = old["v"]
                if frames.instance(ov[0]) == frames.instance(pos["v"][0]) and geo.dist((ov[2], ov[1]), (pos["v"][2], pos["v"][1])) <= AGREE_YARDS:
                    pos["src"] = ["eglink"] + [s for s in old.get("src", []) if s != "eglink"]
                pos["seen"] = ["eglink"] + [s for s in old.get("seen", old.get("src", [])) if s != "eglink"]
                pos["roots"] = _roots(q, pos["src"])
            rec[name] = pos
        else:
            keep(name)

    # objectives: Blizzard's list in its order (the quest log's). A released objective with the same ID
    # keeps its position; released event objectives the quest cache does not list are added; the
    # positions of the other released objectives stay as places (where the creature or object is)
    if e.get("obj"):
        rest = [copy.deepcopy(o) for o in r0.get("obj", [])]
        objs, items = [], []
        for o in e["obj"]:
            entry = {"k": o["k"], "n": o["n"], "src": ["eglink"]}
            for k in ("id", "count"):
                if o.get(k) is not None:
                    entry[k] = o[k]
            prev = next((x for x in rest if o.get("id") is not None and x.get("id") == o["id"]), None)
            if prev:
                rest.remove(prev)
                if prev.get("pos"):
                    entry["pos"] = prev["pos"]
                    entry["src"] += [s for s in prev.get("src", []) if s != "eglink"]
            objs.append(entry)
            if o["k"] == "item" and o.get("id") is not None:
                items.append({"id": o["id"], "count": o.get("count", 1), "src": ["eglink"]})
        objs += [o for o in rest if o["k"] == "event"]
        places = [{k: o[k] for k in ("k", "id", "pos", "src") if k in o} for o in rest if o["k"] != "event" and o.get("pos")]
        rec["obj"] = objs
        if items:
            rec["items"] = items
        if places:
            rec["places"] = places
    else:
        keep("obj")
        keep("items")

    # prerequisites: the released state where it states one, else our own observations
    if r0.get("pre") and r0["pre"].get("state") != "unknown":
        pre = copy.deepcopy(r0["pre"])
    else:
        pre = prereq_state(None, None, own, set(), rec["new"], False, refuted)
    pre, held = apply_finding(pre, finding)
    if held:
        rec["held"] = held
    rec["pre"] = pre

    zone = (rec.get("startPos") or {}).get("v", [None])[0] or r0.get("zone")
    if zone:
        rec["zone"] = zone
    return rec


def _load(src):
    path = repo_path("data", "sources", src, "quests.jsonl")
    return {r["q"]: r for r in read_jsonl(path)} if os.path.exists(path) else {}


def _load_questxp():
    """{quest level: [XP per XP class]} from the client table QuestXP (data/sources/client)."""
    path = repo_path("data", "sources", "client", "questxp.jsonl")
    return {r["level"]: r["xp"] for r in read_jsonl(path)} if os.path.exists(path) else {}


def _load_own():
    """Own observations: {quest: {"pre": [[id], ...], "basis": "observed" | "observed-none", "observers": n}}."""
    path = repo_path("data", "sources", "own", "prereq.jsonl")
    return {r["q"]: r for r in read_jsonl(path)} if os.path.exists(path) else {}


def _load_check():
    """Refuted prerequisite groups per quest and root: {quest: {root: [[id, ...], ...]}}."""
    path = repo_path("data", "sources", "check", "prereq.jsonl")
    if not os.path.exists(path):
        return {}
    return {r["q"]: r.get("refuted", {}) for r in read_jsonl(path)}


def _load_findings():
    """Game findings (data/sources/check/findings.jsonl): {quest: {"add": [[id]], "hold": text, "ref": text}}."""
    path = repo_path("data", "sources", "check", "findings.jsonl")
    if not os.path.exists(path):
        return {}
    return {r["q"]: r for r in read_jsonl(path)}


def apply_finding(pre, f):
    """A finding seen in the game outranks the sources: "add" puts prerequisite groups on top of the
    stated ones, "drop" removes a stated group the game refuted (both secured); "hold" keeps the quest
    out of every route until a later finding clears it."""
    if not f:
        return pre, None
    if f.get("drop"):
        gone = {tuple(sorted(g)) for g in f["drop"]}
        v = [list(g) for g in pre.get("v", []) if tuple(sorted(g)) not in gone]
        if len(v) < len(pre.get("v", [])):
            pre = dict(pre, v=v, state="secured", src=sorted(set(pre.get("src", [])) | {"finding"}), finding=f.get("ref", ""))
    if f.get("add"):
        have = {tuple(sorted(g)) for g in pre.get("v", [])}
        v = [list(g) for g in pre.get("v", [])] + [sorted(g) for g in f["add"] if tuple(sorted(g)) not in have]
        pre = dict(pre, v=v, state="secured", src=sorted(set(pre.get("src", [])) | {"finding"}), finding=f.get("ref", ""))
    held = {"why": f["hold"]} if f.get("hold") else None
    return pre, held


def _sources():
    out = {}
    for src in ("polestar", "att", "eglink", "own", "check"):
        p = repo_path("data", "sources", src, "SOURCE.json")
        if os.path.exists(p):
            out[src] = read_json(p)
    return out


def _roots(q, agreeing):
    s = set(agreeing)
    if game.is_new_quest(q) and {"polestar", "eglink"} <= s and "att" not in s:
        return len(s) - 1
    return len(s)


def _cands(frames, eg_pts, ps_pts, att_pts):
    """{src: [(inst, west, north, uiMap|None)]}"""
    out = {}
    if eg_pts:
        pts = [(frames.instance(m), w, n, m) for m, w, n in eg_pts if frames.instance(m) is not None and m not in game.NOT_ZONES]
        if pts:
            out["eglink"] = pts
    if ps_pts:
        out["polestar"] = [(i, w, n, None) for i, w, n in ps_pts]
    if att_pts:
        out["att"] = [(frames.instance(m), w, n, m) for m, w, n in att_pts]
    return out


def _pick_position(q, cands, resolver, hints):
    """Choose one position: EG Link (measured) before Polestar before ATT. Returns
    {v: [uiMap, west, north], src: agreeing sources, seen: all sources, roots} or None."""
    reps = {}
    for src, pts in cands.items():
        inst = collections.Counter(p[0] for p in pts).most_common(1)[0][0]
        on = [p for p in pts if p[0] == inst]
        m = geo.medoid([(p[2], p[1]) for p in on])
        rep = next(p for p in on if (p[2], p[1]) == m)
        reps[src] = rep
    if not reps:
        return None
    order = [s for s in ("eglink", "polestar", "att") if s in reps]
    chosen = reps[order[0]]
    agreeing = [
        s
        for s in order
        if reps[s][0] == chosen[0] and geo.dist((reps[s][2], reps[s][1]), (chosen[2], chosen[1])) <= AGREE_YARDS
    ]
    ui_map = chosen[3]
    if ui_map is None:
        near = [reps[s][3] for s in order if reps[s][3] and reps[s][0] == chosen[0] and geo.dist((reps[s][2], reps[s][1]), (chosen[2], chosen[1])) <= 50]
        ui_map = near[0] if near else resolver.resolve(chosen[0], chosen[1], chosen[2], hints)
    if ui_map is None:
        return None
    return {"v": [ui_map, chosen[1], chosen[2]], "src": agreeing, "seen": order, "roots": _roots(q, agreeing)}


def _pre_groups(rec, src, breadcrumbs):
    """Normalised prerequisite groups: list of sorted tuples, one ID of a group is enough."""
    pre = rec.get("pre") if rec else None
    if not pre:
        return None
    groups = []
    for q in pre.get("all", []):
        if q not in breadcrumbs:
            groups.append((q,))
    anyq = tuple(sorted(q for q in pre.get("any", []) if q not in breadcrumbs))
    if anyq:
        groups.append(anyq)
    return sorted(set(groups))


def prereq_state(p, a, o, breadcrumbs, is_new, silent, refuted=None):
    """Prerequisite field of one quest from the Polestar record p, the ATT record a and our own
    observation o (data/sources/own/prereq.jsonl). silent: both Polestar and ATT are silent in a
    band where silence counts (see run)."""
    stated = []
    dropped = {}
    for s, r in (("polestar", p), ("att", a)):
        g = _pre_groups(r, s, breadcrumbs)
        bad = {tuple(sorted(x)) for x in (refuted or {}).get(s, [])}
        if g and bad:
            kept = [grp for grp in g if tuple(sorted(grp)) not in bad]
            if len(kept) < len(g):
                dropped[s] = [list(grp) for grp in g if tuple(sorted(grp)) in bad]
            g = kept
        if g is not None and g:
            stated.append((s, g))
    if o and o.get("pre"):
        stated.append(("own", sorted({tuple(sorted(g)) for g in o["pre"]})))
    if stated:
        # The root that states more IDs wins; a root that states a subset of them agrees
        # (ATT often names one of several race-specific variants Polestar lists).
        def ids(groups):
            return {x for grp in groups for x in grp}

        stated.sort(key=lambda sg: -len(ids(sg[1])))
        v = stated[0][1]
        agree = [s for s, g in stated if ids(g) <= ids(v)]
        state = "secured" if len(agree) == len(stated) else "conflict"
        pre = {"v": [list(g) for g in v], "src": agree, "state": state}
        if state == "conflict":
            pre["alt"] = {s: [list(g) for g in grp] for s, grp in stated if s not in agree}
        if dropped:
            pre["refuted"] = dropped
        return pre
    if dropped:
        return {"v": [], "src": sorted(dropped), "state": "secured", "basis": "check-refuted", "refuted": dropped}
    if o and o.get("basis") == "observed-none":
        return {"v": [], "src": ["own"], "state": "secured", "basis": "observed-none"}
    if not is_new and p is not None:
        return {"v": [], "src": ["polestar"], "state": "secured", "basis": "classic-none"}
    if silent:
        return {"v": [], "src": ["polestar", "att"], "state": "secured", "basis": "two-roots-silent"}
    return {"v": [], "src": [], "state": "unknown"}


def run():
    ps, att, eg = _load("polestar"), _load("att"), _load("eglink")
    own = _load_own()
    check = _load_check()
    findings = _load_findings()
    frames = geo.Frames(read_jsonl(repo_path("data", "sources", "polestar", "ui_map.jsonl")))
    sources = _sources()

    released = released_facts()
    xp_table = _load_questxp()
    facts = []
    counts = collections.Counter()
    for q in sorted(set(released) | set(eg)):
        rec = quest_record(q, eg.get(q), released.get(q), frames, own.get(q), check.get(q), findings.get(q), xp_table)
        if rec is None:
            counts["no level"] += 1
            continue
        facts.append(rec)
        counts["kept"] += 1
        if q not in released:
            counts["not released with 0.9 (Blizzard only)"] += 1
        counts["pre " + rec["pre"]["state"]] += 1

    meta = {
        "license": "GPL-3.0-only",
        "note": "Merged from the sources below; contains Polestar forever-db data (GPL-3.0-only), "
        "EG Link data (CC BY 4.0) and All The Things data (MIT). Every value starts as unbestätigt.",
        "sources": {
            s: {k: v for k, v in m.items() if k in ("name", "repository", "commit", "version", "license")}
            for s, m in sources.items()
        },
        "rules": {
            "agreeYards": AGREE_YARDS,
            "maxMinLevel": MAX_MIN_LEVEL,
            "maxLevel": MAX_LEVEL,
            "released": RELEASED,
            "thirdParties": "PQ-1221: Blizzard (EG Link) first; Polestar and ATT values only where Blizzard gives "
            "none for the field and only as the facts released with the tag `released` hold them",
        },
        "counts": dict(counts),
    }
    dungeons = _dungeons(frames, ps, att, set(released))
    finds = _finds(frames)
    times = _times()
    npcs, nodes, edges, model = services.run(frames)
    trips = services.trip_facts()
    meta["counts"]["dungeons"] = len(dungeons)
    meta["counts"]["finds"] = len(finds)
    meta["counts"]["timed modules"] = len(times)
    for role in services.ROLES:
        meta["counts"]["npcs " + role] = sum(1 for r in npcs if r["role"]["v"] == role)
    meta["counts"]["flight points"] = len(nodes)
    meta["counts"]["flight legs"] = len(edges)
    meta["counts"]["flight legs measured"] = sum(1 for e in edges if "src" in e.get("seconds", {}))
    meta["counts"]["flight trips measured"] = len(trips)
    meta["flightModel"] = {
        "basis": "model",
        "rule": "seconds = straight distance between the flight points (yards) x secondsPerYard, the median "
        "over the measured legs; replaced by a measured value as soon as one exists",
        "secondsPerYard": model["secondsPerYard"],
        "measuredLegs": model["legs"],
    }
    meta["rules"]["serviceZones"] = sorted(services.SERVICE_ZONES)
    write_json(repo_path("data", "facts", "FACTS.json"), meta)
    write_jsonl(repo_path("data", "facts", "npcs.jsonl"), npcs, key="id")
    write_jsonl(repo_path("data", "facts", "flightnodes.jsonl"), nodes, key="node")
    write_jsonl(repo_path("data", "facts", "flightedges.jsonl"), edges, key="key")
    write_jsonl(repo_path("data", "facts", "flighttrips.jsonl"), trips, key="key")
    write_jsonl(repo_path("data", "facts", "quests.jsonl"), facts)
    write_jsonl(repo_path("data", "facts", "dungeons.jsonl"), dungeons, key="id")
    write_jsonl(repo_path("data", "facts", "finds.jsonl"), finds, key="key")
    write_jsonl(repo_path("data", "facts", "times.jsonl"), times, key="module")
    counts["dungeons"], counts["finds"] = len(dungeons), len(finds)
    counts["npcs"], counts["flight points"], counts["flight legs"] = len(npcs), len(nodes), len(edges)
    return dict(counts)


# ATT puts placeholder entrances at the map centre when the entrance is not known yet
# (Hall of Thanes, Ruins of Lordaeron: 50.0, 50.0); those are left out.
PLACEHOLDER_PCT = (50.0, 50.0)
DUNGEON_TYPE = 81


def _dungeons(frames, ps, att, kept):
    """Instances with their quests (ATT instance files, Polestar dungeon quests of the area)."""
    path = repo_path("data", "sources", "att", "dungeons.jsonl")
    if not os.path.exists(path):
        return []
    out = []
    for d in read_jsonl(path):
        if d.get("timeline") and _att_removed(d["timeline"]):
            continue
        from_att = {q for q, r in att.items() if r.get("instance") == d["id"]} & kept
        from_ps = set()
        if d.get("area") is not None:
            from_ps = {q for q, r in ps.items() if r.get("area") == d["area"] and r.get("type") == DUNGEON_TYPE} & kept
        quests = from_att | from_ps
        if not quests:
            continue
        rec = {"id": d["id"], "quests": sorted(quests), "src": ["att"] + (["polestar"] if from_ps else [])}
        for k in ("area", "min"):
            if d.get(k) is not None:
                rec[k] = d[k]
        for ui_map, x, y in d.get("entrancePct", []):
            if (x, y) == PLACEHOLDER_PCT or ui_map in game.CHANGED_FRAMES or ui_map in game.NOT_ZONES:
                continue
            w = frames.to_world(ui_map, x, y)
            if w:
                rec["entrance"] = [ui_map, w[2], w[1]]
                rec["entrancePct"] = [ui_map, round(x * 100), round(y * 100)]
                break
        out.append(rec)
    return out


def _att_removed(timeline):
    return bool(timeline) and timeline[-1].split(" ")[0] in ("removed", "deleted")


def _finds(frames):
    """Discovery catalog from ATT: one record per entry, coordinates in hundredths of a percent
    (0-10000, the unit of the data collector and the in-game exchange)."""
    path = repo_path("data", "sources", "att", "finds.jsonl")
    if not os.path.exists(path):
        return []
    out = []
    for f in read_jsonl(path):
        if f.get("removed"):
            continue
        pts = [[m, round(x * 100), round(y * 100)] for m, x, y in f["pct"] if m not in game.CHANGED_FRAMES and m in frames.by_map]
        if not pts:
            continue
        rec = {"key": f["key"], "type": f["type"], "id": f["id"], "pos": pts, "src": ["att"], "status": "unbestätigt"}
        if f.get("races"):
            fs = {game.faction_of(r) for r in f["races"]}
            if len(fs) == 1:
                rec["side"] = "A" if game.ALLIANCE in fs else "H"
        out.append(rec)
    return out


def _times():
    """Module times from our own measured runs (data/sources/own/times.jsonl, written by observe)."""
    path = repo_path("data", "sources", "own", "times.jsonl")
    return read_jsonl(path) if os.path.exists(path) else []
