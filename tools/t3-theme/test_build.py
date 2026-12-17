#!/usr/bin/env python3

import base64
import json
import re
import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import build


class TitanLCARSThemeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.theme = build.load_theme()

    def test_theme_metadata_is_preserved(self):
        source = json.loads((HERE / "theme.json").read_text())
        for key, value in source.items():
            self.assertEqual(value, self.theme[key])

    def test_regular_and_bold_fonts_are_embedded(self):
        css = self.theme["css"]
        for filename in ("Antonio-Regular.ttf", "Antonio-Bold.ttf"):
            encoded = base64.b64encode(build.read_font(filename)).decode("ascii")
            self.assertIn(f"data:font/ttf;base64,{encoded}", css)

    def test_font_license_is_included(self):
        license_text = build.read_license().strip()
        self.assertIn(license_text, self.theme["css"])

    def test_css_uses_only_embedded_or_local_assets(self):
        css = self.theme["css"]
        self.assertNotIn("@import", css)
        for url in re.findall(r"url\(([^)]+)\)", css):
            cleaned = url.strip().strip("'\"")
            self.assertTrue(
                cleaned.startswith("data:") or cleaned.startswith("#"),
                f"non-local CSS asset: {url}",
            )

    def test_css_fits_t3_code_limit(self):
        self.assertLessEqual(len(self.theme["css"].encode("utf-8")), build.MAX_CSS_BYTES)

    def test_checked_in_distribution_is_current(self):
        expected = build.serialize_theme(self.theme).encode("utf-8")
        actual = (HERE / "dist" / "titan-lcars.json").read_bytes()
        self.assertEqual(expected, actual)


if __name__ == "__main__":
    unittest.main()
