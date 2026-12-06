# Chiffres Design System

<!-- impeccable:design-schema 1 -->

## Visual World

**SBB Timetable & Clock** — adaptive Swiss monochrome precision anchored on the Chiffres app icon: cool alabaster in Light Mode, deep obsidian graphite in Dark Mode, crisp 0.5–1pt hairlines, tabular financial numerals, custom monochrome chrome, and **Swiss Vermilion** (`#D63B22` / `#F2573D`) strictly reserved as a fine precision touch (brand mark `=` key, active navigation rail dot, primary CTA button, and critical overdue alerts).

## Mode & Platform

- **Mode:** Operate (native macOS 15+ primary desktop app with custom branded monochrome chrome, alongside native iOS & iPadOS 18+ SwiftUI companion app).
- **Appearance:** Adaptive Light and Dark Mode — both first-class, backed by synchronized semantic tokens in `App/Sources/Theme/ChiffresTheme.swift` and `ChiffresIOS/Sources/Theme/ChiffresTheme.swift`.
- **UI Language:** Consistent English across all controls and labels; generated PDF documents remain multilingual (FR / EN / DE).

## Color Tokens

| Token | Light Mode | Dark Mode | Role |
|---|---|---|---|
| `ChiffresTheme.vermilion` | `#D63B22` | `#F2573D` | Fine precision accent ONLY: active rail dot, icon `=` key, overdue alerts |
| `ChiffresTheme.vermilionFill` | `#D63B22` | `#D63B22` | High-contrast white-text primary CTA fill (`.chiffresPrimary`, ≥4.6:1 AA) |
| `ChiffresTheme.vermilionHover` | `#BF321B` | `#C9341C` | Primary CTA hover / pressed state |
| `ChiffresTheme.rail` | `#EFEFF2` | `#141417` | Branded custom left navigation rail background |
| `ChiffresTheme.canvas` | `#F6F6F8` | `#0E0E10` | Main workspace canvas behind elevated cards |
| `ChiffresTheme.surface` | `#FFFFFF` | `#19191D` | Elevated cards, editor sections, list panes, secondary buttons |
| `ChiffresTheme.surfaceSubtle` | `#ECECF0` | `#232329` | Quiet pills, hover fills, recessed controls |
| `ChiffresTheme.selection` | `#FFFFFF` | `#282830` | Active navigation rail pill (elevated monochrome, zero system blue) |
| `ChiffresTheme.listSelection` | `#EAEAEF` | `#282830` | Active row selection in document & client lists |
| `ChiffresTheme.hairline` | `#E2E2E7` | `#2A2A32` | 0.5–1pt precision Swiss borders and dividers |
| `ChiffresTheme.inkPrimary` | `#111114` | `#F4F4F6` | Primary headings, body copy, tabular figures, monochrome links |
| `ChiffresTheme.inkSecondary` | `#5F606B` | `#9A9BA6` | Secondary labels, client names, toolbar metadata |
| `ChiffresTheme.inkTertiary` | `#6C6D79` | `#868794` | Section headers, quiet dates, subtle icons (≥4.6:1 AA) |
| `ChiffresTheme.positive` | `#168A52` | `#34C77B` | 5.5pt status dot on Paid/Redeemed pills, positive financial deltas |
| `ChiffresTheme.warning` | `#9A5B00` | `#E5A024` | 5.5pt status dot on Needs Review / Partially Paid / Declined pills |
| `ChiffresTheme.critical` | `#D63B22` | `#F2573D` | Unified with Swiss Vermilion for Overdue invoices & Rejected vouchers |
| `ChiffresTheme.info` | `#52535E` | `#A1A2AE` | Monochrome slate for Sent / Issued / Unbilled indicators (zero system blue) |

## Typography

- **Face:** System San Francisco (`SF Pro`) with disciplined weight hierarchy (`.semibold` / `.bold` for titles & totals, `.regular` / `.medium` for rows & fields).
- **Numerals:** `.monospacedDigit()` on every monetary figure, duration, invoice number, and date so columns align cleanly like a Swiss timetable.

## Signature Components

- **Custom Branded Monochrome Rail (`ContentView`):** Replaces stock macOS `NavigationSplitView` blue selection with a 224pt adaptive rail (`ChiffresTheme.rail`), `ChiffresBrandMark` header, monochrome nav rows, an elevated monochrome active pill with a 6pt Swiss Vermilion station-clock dot, and a quiet package footer.
- **Custom Button & Card Grammar (`ChiffresTheme.swift`):** Global `.tint(ChiffresTheme.inkPrimary)` + `.groupBoxStyle(.chiffres)` eliminates system blue and vermilion tint leakage. Explicit button hierarchy: `.chiffresPrimary` (vermilion, once per workspace), `.chiffresSecondary` (monochrome surface + hairline), `.chiffresGhost` (icon/toolbar actions), and `.chiffresLink` (monochrome text with vermilion hover).
- **Micro-Dot Status Pills (`StatusBadges.swift`):** Replaces rainbow status pills with uniform monochrome pills (`surfaceSubtle` + hairline) carrying a 5.5pt semantic dot; only Overdue / Rejected states carry a vermilion tint.
- **`ChiffresBrandMark`:** Vector SwiftUI mark mirroring the app icon (graphite casing, warm ivory bezel and 3×3 key grid, single Swiss Vermilion `=` key), shared across macOS rail header, iOS Onboarding, and Settings.
