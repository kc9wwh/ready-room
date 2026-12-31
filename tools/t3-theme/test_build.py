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

    def test_chat_header_does_not_trap_fixed_titlebar_controls(self):
        css = self.theme["css"]
        header = re.search(r"\.dark \[data-chat-header\]\s*\{([^}]*)\}", css)
        self.assertIsNotNone(header)
        for prop in (
            "backdrop-filter",
            "-webkit-backdrop-filter",
            "transform",
            "filter",
            "perspective",
            "contain",
        ):
            self.assertNotRegex(
                header.group(1),
                rf"(?<![\w-]){re.escape(prop)}\s*:",
                f".dark [data-chat-header] must not declare {prop}",
            )

    def test_absolute_titlebar_controls_reset_sidebar_inset_offsets(self):
        css = self.theme["css"]
        top = re.search(
            r'\.dark \[data-slot="sidebar-inset"\] \[data-workspace-titlebar-controls\]\.absolute\s*\{([^}]*)\}',
            css,
        )
        self.assertIsNotNone(top)
        self.assertRegex(top.group(1), r"(?<![\w-])top\s*:\s*0\s*!important")

        right = re.search(
            r'\.dark \[data-slot="sidebar-inset"\] \[data-workspace-titlebar-controls\]\.absolute\[class\*="workspace-controls-right"\]\s*\{([^}]*)\}',
            css,
        )
        self.assertIsNotNone(right)
        self.assertRegex(
            right.group(1),
            r"(?<![\w-])right\s*:\s*calc\(var\(--workspace-controls-right\)\s*-\s*42px\)\s*!important",
        )

    def test_titlebar_controls_use_lcars_pill_states(self):
        css = self.theme["css"]

        toggle = re.search(r'\.dark \[data-slot="toggle"\]\s*\{([^}]*)\}', css)
        self.assertIsNotNone(toggle)
        self.assertIn("-webkit-app-region: no-drag", toggle.group(1))
        self.assertIn("app-region: no-drag", toggle.group(1))

        controls = r":is\(\[data-workspace-titlebar-controls\], \[data-panel-layout-controls\]\)"

        base = re.search(rf"\.dark {controls} button\s*\{{([^}}]*)\}}", css)
        self.assertIsNotNone(base)
        self.assertRegex(base.group(1), r"border-radius\s*:\s*999px\s*!important")
        self.assertRegex(base.group(1), r"-webkit-app-region\s*:\s*no-drag")

        before = re.search(rf"\.dark {controls} button::before\s*\{{([^}}]*)\}}", css)
        self.assertIsNotNone(before)
        self.assertRegex(before.group(1), r"border-radius\s*:\s*999px\s*!important")

        hover = re.search(
            rf"\.dark {controls} button:hover:not\(:disabled\)\s*\{{([^}}]*)\}}", css
        )
        self.assertIsNotNone(hover)
        self.assertRegex(hover.group(1), r"--control-icon-color\s*:\s*#F3F4F7\s*!important")
        self.assertRegex(
            hover.group(1),
            r"background-color\s*:\s*rgba\(42, 113, 147, 0\.32\)\s*!important",
        )

        pressed = re.search(
            rf"\.dark {controls} button:is\(\[data-pressed\], \[data-popup-open\]\):not\(:disabled\)\s*\{{([^}}]*)\}}",
            css,
        )
        self.assertIsNotNone(pressed)
        self.assertRegex(pressed.group(1), r"--control-icon-color\s*:\s*#FF977B\s*!important")
        self.assertRegex(
            pressed.group(1),
            r"border-color\s*:\s*rgba\(255, 151, 123, 0\.55\)\s*!important",
        )

    def test_thread_details_popover_uses_single_compact_frame(self):
        css = self.theme["css"]

        card = re.search(r"\.dark \[data-thread-details-card\]\s*\{([^}]*)\}", css)
        self.assertIsNotNone(card)
        self.assertRegex(card.group(1), r"/\s*calc\(100%\s*-\s*24px\)\s*3px")
        self.assertRegex(
            card.group(1), r"border-left\s*:\s*3px solid #2A7193\s*!important"
        )
        self.assertRegex(
            card.group(1), r"border-radius\s*:\s*4px 12px 12px 4px\s*!important"
        )
        self.assertRegex(card.group(1), r"padding-top\s*:\s*6px\s*!important")

        shell = re.search(
            r'\.dark \[data-slot="popover-popup"\]:has\(\[data-thread-details-card\]\)\s*\{([^}]*)\}',
            css,
        )
        self.assertIsNotNone(shell)
        self.assertRegex(shell.group(1), r"background\s*:\s*transparent\s*!important")
        self.assertRegex(shell.group(1), r"border\s*:\s*0\s*!important")
        self.assertRegex(shell.group(1), r"box-shadow\s*:\s*none\s*!important")
        self.assertRegex(shell.group(1), r"backdrop-filter\s*:\s*none\s*!important")

        viewport = re.search(
            r'\.dark \[data-slot="popover-popup"\]:has\(\[data-thread-details-card\]\) \[data-slot="popover-viewport"\]\s*\{([^}]*)\}',
            css,
        )
        self.assertIsNotNone(viewport)
        self.assertRegex(viewport.group(1), r"padding-block\s*:\s*4px\s*!important")

        popover_card = re.search(
            r'\.dark \[data-thread-details-panel="popover"\] \[data-thread-details-card\]\s*\{([^}]*)\}',
            css,
        )
        self.assertIsNotNone(popover_card)
        self.assertRegex(popover_card.group(1), r"box-shadow\s*:")

    def test_sidebar_wrapper_is_not_a_full_window_drag_region(self):
        css = self.theme["css"]

        wrapper = re.search(
            r'\.dark \[data-slot="sidebar-wrapper"\]\s*\{([^}]*)\}',
            css,
        )
        self.assertIsNotNone(wrapper)
        self.assertNotRegex(wrapper.group(1), r"(?:-webkit-)?app-region\s*:\s*drag")

        top_bars = [
            body
            for selectors, body in re.findall(r"([^{}]+)\{([^{}]*)\}", css)
            if any(
                re.sub(r"/\*.*?\*/", "", sel, flags=re.S).strip()
                == '.dark [data-slot="sidebar-wrapper"]::after'
                for sel in selectors.split(",")
            )
            and re.search(r"(?<![\w-])height\s*:\s*26px\b", body)
        ]
        self.assertEqual(len(top_bars), 1)
        self.assertRegex(
            top_bars[0],
            r"-webkit-app-region\s*:\s*drag\s*!important",
        )

    def test_top_right_toasts_clear_right_rail_and_opt_out_of_drag(self):
        css = self.theme["css"]

        viewport = re.search(
            r'\.dark \[data-slot="toast-viewport"\]\[data-position\*="right"\]\s*\{([^}]*)\}',
            css,
        )
        self.assertIsNotNone(viewport)
        self.assertRegex(
            viewport.group(1),
            r"(?<![\w-])right\s*:\s*calc\(var\(--toast-inset\)\s*\+\s*42px\)\s*!important",
        )
        self.assertRegex(
            viewport.group(1),
            r"(?<![\w-])width\s*:\s*calc\(100%\s*-\s*var\(--toast-inset\)\s*\*\s*2\s*-\s*42px\)\s*!important",
        )

        no_drag_selectors = set()
        for selectors, body in re.findall(r"([^{}]+)\{([^{}]*)\}", css):
            if re.search(
                r"(?<![\w-])-webkit-app-region\s*:\s*no-drag\s*!important", body
            ) and re.search(
                r"(?<![\w-])app-region\s*:\s*no-drag\s*!important", body
            ):
                for sel in selectors.split(","):
                    cleaned = sel.strip()
                    if cleaned:
                        # Strip leading CSS comments if any are attached before the first selector
                        cleaned = re.sub(r"/\*.*?\*/", "", cleaned, flags=re.S).strip()
                        no_drag_selectors.add(cleaned)

        for required in (
            '.dark [data-slot="toast-viewport"]',
            '.dark [data-slot="toast-viewport"] > *',
            '.dark [data-slot="toast-viewport-anchored"]',
            '.dark [data-slot="toast-popup"]',
            '.dark [data-slot="toast-close"]',
            '.dark [data-slot="alert-dialog-popup"]',
            '.dark [data-slot="sheet-popup"]',
            '.dark [data-slot="preview-card-popup"]',
        ):
            self.assertIn(required, no_drag_selectors)


if __name__ == "__main__":
    unittest.main()
