#!/usr/bin/env python3

from __future__ import annotations

import argparse
import base64
import json
import os
import shutil
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO_ROOT = HERE.parents[1]
FONT_DIR = REPO_ROOT / "Resources" / "Fonts"
LICENSE_PATH = FONT_DIR / "OFL.txt"
METADATA_PATH = HERE / "theme.json"
CSS_PATH = HERE / "theme.css"
DIST_PATH = HERE / "dist" / "titan-lcars.json"
THEME_ID = "titan-lcars"
MAX_CSS_BYTES = 100_000
FONTS = (
    ("Antonio-Regular.ttf", 400),
    ("Antonio-Bold.ttf", 700),
)


def read_font(filename: str) -> bytes:
    return (FONT_DIR / filename).read_bytes()


def read_license() -> str:
    return LICENSE_PATH.read_text(encoding="utf-8")


def font_face(filename: str, weight: int) -> str:
    encoded = base64.b64encode(read_font(filename)).decode("ascii")
    return f"""@font-face {{
  font-family: \"Antonio\";
  src: url(\"data:font/ttf;base64,{encoded}\") format(\"truetype\");
  font-style: normal;
  font-weight: {weight};
  font-display: swap;
}}"""


def license_notice() -> str:
    license_text = read_license().strip()
    return (
        "/*\n"
        "Antonio Regular and Bold are embedded in this theme.\n"
        "Antonio font (fonts/): SIL Open Font License 1.1\n"
        "Copyright 2013 The Antonio Project Authors "
        "(https://github.com/googlefonts/antonioFont)\n\n"
        f"{license_text}\n"
        "*/"
    )


def load_theme() -> dict:
    metadata = json.loads(METADATA_PATH.read_text(encoding="utf-8"))
    source_css = CSS_PATH.read_text(encoding="utf-8").rstrip()
    faces = "\n\n".join(font_face(filename, weight) for filename, weight in FONTS)
    css = f"{license_notice()}\n\n{faces}\n\n{source_css}\n"

    css_size = len(css.encode("utf-8"))
    if css_size > MAX_CSS_BYTES:
        raise ValueError(
            f"theme CSS is {css_size} bytes; T3 Code allows {MAX_CSS_BYTES}"
        )

    theme = dict(metadata)
    theme["css"] = css
    return theme


def serialize_theme(theme: dict) -> str:
    return json.dumps(theme, ensure_ascii=False, indent=2) + "\n"


def write_distribution() -> bytes:
    payload = serialize_theme(load_theme()).encode("utf-8")
    DIST_PATH.parent.mkdir(parents=True, exist_ok=True)
    DIST_PATH.write_bytes(payload)
    return payload


def check_distribution() -> bool:
    if not DIST_PATH.exists():
        return False
    return DIST_PATH.read_bytes() == serialize_theme(load_theme()).encode("utf-8")


def install_distribution() -> Path:
    userdata = Path(os.environ.get("T3_USERDATA_DIR", "~/.t3/userdata")).expanduser()
    themes_dir = userdata / "themes"
    themes_dir.mkdir(parents=True, exist_ok=True)
    destination = themes_dir / f"{THEME_ID}.json"
    shutil.copyfile(DIST_PATH, destination)
    return destination


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Build the self-contained Titan LCARS theme for T3 Code."
    )
    action = parser.add_mutually_exclusive_group()
    action.add_argument(
        "--check",
        action="store_true",
        help="verify that the checked-in distribution matches its sources",
    )
    action.add_argument(
        "--install",
        action="store_true",
        help="build and copy the theme into T3 Code's themes directory",
    )
    args = parser.parse_args()

    if args.check:
        if not check_distribution():
            print(
                f"error: {DIST_PATH} is stale; run {Path(__file__).name}",
                file=sys.stderr,
            )
            return 1
        print(f"ok: {DIST_PATH} matches its sources")
        return 0

    payload = write_distribution()
    print(f"wrote {DIST_PATH} ({len(payload)} bytes)")

    if args.install:
        destination = install_distribution()
        print(f"installed {destination}")
        print("Select 'Titan LCARS' in T3 Code: Settings > Appearance")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
