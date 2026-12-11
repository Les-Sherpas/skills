#!/usr/bin/env python3
"""models.py — the model and reasoning effort every sub-agent of process-slack-requests runs on.

Reads config.local.yaml next to the skill when it exists, else config.yaml, and prints one row per
dispatch slot: the slot, its tier, the model and the effort to pass. Run it before every dispatch;
the table is never written down or remembered between calls.

Usage:
  models.py              the whole table
  models.py <slot>       one slot, e.g. `investigator` or `implementer:medium-small`

Exit codes: 0 ok, 2 unknown slot, 3 config missing or malformed.
"""
import sys
from pathlib import Path

SKILL = Path(__file__).resolve().parent.parent
TIERS = ("strongest", "strong", "fast", "cheapest")

# Which tier each slot runs on. Implementer slots are `implementer:<difficulty>-<size>` (Step 5).
SLOTS = {
    "investigator": "fast",
    "evaluator": "strong",
    "splitter": "strongest",
    "implementer:difficult-small": "strongest",
    "implementer:medium-large": "strongest",
    "implementer:medium-small": "strong",
    "implementer:easy-large": "strong",
    "implementer:easy-small": "cheapest",
}


def fail(message):
    print(message, file=sys.stderr)
    sys.exit(3)


def parse(path):
    """The two-level `tiers:` mapping of config.yaml; plain scalars only."""
    tiers, current = {}, None
    for number, raw in enumerate(path.read_text().splitlines(), 1):
        line = raw.split(" #")[0].rstrip() if not raw.lstrip().startswith("#") else ""
        if not line.strip():
            continue
        indent = len(line) - len(line.lstrip())
        key, sep, value = line.strip().partition(":")
        value = value.strip().strip("'\"")
        if not sep:
            fail(f"{path}:{number}: expected `key: value`")
        if indent == 0:
            if key != "tiers" or value:
                fail(f"{path}:{number}: only a top-level `tiers:` mapping is allowed")
        elif indent == 2:
            if value:
                fail(f"{path}:{number}: tier `{key}` needs `model` and `effort` under it")
            current = tiers.setdefault(key, {})
        elif indent == 4 and current is not None and value:
            current[key] = value
        else:
            fail(f"{path}:{number}: unexpected line")
    return tiers


def main():
    local, shared = SKILL / "config.local.yaml", SKILL / "config.yaml"
    path = local if local.exists() else shared
    if not path.exists():
        fail(f"{path} does not exist")
    tiers = parse(path)
    for tier in TIERS:
        entry = tiers.get(tier) or {}
        missing = [k for k in ("model", "effort") if not entry.get(k)]
        if missing:
            fail(f"{path}: tier `{tier}` lacks {', '.join(missing)}")

    slots = list(SLOTS)
    if len(sys.argv) > 1:
        if sys.argv[1] not in SLOTS:
            print(f"unknown slot `{sys.argv[1]}`; slots: {', '.join(SLOTS)}", file=sys.stderr)
            sys.exit(2)
        slots = [sys.argv[1]]

    print(f"config: {path.name}")
    print("| Slot | Tier | Model | Effort |")
    print("|---|---|---|---|")
    for slot in slots:
        tier = SLOTS[slot]
        print(f"| {slot} | {tier} | {tiers[tier]['model']} | {tiers[tier]['effort']} |")


if __name__ == "__main__":
    main()
