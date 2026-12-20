import importlib.machinery
import importlib.util
import unittest
from pathlib import Path

STATS_BIN = Path(__file__).resolve().parents[1] / "tools" / "mynotch-stats"


def load_stats_module():
    loader = importlib.machinery.SourceFileLoader("mynotch_stats_mod", str(STATS_BIN))
    spec = importlib.util.spec_from_loader("mynotch_stats_mod", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


class MyNotchStatsCLITests(unittest.TestCase):
    def test_format_report_renders_funnel_and_github_sections(self):
        mod = load_stats_module()
        sample_telemetry = {
            "totals": {
                "pageviews": 42,
                "unique_visitors": 31,
                "downloads": 12,
                "unique_downloaders": 10,
                "cli_installs": 4,
                "unique_mac_installs": 9,
                "active_macs_24h": 5,
                "active_macs_7d": 8,
                "active_macs_30d": 9,
                "app_launches": 17,
            },
            "downloads_by_source": [
                {"source": "web_hero", "count": 8, "uniques": 7},
                {"source": "cli", "count": 4, "uniques": 3},
            ],
            "installs_by_version": [{"app_version": "0.8.7", "macs": 9, "launches": 17}],
            "installs_by_chip": [{"chip": "Apple M3 Pro", "macs": 6}],
            "top_countries": [{"country": "RU", "events": 25, "uniques": 15}],
            "daily_funnel": [
                {
                    "day": "2026-12-20",
                    "pageviews": 42,
                    "unique_visitors": 31,
                    "downloads": 12,
                    "cli_installs": 4,
                    "app_installs": 9,
                    "app_launches": 17,
                }
            ],
        }
        sample_github = {
            "repo": "LookForExcuses/mynotch",
            "stars": 3,
            "forks": 1,
            "open_issues": 0,
            "views_14d": {"count": 15, "uniques": 11, "available": True},
            "clones_14d": {"count": 615, "uniques": 99, "available": True},
            "release_downloads_total": 19,
            "releases": [{"tag": "v0.8.7", "published_at": "2026-12-20", "downloads": 5}],
        }
        report = mod.format_report(sample_telemetry, sample_github)
        self.assertIn("42 просмотров (31 уник. посетителей)", report)
        self.assertIn("web_hero: 8 (7 уник.)", report)
        self.assertIn("v0.8.7: 9 Mac", report)
        self.assertIn("Apple M3 Pro: 6", report)
        self.assertIn("19 архивов MyNotch.zip суммарно", report)


if __name__ == "__main__":
    unittest.main()
