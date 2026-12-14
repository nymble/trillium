#!/usr/bin/env python3
# Copyright (C) 2026 Paul Lambert
# SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
"""Tests for apple/scripts/pick_simulator.py (stdlib unittest)."""

import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "apple", "scripts"))
import pick_simulator as ps  # noqa: E402


def devices(**runtimes):
    """Build a simctl-like devices map: runtime suffix -> list of (name, udid, available)."""
    out = {}
    for runtime, entries in runtimes.items():
        key = f"com.apple.CoreSimulator.SimRuntime.{runtime}"
        out[key] = [
            {"name": name, "udid": udid, "isAvailable": available}
            for name, udid, available in entries
        ]
    return out


class PickSimulatorTests(unittest.TestCase):
    def test_iphone_prefers_newest_runtime(self):
        d = devices(
            **{
                "iOS-17-0": [("iPhone 15", "old", True)],
                "iOS-18-4": [("iPhone 16", "new", True), ("iPad Pro 13-inch (M4)", "pad", True)],
            }
        )
        chosen = ps.pick(d, "iphone")
        self.assertEqual(chosen["udid"], "new")

    def test_iphone_skips_foldable_duo_when_a_phone_exists(self):
        d = devices(**{"iOS-27-2": [("iPhone Duo", "duo", True), ("iPhone 17", "phone", True)]})
        self.assertEqual(ps.pick(d, "iphone")["udid"], "phone")

    def test_iphone_duo_only_on_newest_falls_back_to_older_runtime(self):
        d = devices(
            **{
                "iOS-27-2": [("iPhone Duo", "duo", True)],
                "iOS-26-5": [("iPhone Duo", "duo-old", True), ("iPhone 16 Pro", "pro", True)],
            }
        )
        self.assertEqual(ps.pick(d, "iphone")["udid"], "pro")

    def test_duo_only_everywhere_returns_none(self):
        d = devices(**{"iOS-27-2": [("iPhone Duo", "duo", True)], "iOS-26-5": [("iPhone Duo", "d2", True)]})
        self.assertIsNone(ps.pick(d, "iphone"))

    def test_nonstandard_names_are_never_picked(self):
        for name in ("iPhone Duo", "iPhone Fold", "iPhone (foldable)", "iPhone Experimental"):
            self.assertFalse(ps.is_standard(name, "iphone"), name)
        for name in ("iPhone 17", "iPhone 16e", "iPhone 17 Pro", "iPhone 17 Pro Max", "iPhone Air",
                     "iPhone SE (3rd generation)", "iPhone 16 Plus"):
            self.assertTrue(ps.is_standard(name, "iphone"), name)
        for name in ("iPad Duo", "iPad Fold", "iPad Test Rig"):
            self.assertFalse(ps.is_standard(name, "ipad"), name)
        for name in ("iPad Pro 13-inch (M5)", "iPad Air 11-inch (M3)", "iPad mini (A17 Pro)", "iPad (A16)"):
            self.assertTrue(ps.is_standard(name, "ipad"), name)

    def test_ipad_skips_nonstandard_and_falls_back(self):
        d = devices(
            **{
                "iOS-27-2": [("iPad Duo", "duo", True)],
                "iOS-26-5": [("iPad Air 11-inch (M3)", "air", True)],
            }
        )
        self.assertEqual(ps.pick(d, "ipad")["udid"], "air")

    def test_iphone_prefers_plain_numbered_phone(self):
        d = devices(**{"iOS-27-2": [("iPhone Air", "air", True), ("iPhone 17 Pro", "pro", True),
                                    ("iPhone 17", "plain", True)]})
        self.assertEqual(ps.pick(d, "iphone")["udid"], "plain")

    def test_ipad_prefers_pro_on_newest_runtime(self):
        d = devices(
            **{
                "iOS-18-4": [
                    ("iPad mini (A17 Pro)", "mini", True),
                    ("iPad Pro 13-inch (M4)", "pro", True),
                    ("iPad (10th generation)", "std", True),
                ],
                "iOS-17-5": [("iPad Pro 12.9-inch (6th generation)", "old-pro", True)],
            }
        )
        chosen = ps.pick(d, "ipad")
        self.assertEqual(chosen["udid"], "pro")
        self.assertEqual(chosen["name"], "iPad Pro 13-inch (M4)")

    def test_skips_unavailable_and_empty_runtimes(self):
        d = devices(
            **{
                "iOS-18-4": [("iPad Pro 13-inch (M4)", "busy", False)],
                "iOS-18-2": [("iPad Air 11-inch (M2)", "air", True)],
            }
        )
        self.assertEqual(ps.pick(d, "ipad")["udid"], "air")

    def test_missing_kind_returns_none(self):
        d = devices(**{"iOS-18-4": [("iPhone 16", "ph", True)]})
        self.assertIsNone(ps.pick(d, "ipad"))
        self.assertIsNone(ps.pick(devices(), "iphone"))

    def test_rejects_unknown_kind(self):
        with self.assertRaises(ValueError):
            ps.pick({}, "watch")


if __name__ == "__main__":
    unittest.main()
