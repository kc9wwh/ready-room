# LCARS R2

The design canvas for these rules: https://claude.ai/artifact/UFSiUxnmG2p5mY4DUH9u5x

LCARS R2 follows the TheLCARS.com Classic and Picard templates more closely than the earlier frames did.

## Geometry

Every frame, column, side panel and flyout follows these rules.

- Column and side-panel rail: 72. Flyout rail: 40.
- Bar height: 22. Every bar ends in a half-round end cap (radius 11).
- Outer elbow radius = round(rail × 2/3), never below 28: 48 on 72 rails, 28 on 40 rails.
- Inner corner radius: 44 on every frame (2 × bar). This is the one rule that makes everything match.
- Gaps: 5 between rail panels, 8 between bar segments, 10 between a top frame and a main frame.
- Connector ("bridge") bars stay 14 tall and 26 long and keep the existing open/close animation.
- Content clears the inner curve: start content 24 past the rail's inner edge.

## Frames

- "Double frame": the column and the Dax side panel each have a short top frame whose elbow curves
  DOWN (bar at its bottom), a 10-pt divider, then the main frame whose elbow curves UP (bar on top).
- An elbow is ONE closed path (rail, outer radius, arm, inner radius) in one color, fillet included:
  `LCARSElbow.railPath` / `LElbowView` (`mirrored: true` for a right rail). Never a rail rect plus a bar
  rect plus an InnerCorner. The bar's first segment starts flush at the arm's end
  (`LCARSFrameBar.firstSegmentX`) in the elbow's color (`LCARSFrameBar.resolve`); later segments follow
  8 apart. A frame's outer end without a bar gets a 16-pt corner (`LCARSElbow.panelCorner`).
- Bars are split into segments of different widths and colors with 8-pt gaps. Text in a bar is bold
  13, black (or starlight on dark colors), right-aligned in its segment.
- The end cap carries the dismiss action as a word: CLOSE (flyouts, debrief, terminal) or HIDE (Dax).
  No xmark icons, no "✕", no "×".
- Every bottom bar reads "<MODULE> · <status>", e.g. "9 TASKS · 7 OPEN", "STARDATE 80924.9 | READY ROOM",
  "PRIYA OKAFOR · TEAM LEADER", "GITOPS DRY RUN · EXIT 0". Never blank.
- Rail panels show a small code at the top (10 pt, e.g. "03-1701") and the label bottom-right (bold 13).
  Right-rail panels mirror: code top-left, label bottom-left.

## Controls

