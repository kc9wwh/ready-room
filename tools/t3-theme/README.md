# Titan LCARS for T3 Code

A self-contained T3 Code theme with the Ready Room / Titan.DS LCARS R2 frame and glass treatment.

`dist/titan-lcars.json` is the shareable theme file. Antonio Regular and Bold are embedded in its CSS as data URIs, so recipients do not need to install fonts. The complete SIL Open Font License 1.1 text is embedded in the same file.

## Install

From this repository:

```bash
python3 tools/t3-theme/build.py --install
```

Then open T3 Code and choose **Titan LCARS** under **Settings > Appearance**.

To install a shared copy manually, copy `dist/titan-lcars.json` to `~/.t3/userdata/themes/titan-lcars.json`, then select it in Appearance.

The installer writes to `T3_USERDATA_DIR` when that variable is set; otherwise it uses `~/.t3/userdata`.

## Build and check

The editable sources are:

- `theme.json` — T3 Code colors and metadata
- `theme.css` — the LCARS R2 stylesheet
- `../../Resources/Fonts/Antonio-{Regular,Bold}.ttf` — bundled font files
- `../../Resources/Fonts/OFL.txt` — the font license included in the generated theme

Build the standalone JSON file:

```bash
python3 tools/t3-theme/build.py
```

Check that the generated file is current and valid:

```bash
python3 tools/t3-theme/build.py --check
python3 tools/t3-theme/test_build.py
```

T3 Code limits theme CSS to 100,000 bytes. The build fails before writing if the embedded fonts, license, and stylesheet exceed that limit.

## Font license

Antonio is licensed under the SIL Open Font License 1.1. The OFL expressly permits bundling, embedding, and redistributing the font software when each copy includes the copyright notice and license. The generated JSON includes both. The fonts are not sold by themselves, and this package does not modify them or use a reserved font name.

The top-left steel bay is sized for macOS traffic lights. On Windows and Linux it remains a decorative block.

## Share

Share `dist/titan-lcars.json` directly. It is one file and contains the theme, fonts, and font license. T3 Code can import it through **Settings > Appearance > Add theme** (or place it in the themes directory as described above).
