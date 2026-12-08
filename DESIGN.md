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

<!-- impeccable:design-map -->
Name: Chiffres
Colors: primary: vermilion #D63B22; neutral: canvas #F6F6F8; neutral: ink-primary #111114
Fonts: SF Pro (title, body, label)
Spacing: xs 4px, sm 8px, md 12px, lg 16px
Radius: sm 7px, md 8px, lg 12px
North Star: "SBB Timetable & Clock"
Rules:
- The One-Touch Vermilion Rule. Swiss Vermilion appears at most once per workspace pane as a primary CTA and on micro-signals (active rail dot, overdue alert, smart guides).
Don't:
- Don't introduce macOS system blue accents or rainbow status pills.
- Don't nest elevated cards inside cards.
Do:
- Do use `.monospacedDigit()` on all financial figures, dates, durations, and millimeter coordinates.
- Do use `.focusEffectDisabled()` on custom interactive canvases so macOS system blue focus rings never appear.
Map: App/Sources/Theme/ChiffresTheme.swift
Map: ChiffresIOS/Sources/Theme/ChiffresTheme.swift
Full: .impeccable/design-full.md (read a section when you need its detail)
