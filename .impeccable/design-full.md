---
name: Chiffres
description: SBB Timetable & Clock — adaptive Swiss monochrome precision with Swiss Vermilion reserved strictly as a fine touch.
colors:
  vermilion: "#D63B22"
  vermilion-dark: "#F2573D"
  vermilion-hover: "#BF321B"
  rail: "#EFEFF2"
  rail-dark: "#141417"
  canvas: "#F6F6F8"
  canvas-dark: "#0E0E10"
  surface: "#FFFFFF"
  surface-dark: "#19191D"
  surface-subtle: "#ECECF0"
  surface-subtle-dark: "#232329"
  list-selection: "#EAEAEF"
  list-selection-dark: "#282830"
  hairline: "#E2E2E7"
  hairline-dark: "#2A2A32"
  ink-primary: "#111114"
  ink-primary-dark: "#F4F4F6"
  ink-secondary: "#5F606B"
  ink-secondary-dark: "#9A9BA6"
  ink-tertiary: "#6C6D79"
  ink-tertiary-dark: "#868794"
  positive: "#168A52"
  warning: "#9A5B00"
  info: "#52535E"
typography:
  title:
    fontFamily: "SF Pro, -apple-system, sans-serif"
    fontSize: "17px"
    fontWeight: 600
    lineHeight: 1.25
  body:
    fontFamily: "SF Pro, -apple-system, sans-serif"
    fontSize: "13px"
    fontWeight: 400
    lineHeight: 1.4
  label:
    fontFamily: "SF Pro, -apple-system, sans-serif"
    fontSize: "11px"
    fontWeight: 500
    lineHeight: 1.3
rounded:
  sm: "7px"
  md: "8px"
  lg: "12px"
spacing:
  xs: "4px"
  sm: "8px"
  md: "12px"
  lg: "16px"
components:
  button-primary:
    backgroundColor: "{colors.vermilion}"
    textColor: "{colors.surface}"
    rounded: "{rounded.md}"
    padding: "6.5px 13px"
  button-primary-hover:
    backgroundColor: "{colors.vermilion-hover}"
  button-secondary:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.ink-primary}"
    rounded: "{rounded.md}"
    padding: "6.5px 12px"
  card:
    backgroundColor: "{colors.surface}"
    rounded: "{rounded.lg}"
    padding: "14px"
---

# Design System: Chiffres

## Overview

**Creative North Star: "SBB Timetable & Clock"**

Adaptive Swiss monochrome precision anchored on the Chiffres app icon: cool alabaster in Light Mode, deep obsidian graphite in Dark Mode, crisp 0.5–1pt hairlines, tabular financial numerals, custom monochrome chrome, and **Swiss Vermilion** (`#D63B22` / `#F2573D`) strictly reserved as a fine precision touch (brand mark `=` key, active navigation rail dot, primary CTA button, smart alignment guides, and critical overdue alerts).

- **Mode:** Operate (native macOS 15+ primary desktop app + native iOS & iPadOS 18+ companion app).
- **Appearance:** Adaptive Light and Dark Mode backed by synchronized semantic tokens in `App/Sources/Theme/ChiffresTheme.swift` and `ChiffresIOS/Sources/Theme/ChiffresTheme.swift`.
- **UI Language:** Consistent English across all controls; generated PDF documents remain multilingual (FR / EN / DE).

## Colors

### Primary
- **Swiss Vermilion** (`vermilion` `#D63B22` / dark `#F2573D`): Fine precision accent ONLY — active rail dot, icon `=` key, primary CTA fill (`.chiffresPrimary`, ≥4.6:1 AA), smart alignment guides, and overdue alerts.

### Neutral
- **Navigation Rail** (`rail` `#EFEFF2` / dark `#141417`): Branded left navigation rail background.
- **Workspace Canvas** (`canvas` `#F6F6F8` / dark `#0E0E10`): Main workspace background behind elevated cards and paper sheets.
- **Elevated Surface** (`surface` `#FFFFFF` / dark `#19191D`): Elevated cards, editor sections, list panes, secondary buttons.
- **Subtle Surface** (`surface-subtle` `#ECECF0` / dark `#232329`): Quiet pills, hover fills, recessed controls.
- **Hairline** (`hairline` `#E2E2E7` / dark `#2A2A32`): 0.5–1pt precision Swiss borders and dividers.
- **Ink Hierarchy** (`ink-primary` `#111114` / `#F4F4F6`, `ink-secondary` `#5F606B` / `#9A9BA6`, `ink-tertiary` `#6C6D79` / `#868794`): High-contrast monochrome text hierarchy (≥4.6:1 AA).
- **Semantic Indicators** (`positive` `#168A52`, `warning` `#9A5B00`, `info` `#52535E`): Micro-dots on monochrome status pills; zero system blue.

**The One-Touch Vermilion Rule.** Swiss Vermilion appears at most once per workspace pane as a primary CTA and on micro-signals (active rail dot, overdue alert, smart guides). Never tint general controls or selection rows.

## Typography

- **Face:** System San Francisco (`SF Pro`) with disciplined weight hierarchy (`.semibold` / `.bold` for titles & totals, `.regular` / `.medium` for rows & fields).
- **Numerals:** `.monospacedDigit()` on every monetary figure, duration, invoice number, date, and millimeter readout so columns align cleanly like a Swiss timetable.

## Components

- **Custom Branded Monochrome Rail (`ContentView`):** 224pt adaptive rail (`ChiffresTheme.rail`), `ChiffresBrandMark` header, monochrome nav rows, elevated active pill with 6pt Swiss Vermilion station-clock dot, and quiet package footer.
- **Custom Button & Card Grammar (`ChiffresTheme.swift`):** Global `.tint(ChiffresTheme.inkPrimary)` + `.groupBoxStyle(.chiffres)` eliminates system blue and vermilion tint leakage. Explicit button hierarchy: `.chiffresPrimary`, `.chiffresSecondary`, `.chiffresGhost`, `.chiffresLink`.
- **Micro-Dot Status Pills (`StatusBadges.swift`):** Uniform monochrome pills (`surfaceSubtle` + hairline) carrying a 5.5pt semantic dot.
- **`ChiffresBrandMark`:** Vector SwiftUI mark mirroring the app icon (graphite casing, warm ivory bezel, 3×3 key grid, single Swiss Vermilion `=` key).

## Do's and Don'ts

### Do:
- **Do** use `.monospacedDigit()` on all financial figures, dates, durations, and millimeter coordinates.
- **Do** use `.focusEffectDisabled()` on custom interactive canvases so macOS system blue focus rings never appear.

### Don't:
- **Don't** introduce macOS system blue accents or rainbow status pills.
- **Don't** nest elevated cards inside cards.