- One pill: fully rounded ends (radius = height / 2), height 20–26, label right-aligned, bold 13, uppercase,
  black text (starlight #F3F4F7 on dark fills).
- Button groups: flush segments, 4-pt gaps, only the outer ends rounded. The lit segment uses the
  accent/role color, the others pillAllDay or railAgenda.
- Fields replace plain TextField/TextEditor chrome: a flatside label pill on the left (left end round,
  right end square), then a dark inset (black at 50%) with a 3-pt bottom bar in accent (focused) or
  railCore (idle). No rounded-rectangle fills.
- Dates: three segment readouts (MM · DD · YYYY) plus the TODAY/TMRW/+1 WK/CLEAR group, not the
  system DatePicker field.
- Indicator lights replace checkboxes and pin icons: a 12×12 square (10×10 in rows), lit = solid warn
  amber, unlit = 2-pt railCore outline (or solid pillAllDay in dense rows).
- Rule: an 8-pt bar with short rounded caps at each end and a pillAllDay middle, 4-pt gaps.
- Selection is never a filled rounded rectangle. A selected row turns its title accent and grows a
  14-pt connector bar to the panel it opened.

## Type

- Antonio everywhere except the terminal grid. Labels, bars, buttons: bold, uppercase, tracking ~.06em.
- Headings and big numerals: REGULAR weight (not semibold), uppercase.
- Numerals (clock, temperature, big counts) use role "numeral" = starlight #F3F4F7.
- Prose stays sentence case: Dax and debrief logs, task notes, mission descriptions, flag text.
  Everything else (titles in lists, mission titles, labels) is uppercase.
- Color hierarchy on glass: text #D2D5DF, secondary labelHi #9EA5BA, headings accent, numerals starlight.

## Titan palette snap

Theme "titan" matches the TheLCARS Picard palette:

| Role | Hex |
| --- | --- |
| railTop | 52596E |
| railAtmos | 1C3C55 |
| railCore | 70778F |
| railAgenda | 52596E |
| subAgenda | FF977B |
| cap | 9EA5BA |
| accent | FF977B |
| pillNow | FF6753 |
| pillNext | 2A7193 |
| pill | 70778F |
| pillAllDay | 2F3749 |
| ruleToday | FF977B |
| ruleDay | 52596E |
| line | 2A7193 |
| lineDim | 2F3749 |
| info | 41C4F7 |
| meterOk | 37A6D1 |
| warn | F6B26B (unchanged) |
| alert | E7442A |
| labelHi | 9EA5BA |
| text | D2D5DF |
| dim | 8A90A6 (unchanged) |
| numeral | F3F4F7 (new) |

Ink on fills: black or starlight, whichever has more contrast (`LCARSInk.inkHex`): starlight on 52596E,
2A7193, 1C3C55 and 2F3749, black on the light and mid-tone fills. Every fill in every theme reaches 4.5:1
with its ink (a test checks), which is why railCore and pill sit at 70778F rather than the template's
6D748C, and why enterprise, grayscale and picard each have one or two fills nudged by a few steps.

Other themes get "numeral" = their "text" value and otherwise stay as they are.

## Implemented

- [x] Tokens: `Sources/LCARSSpec.swift`, palettes in `Sources/ThemePalettes.swift` (checked by `tests/LCARSSpecTests.swift`, `tests/ThemePalettesTests.swift`).
- [x] One-path elbows and flush first segments: `Sources/LCARSElbow.swift`, `LElbowView` in `Sources/LCARSKitPanels.swift` (`tests/LCARSElbowTests.swift`).
- [x] Pills, groups, bars and end caps: `Sources/LCARSKit.swift`; fields and date readouts: `Sources/LCARSKitFields.swift`; rail panels, indicators, rules and the cascade: `Sources/LCARSKitPanels.swift`.
- [x] Ink on fills reaches 4.5:1 in every theme: `LCARSInk` in `Sources/LCARSKitLogic.swift` (`tests/LCARSKitTests.swift`).
- [x] Column double frame: `LSection` and `RootView` in `Sources/Views.swift`, bars and cascade in `Sources/ColumnChrome.swift`.
- [x] Backlog and task detail: `Sources/TodoFlyoutFrame.swift` (the shared flyout frame), `Sources/TodoBacklogPane.swift`, `Sources/TodoDetailPane.swift`, `Sources/TodoFlyoutLogic.swift`.
- [x] Dax side panel, mission cards, ops and mission logs: `Sources/RightRailSection.swift`, `Sources/CommsSidePanel*.swift`, `Sources/CommsMissionsView.swift`, `Sources/DaxPanelViews.swift`, `Sources/MissionLogsFlyoutViews.swift`.
- [x] Debrief: `Sources/DebriefShell.swift`, `Sources/DebriefContent.swift`, `Sources/DebriefChrome.swift`, `Sources/DebriefFrame.swift`.
- [x] Terminal with session tabs on the rail: `Sources/TerminalFrameViews.swift`, `Sources/TerminalRailViews.swift`, `Sources/TerminalRail.swift`, `Sources/TerminalBarText.swift`, `Sources/TerminalLaunchers.swift`; QUICK's launchers start or show those sessions (`CommsController.openLauncher`).
- [x] Renders: `tools/promo` (`variants` adds the outline theme, paused spectrum and backlog) and `tools/comms`.
