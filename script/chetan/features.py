#!/usr/bin/env python3
"""Print the cargo feature list for this fork: app's defaults minus the AI denylist.

Usage:  python3 script/chetan/features.py           -> comma-separated list (for cargo)
        python3 script/chetan/features.py --report  -> what's on/off, for humans

Deliberately leaves out `gui` (= voice_input, voice prompts for the AI), which
script/run would normally add. That one actually drops dependencies from the
build (cpal, hound, rubato), unlike the runtime-only features below.
"""
import sys
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
features = tomllib.loads((ROOT / "app" / "Cargo.toml").read_text())["features"]


def read_denylist():
    names = []
    for line in (ROOT / "script" / "chetan" / "ai-denylist.txt").read_text().splitlines():
        name = line.split("#", 1)[0].strip()  # drop comments
        if name:
            names.append(name)
    return names


deny = read_denylist()
unknown = [n for n in deny if n not in features]
if unknown:
    # A typo, or upstream renamed/removed the feature. Warn but keep going.
    print("warning: not features in app/Cargo.toml: " + ", ".join(unknown), file=sys.stderr)

enabled = [f for f in features["default"] if f not in set(deny)]

if "--report" in sys.argv:
    off = [f for f in features["default"] if f in set(deny)]
    print(f"{len(features['default'])} default features: {len(enabled)} kept, {len(off)} switched off")
    print("\nSwitched off:\n  " + "\n  ".join(off))
else:
    print(",".join(enabled))
