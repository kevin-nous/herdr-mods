import importlib.machinery
import importlib.util
import contextlib
import io
import json
import os
import subprocess
import unittest
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
loader = importlib.machinery.SourceFileLoader("claude_pick", os.path.join(HERE, "claude-pick"))
spec = importlib.util.spec_from_loader("claude_pick", loader)
pick = importlib.util.module_from_spec(spec)
loader.exec_module(pick)

NOW = 100000


def cached(five, week, minutes_old=1, error=None):
    data = {"fetched_at": NOW - minutes_old * 60,
            "usage": {"five_hour": {"utilization": five, "resets_at": "2030-01-01T10:00:00Z"}, "seven_day": {"utilization": week}}}
    if error:
        data["error"] = error
    return data


class Pick(unittest.TestCase):
    def test_states(self):
        self.assertEqual(pick.row("a", "/h/.claude-a", True, cached(20, 30), NOW)["state"], "ok")
        self.assertEqual(pick.row("a", "/h/.claude-a", True, cached(90, 30), NOW)["state"], "near limit")
        self.assertEqual(pick.row("a", "/h/.claude-a", True, cached(10, 95), NOW)["state"], "near limit")
        self.assertEqual(pick.row("a", "/h/.claude-a", False, cached(10, 10), NOW)["state"], "signed out")
        self.assertEqual(pick.row("a", "/h/.claude-a", True, {}, NOW)["state"], "no data")

    def test_stale_figures_are_flagged_not_dropped(self):
        r = pick.row("a", "/h/.claude-a", True, cached(10, 10, minutes_old=30), NOW)
        self.assertEqual((r["usable"], r["stale"], r["minutes_old"]), (True, True, 30))

    def test_ranking_most_room_first_unusable_last(self):
        rows = [pick.row("full", "/h/.claude-full", True, cached(95, 10), NOW),
                pick.row("busy", "/h/.claude-busy", True, cached(60, 10), NOW),
                pick.row("idle", "/h/.claude-idle", True, cached(5, 70), NOW),
                pick.row("tie", "/h/.claude-tie", True, cached(5, 20), NOW)]
        self.assertEqual([r["label"] for r in pick.ranked(rows)], ["tie", "idle", "busy", "full"])

    def test_command(self):
        home = os.path.expanduser("~")
        self.assertEqual(pick.command_for(os.path.join(home, ".claude")), "claude")
        self.assertEqual(pick.command_for("/srv/.claude-ci"), "env CLAUDE_CONFIG_DIR=/srv/.claude-ci claude")
        self.assertEqual(pick.command_for("/srv/my claude"), "env CLAUDE_CONFIG_DIR='/srv/my claude' claude")

    def test_command_runs_from_the_shell(self):
        for folder in ("/srv/.claude-ci", "/srv/my claude"):
            prefix = pick.command_for(folder).removesuffix(" claude")
            out = subprocess.run(["sh", "-c", 'eval "$1 printenv CLAUDE_CONFIG_DIR"', "_", prefix],
                                 capture_output=True, text=True)
            self.assertEqual(out.stdout.strip(), folder)
        prefix = pick.command_for("/srv/.claude-ci").removesuffix(" claude")
        out = subprocess.run(["sh", "-c", '$(printf %s "$1") printenv CLAUDE_CONFIG_DIR', "_", prefix],
                             capture_output=True, text=True)
        self.assertEqual(out.stdout.strip(), "/srv/.claude-ci")

    def test_stale_boundary_and_failed_refresh(self):
        self.assertFalse(pick.row("a", "/h/.claude-a", True, cached(10, 10, minutes_old=15), NOW)["stale"])
        r = pick.row("a", "/h/.claude-a", True, cached(10, 10, minutes_old=15.5), NOW)
        self.assertEqual((r["stale"], r["minutes_old"]), (True, 15))
        r = pick.row("a", "/h/.claude-a", True, cached(10, 10, error="rate-limited"), NOW)
        self.assertEqual((r["state"], r["error"]), ("ok", "rate-limited"))

    def test_odd_cache_shapes_read_as_no_data(self):
        nan = float("nan")
        for bad in ({"usage": []}, {"usage": {"five_hour": "x", "seven_day": None}},
                    {"usage": {"five_hour": {"utilization": True}, "seven_day": {"utilization": nan}}}):
            self.assertEqual(pick.row("a", "/h/.claude-a", True, bad, NOW)["state"], "no data")

    def test_unknown_or_future_age(self):
        figures = cached(10, 10)
        r = pick.row("a", "/h/.claude-a", True, {**figures, "fetched_at": "soon"}, NOW)
        self.assertEqual((r["state"], r["stale"], r["minutes_old"]), ("ok", True, None))
        r = pick.row("a", "/h/.claude-a", True, {**figures, "fetched_at": NOW + 600}, NOW)
        self.assertEqual((r["stale"], r["minutes_old"]), (False, 0))


    def run_main(self, args, cache):
        out = io.StringIO()
        with mock.patch.object(pick.refresh, "accounts", return_value=[(k, f"/h/.claude-{k}") for k in cache]), \
                mock.patch.object(pick.refresh, "has_sign_in", return_value=True), \
                mock.patch.object(pick.refresh, "read", side_effect=lambda path: next(
                    v for k, v in cache.items() if pick.refresh.key(f"/h/.claude-{k}") in path)), \
                mock.patch.object(pick.time, "time", return_value=NOW), contextlib.redirect_stdout(out):
            code = pick.main(args)
        return code, out.getvalue()

    def test_cmd_and_json(self):
        cache = {"full": cached(99, 10), "room": cached(10, 10)}
        self.assertEqual(self.run_main(["--cmd"], cache), (0, "env CLAUDE_CONFIG_DIR=/h/.claude-room claude\n"))
        code, out = self.run_main(["--json"], cache)
        data = json.loads(out)
        self.assertEqual((code, data["best"], [a["label"] for a in data["accounts"]]),
                         (0, "env CLAUDE_CONFIG_DIR=/h/.claude-room claude", ["room", "full"]))

    def test_table(self):
        code, out = self.run_main([], {"full": cached(99, 10), "room": cached(10, 20, minutes_old=30)})
        self.assertEqual((code, out.splitlines()), (0, [
            "room         5-hour  10%  week  20%  ok, figures 30 min old",
            "full         5-hour  99%  week  10%  near limit",
            "use: env CLAUDE_CONFIG_DIR=/h/.claude-room claude"]))

    def test_exit_1_when_nothing_usable(self):
        code, out = self.run_main(["--cmd"], {"full": cached(99, 10)})
        self.assertEqual((code, out), (1, ""))
        code, out = self.run_main(["--json"], {"full": cached(99, 10)})
        self.assertEqual((code, json.loads(out)["best"]), (1, None))


if __name__ == "__main__":
    unittest.main()
