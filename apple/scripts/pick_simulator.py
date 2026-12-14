#!/usr/bin/env python3
# Copyright (C) 2026 Paul Lambert
# SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
"""Print the UDID of an available standard iPhone or iPad simulator (newest iOS runtime first).

Usage:
  pick_simulator.py           # iPhone (default)
  pick_simulator.py iphone
  pick_simulator.py ipad

Only standard devices are chosen: foldable ("iPhone Duo") and other
non-standard simulators are never picked, for either kind. If the newest
runtime has no standard device, an older runtime that has one is used. If
no runtime has one, a standard simulator is created with
'xcrun simctl create' on the newest available iOS runtime.

Used by 'make apple-test-ios-sim', 'make apple-test-ipad-sim' and
'make apple-ipad-sim'. The chosen device name goes to stderr; stdout is
only the UDID.
"""
from __future__ import annotations

import json
import re
import subprocess
import sys
from typing import Any

# Standard names look like "iPhone 17", "iPhone 16e", "iPhone 17 Pro Max",
# "iPhone Air", "iPhone SE (3rd generation)", "iPad Pro 13-inch (M5)",
# "iPad Air 11-inch (M3)", "iPad mini (A17 Pro)", "iPad (A16)". Anything
# else (foldables such as "iPhone Duo", experimental devices) is skipped.
STANDARD_IPHONE = re.compile(r"^iPhone (?:\d+[a-z]?(?: (?:Pro|Plus|Max|mini)\b.*)?|Air|SE\b.*)$")
STANDARD_IPAD = re.compile(r"^iPad(?: (?:Pro|Air|mini)\b.*| \(.*\))?$")
NONSTANDARD_WORDS = ("duo", "fold")


def runtime_version(runtime: str) -> tuple[int, ...]:
    tail = runtime.rsplit("iOS-", 1)[-1]
    return tuple(int(p) for p in tail.split("-") if p.isdigit())


def is_standard(name: str, kind: str) -> bool:
    n = name.strip()
    if any(w in n.lower() for w in NONSTANDARD_WORDS):
        return False
    pattern = STANDARD_IPAD if kind == "ipad" else STANDARD_IPHONE
    return bool(pattern.match(n))


def ipad_rank(name: str) -> int:
    """Prefer a larger iPad on the newest runtime for layout screenshots."""
    n = name.lower()
    if "ipad pro" in n:
        return 0
    if n.startswith("ipad ("):
        return 1
    if "ipad air" in n:
        return 2
    if "ipad mini" in n:
        return 3
    return 4


def iphone_rank(name: str) -> int:
    """Prefer a plain numbered iPhone, then Pro/Plus/Max, then the rest."""
    n = name.lower()
    if re.match(r"^iphone \d+[a-z]?$", n):
        return 0
    if "pro" in n or "plus" in n or "max" in n:
        return 1
    return 2


def available_on_runtime(devices: dict[str, list[dict[str, Any]]], runtime: str, kind: str) -> list[dict[str, Any]]:
    prefix = "iPad" if kind == "ipad" else "iPhone"
    return [
        d
        for d in devices.get(runtime, [])
        if d.get("isAvailable")
        and str(d.get("name", "")).startswith(prefix)
        and is_standard(str(d.get("name", "")), kind)
    ]


def ios_runtimes(devices: dict[str, list[dict[str, Any]]]) -> list[str]:
    return sorted((r for r in devices if ".iOS-" in r), key=runtime_version, reverse=True)


def pick(devices: dict[str, list[dict[str, Any]]], kind: str) -> dict[str, Any] | None:
    """Return the chosen standard device dict (with at least udid and name), or None."""
    kind = kind.lower()
    if kind not in ("iphone", "ipad"):
        raise ValueError(f"kind must be iphone or ipad, not {kind!r}")
    for runtime in ios_runtimes(devices):
        found = available_on_runtime(devices, runtime, kind)
        if not found:
            continue
        if kind == "ipad":
            found = sorted(found, key=lambda d: (ipad_rank(str(d.get("name", ""))), str(d.get("name", ""))))
        else:
            found = sorted(found, key=lambda d: (iphone_rank(str(d.get("name", ""))), str(d.get("name", ""))))
        chosen = dict(found[0])
        chosen["runtime"] = runtime
        return chosen
    return None


def simctl(*args: str) -> str:
    return subprocess.run(["xcrun", "simctl", *args], check=True, capture_output=True, text=True).stdout


def list_available() -> dict[str, list[dict[str, Any]]]:
    return json.loads(simctl("list", "devices", "available", "-j"))["devices"]


def create_standard(kind: str) -> dict[str, Any] | None:
    """Create a standard simulator on the newest available iOS runtime."""
    runtimes = [
        r for r in json.loads(simctl("list", "runtimes", "available", "-j")).get("runtimes", [])
        if r.get("isAvailable", True) and ".iOS-" in str(r.get("identifier", ""))
    ]
    if not runtimes:
        return None
    runtime = max(runtimes, key=lambda r: runtime_version(str(r["identifier"])))
    supported = runtime.get("supportedDeviceTypes") or json.loads(simctl("list", "devicetypes", "-j")).get("devicetypes", [])
    names = [str(t.get("name", "")) for t in supported if is_standard(str(t.get("name", "")), kind)
             and str(t.get("name", "")).startswith("iPad" if kind == "ipad" else "iPhone")]
    if not names:
        return None
    rank = ipad_rank if kind == "ipad" else iphone_rank
    name = sorted(names, key=lambda n: (rank(n), n))[0]
    types = {str(t.get("name")): str(t.get("identifier")) for t in supported}
    udid = simctl("create", name, types[name], str(runtime["identifier"])).strip()
    return {"udid": udid, "name": name, "runtime": str(runtime["identifier"]), "created": True}


def main(argv: list[str] | None = None) -> int:
    args = list(sys.argv[1:] if argv is None else argv)
    kind = "iphone"
    if args:
        if args[0] in ("-h", "--help"):
            print(__doc__.strip(), file=sys.stderr)
            return 0
        kind = args[0].lower()
        if kind not in ("iphone", "ipad") or len(args) != 1:
            print("usage: pick_simulator.py [iphone|ipad]", file=sys.stderr)
            return 2
    chosen = pick(list_available(), kind)
    if not chosen:
        try:
            chosen = create_standard(kind)
        except subprocess.CalledProcessError as e:
            print(f"creating a standard {kind} simulator failed: {e.stderr.strip()}", file=sys.stderr)
            chosen = None
    if not chosen:
        print(f"no standard {kind} simulator available and none could be created", file=sys.stderr)
        return 1
    rt = str(chosen.get("runtime", "")).rsplit(".", 1)[-1]
    print(f"pick_simulator: {kind} -> {chosen.get('name')} ({rt}){', created' if chosen.get('created') else ''}",
          file=sys.stderr)
    print(chosen["udid"])
    return 0


if __name__ == "__main__":
    sys.exit(main())
