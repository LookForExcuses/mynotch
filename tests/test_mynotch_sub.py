import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

CLI = str(Path(__file__).resolve().parents[1] / "tools" / "mynotch-sub")


class MyNotchSubCLITests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.subs_file = os.path.join(self.tmp.name, "subscriptions.json")
        self.dev_file = os.path.join(self.tmp.name, "devices.json")
        self.env = {
            **os.environ,
            "MYNOTCH_SUBS_FILE": self.subs_file,
            "MYNOTCH_DEVICES_FILE": self.dev_file,
        }

    def tearDown(self):
        self.tmp.cleanup()

    def run_cli(self, *args):
        return subprocess.run([CLI, *args], env=self.env, text=True, capture_output=True)

    def test_add_dedup_update_remove_and_changelog(self):
        r = self.run_cli("add", "Claude Pro", "20", "--next", "2026-12-28", "--currency", "usd", "--by", "Codex")
        self.assertEqual(r.returncode, 0, r.stderr)

        # Повторный add без учёта регистра обновляет запись, не создавая дубль
        r = self.run_cli("add", "claude pro", "22", "--next", "2026-12-29", "--by", "Codex")
        self.assertEqual(r.returncode, 0, r.stderr)

        listed = json.loads(self.run_cli("list", "--json").stdout)
        self.assertEqual(len(listed), 1)
        self.assertEqual(listed[0]["price"], 22.0)
        self.assertEqual(listed[0]["currency"], "USD")
        self.assertEqual(listed[0]["source"], "Codex")

        r = self.run_cli("remove", "Claude Pro", "--by", "Codex")
        self.assertEqual(r.returncode, 0)
        self.assertEqual(json.loads(self.run_cli("list", "--json").stdout), [])

        log_path = os.path.join(self.tmp.name, "changelog.jsonl")
        self.assertTrue(os.path.exists(log_path))
        with open(log_path, encoding="utf-8") as f:
            lines = [json.loads(x) for x in f if x.strip()]
        self.assertEqual([x["action"] for x in lines], ["add", "add", "remove"])

    def test_watch_battery_command(self):
        r = self.run_cli("watch", "86", "--charging", "--name", "Apple Watch Ultra")
        self.assertEqual(r.returncode, 0, r.stderr)
        with open(self.dev_file, encoding="utf-8") as f:
            data = json.load(f)
        self.assertEqual(data["watch"]["level"], 86)
        self.assertTrue(data["watch"]["charging"])
        self.assertEqual(data["watch"]["name"], "Apple Watch Ultra")

        bad = self.run_cli("watch", "150")
        self.assertNotEqual(bad.returncode, 0)


if __name__ == "__main__":
    unittest.main()
