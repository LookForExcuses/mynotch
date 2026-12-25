import hashlib
import json
import re
import unittest
from pathlib import Path

WEB = Path(__file__).resolve().parents[1] / "web"


class WebSiteQualityTests(unittest.TestCase):
    def test_no_em_dashes_in_web_assets(self):
        for name in ("index.html", "styles.css", "app.js", "version.json", "llms.txt"):
            text = (WEB / name).read_text(encoding="utf-8")
            self.assertNotIn("\u2014", text, f"Found forbidden em dash in {name}")

    def test_support_section_author_links_and_llms_txt(self):
        html = (WEB / "index.html").read_text(encoding="utf-8")
        self.assertIn('id="support"', html)
        self.assertIn("https://labsnotes.xyz", html)
        self.assertIn("https://t.me/aidevsecopsbot?start=donate_mynotch", html)
        llms = (WEB / "llms.txt").read_text(encoding="utf-8")
        self.assertIn("LookForExcuses/mynotch", llms)
        self.assertIn("LookForExcuses/snowtop", llms)
        self.assertIn("LookForExcuses/macwalls", llms)
        self.assertIn("LookForExcuses/siliconfit", llms)

    def test_version_json_manifest_matches_zip_and_html(self):
        manifest_path = WEB / "version.json"
        self.assertTrue(manifest_path.exists(), "web/version.json missing")
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        zip_path = WEB / "downloads" / "MyNotch.zip"
        digest = hashlib.sha256(zip_path.read_bytes()).hexdigest()
        self.assertEqual(manifest.get("sha256"), digest, "version.json sha256 must match MyNotch.zip")
        tag = manifest.get("tag_name", "")
        self.assertRegex(tag, r"^v\d+\.\d+\.\d+$", f"Unexpected tag_name in version.json: {tag}")
        html = (WEB / "index.html").read_text(encoding="utf-8")
        self.assertIn(tag, html, "version.json tag_name must match web/index.html")

    def test_anchor_links_resolve_to_existing_ids(self):
        html = (WEB / "index.html").read_text(encoding="utf-8")
        ids = set(re.findall(r'\bid="([^"]+)"', html))
        hrefs = re.findall(r'\bhref="#([^"]+)"', html)
        self.assertTrue(len(hrefs) >= 5)
        for target in hrefs:
            self.assertIn(target, ids, f"Broken anchor #{target}")

    def test_download_zip_exists_and_matches_displayed_sha256(self):
        zip_path = WEB / "downloads" / "MyNotch.zip"
        self.assertTrue(zip_path.exists(), "web/downloads/MyNotch.zip missing")
        self.assertGreater(zip_path.stat().st_size, 100_000)
        digest = hashlib.sha256(zip_path.read_bytes()).hexdigest()
        html = (WEB / "index.html").read_text(encoding="utf-8")
        self.assertIn(digest, html, "SHA-256 in index.html must match web/downloads/MyNotch.zip")

    def test_semantics_and_performance_attributes(self):
        html = (WEB / "index.html").read_text(encoding="utf-8")
        self.assertIn('<html lang="ru"', html)
        self.assertIn('fetchpriority="high"', html)
        self.assertIn('defer src="/_vercel/insights/script.js"', html)
        self.assertIn('defer src="/_vercel/speed-insights/script.js"', html)
        self.assertNotIn("user-scalable=no", html)
        self.assertNotIn("maximum-scale=1", html)
        self.assertEqual(len(re.findall(r"<h1\b", html)), 1)


if __name__ == "__main__":
    unittest.main()
