# SPDX-License-Identifier: GPL-3.0-or-later
"""Blizzard's client tables of WoW Forever -> data/sources/client/.

QuestXP: the XP of a quest per quest level (ID) and XP class (Difficulty_0 to Difficulty_9), the table the
client computes quest XP from (quest cache: rewards.xpDifficulty and xpMultiplier, EG Link). Read as the CSV of
a client build, as wago.tools exports it (https://wago.tools/db2/QuestXP/csv?build=<build>).
"""

import csv
import json
import os

COLUMNS = ["Difficulty_%d" % i for i in range(10)]


def run(questxp_csv, out_dir, build):
    with open(questxp_csv, encoding="utf-8") as f:
        rows = list(csv.DictReader(f))
    if not rows or any(c not in rows[0] for c in ["ID"] + COLUMNS):
        raise SystemExit("client: %s is not the QuestXP table (ID, Difficulty_0..9)" % questxp_csv)
    os.makedirs(out_dir, exist_ok=True)
    out = [{"level": int(r["ID"]), "xp": [int(r[c]) for c in COLUMNS]} for r in rows]
    out.sort(key=lambda r: r["level"])
    with open(os.path.join(out_dir, "questxp.jsonl"), "w", encoding="utf-8") as f:
        for r in out:
            f.write(json.dumps(r, separators=(",", ":")) + "\n")
    meta = {
        "source": "World of Warcraft: Forever client table QuestXP (Blizzard Entertainment)",
        "product": "wowf",
        "build": build,
        "read": "https://wago.tools/db2/QuestXP/csv?build=%s" % build,
    }
    with open(os.path.join(out_dir, "SOURCE.json"), "w", encoding="utf-8") as f:
        json.dump(meta, f, indent=1, ensure_ascii=False)
        f.write("\n")
    return {"levels": len(out), "build": build}
