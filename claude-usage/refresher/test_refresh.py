"""python3 -m unittest discover -s claude-usage/refresher"""

import importlib.util
import json
import os
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("refresh", os.path.join(HERE, "refresh.py"))
refresh = importlib.util.module_from_spec(spec)
spec.loader.exec_module(refresh)

USAGE = {"five_hour": {"utilization": 42.0, "resets_at": "2030-01-01T10:00:00Z"},
         "seven_day": {"utilization": 12.5, "resets_at": "2030-01-05T10:00:00Z"}}


class Refresh(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        refresh.CACHE_DIR = self.tmp.name
        self.folder = "/home/someone/.claude-work"

    def tearDown(self):
        self.tmp.cleanup()

    def stored(self):
        with open(os.path.join(self.tmp.name, f"{refresh.key(self.folder)}.json")) as f:
            return json.load(f)

    def test_labels(self):
        self.assertEqual(refresh.label_for("/h/.claude"), "claude")
        self.assertEqual(refresh.label_for("/h/.claude-work"), "work")
        self.assertEqual(refresh.label_for("/h/.claude-account2"), "account2")

    def test_keychain_service_matches_claude_code(self):
        # Claude Code's own item names: sha256 of the folder path, first 8 hex (printf %s <path> | shasum -a 256).
        self.assertEqual(refresh.keychain_service("/h/.claude"), "Claude Code-credentials")
        self.assertEqual(refresh.keychain_service("/home/someone/.claude-work"), "Claude Code-credentials-de058795")

    def test_good_refresh_writes_figures(self):
        data = refresh.refresh("work", self.folder, now=1000, get_token=lambda f: ("tok", None),
                               get_usage=lambda t: (USAGE, None, None))
        self.assertEqual(data, {"label": "work", "fetched_at": 1000, "usage": USAGE})
        self.assertEqual(self.stored(), data)

    def test_fresh_file_is_not_fetched_again(self):
        refresh.refresh("work", self.folder, now=1000, get_token=lambda f: ("tok", None),
                        get_usage=lambda t: (USAGE, None, None))
        calls = []
        refresh.refresh("work", self.folder, now=1100, get_token=lambda f: ("tok", None),
                        get_usage=lambda t: calls.append(t) or (USAGE, None, None))
        self.assertEqual(calls, [])

    def test_failure_keeps_old_figures_and_says_why(self):
        refresh.refresh("work", self.folder, now=1000, get_token=lambda f: ("tok", None),
                        get_usage=lambda t: (USAGE, None, None))
        data = refresh.refresh("work", self.folder, now=2000, get_token=lambda f: ("tok", None),
                               get_usage=lambda t: (None, "rate-limited", 600))
        self.assertEqual(data["usage"], USAGE)
        self.assertEqual(data["fetched_at"], 1000)
        self.assertEqual(data["error"], "rate-limited")
        self.assertEqual(data["error_at"], 2000)
        self.assertEqual(data["backoff_until"], 2600)

    def test_backoff_is_respected(self):
        refresh.refresh("work", self.folder, now=2000, get_token=lambda f: ("tok", None),
                        get_usage=lambda t: (None, "rate-limited", 600))
        calls = []
        refresh.refresh("work", self.folder, now=2300, get_token=lambda f: ("tok", None),
                        get_usage=lambda t: calls.append(t) or (USAGE, None, None))
        self.assertEqual(calls, [])

    def test_same_error_keeps_its_first_time(self):
        bad = dict(get_token=lambda f: (None, "not signed in"), get_usage=lambda t: (USAGE, None, None))
        refresh.refresh("work", self.folder, now=1000, **bad)
        data = refresh.refresh("work", self.folder, now=2000, **bad)
        self.assertEqual(data["error_at"], 1000)
        self.assertNotIn("usage", data)

    def test_empty_reply_keeps_its_first_time(self):
        bad = dict(get_token=lambda f: ("tok", None), get_usage=lambda t: (None, None, None))
        refresh.refresh("work", self.folder, now=1000, **bad)
        data = refresh.refresh("work", self.folder, now=2000, **bad)
        self.assertEqual(data["error"], "empty reply")
        self.assertEqual(data["error_at"], 1000)

    def test_odd_expiry_is_a_format_error(self):
        self.assertEqual(refresh.fresh({"accessToken": "x", "expiresAt": "soon"}), (None, "unexpected sign-in format"))

    def test_expired_sign_in(self):
        tok, err = refresh.fresh({"accessToken": "x", "expiresAt": 1000})
        self.assertIsNone(tok)
        self.assertIn("expired", err)


if __name__ == "__main__":
    unittest.main()
