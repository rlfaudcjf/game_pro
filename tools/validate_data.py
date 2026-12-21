#!/usr/bin/env python3
"""Validate game data JSON files in data/.

Checks that every file parses, ids are unique, and cross-references
(promotion sources, fusion materials, joint-skill pairs) point to real
mercenary ids. Run from the repository root:

    python3 tools/validate_data.py
"""
import json
import sys
from pathlib import Path

DATA = Path(__file__).resolve().parent.parent / "data"
RINGS = {"inner", "outer", "any"}
errors = []


def load(name):
    path = DATA / f"{name}.json"
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as e:
        errors.append(f"{path.name}: {e}")
        return None


def check_unique(label, items):
    seen = set()
    for item in items:
        i = item.get("id")
        if not i:
            errors.append(f"{label}: entry without id: {item}")
        elif i in seen:
            errors.append(f"{label}: duplicate id '{i}'")
        seen.add(i)
    return seen


config = load("config")
mercs = load("mercenaries")
fusions = load("fusions")
enemies = load("enemies")

if mercs:
    merc_ids = check_unique("mercenaries", mercs["mercenaries"])
    for m in mercs["mercenaries"]:
        if m.get("ring") not in RINGS:
            errors.append(f"mercenary '{m['id']}': bad ring '{m.get('ring')}'")
        levels = [r["level"] for r in m.get("levels", [])]
        if levels != list(range(1, len(levels) + 1)):
            errors.append(f"mercenary '{m['id']}': levels must be 1..N in order, got {levels}")
    all_promos = mercs["promotions"] + mercs["hidden_promotions"]
    check_unique("promotions", all_promos)
    for p in all_promos:
        if p["from"] not in merc_ids:
            errors.append(f"promotion '{p['id']}': unknown source '{p['from']}'")
    for mid in merc_ids:
        branches = sorted(p["branch"] for p in mercs["promotions"] if p["from"] == mid)
        if branches != ["A", "B"]:
            errors.append(f"mercenary '{mid}': needs promotion branches A and B, got {branches}")
else:
    merc_ids = set()

if fusions and merc_ids:
    all_fusions = fusions["fusions"] + fusions["hidden_fusions"]
    check_unique("fusions", all_fusions)
    recipes = {}
    for f in all_fusions:
        mats = f.get("materials", [])
        if len(mats) != 2 or any(x not in merc_ids for x in mats):
            errors.append(f"fusion '{f['id']}': bad materials {mats}")
        if f.get("ring") not in RINGS:
            errors.append(f"fusion '{f['id']}': bad ring '{f.get('ring')}'")
        key = tuple(sorted(mats))
        if key in recipes:
            errors.append(f"fusion '{f['id']}': same materials as '{recipes[key]}'")
        recipes[key] = f["id"]
    check_unique("joint_skills", fusions["joint_skills"])
    for j in fusions["joint_skills"]:
        pair = j.get("pair", [])
        if len(pair) != 2 or any(x not in merc_ids for x in pair):
            errors.append(f"joint skill '{j['id']}': bad pair {pair}")

if enemies:
    check_unique("enemies", enemies["enemies"])
    check_unique("bosses", enemies["bosses"])
    rounds = config["round"]["count"] if config else 5
    for key in ("hp_mult", "damage_mult"):
        if len(enemies["round_scaling"][key]) != rounds:
            errors.append(f"round_scaling.{key}: expected {rounds} values")
    boss_rounds = sorted(b["round"] for b in enemies["bosses"])
    if boss_rounds != list(range(1, rounds + 1)):
        errors.append(f"bosses: need one boss per round 1..{rounds}, got {boss_rounds}")

if errors:
    print("데이터 검사 실패:")
    for e in errors:
        print(" -", e)
    sys.exit(1)
print("데이터 검사 통과: config, mercenaries, fusions, enemies")
