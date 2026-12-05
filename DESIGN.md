# Chiffres Design System

<!-- impeccable:design-schema 1 -->

## Visual World

Anchored directly on the Chiffres app icon (Braun/Swiss precision calculator): warm obsidian graphite in Dark Mode, archival Swiss paper in Light Mode, crisp hairline dividers, tabular financial numerals, and a single **Swiss Vermilion** accent (`#E54328` / `#F2573D`) echoing the icon's solitary `=` key.

## Mode & Platform

- **Mode:** Operate (native iOS & iPadOS 18+ SwiftUI companion app, alongside native macOS 15+ primary app).
- **Appearance:** Adaptive Dark and Light Mode — both first-class, backed by semantic tokens in `ChiffresIOS/Sources/Theme/ChiffresTheme.swift`.
- **UI Language:** Consistent English across all controls and labels; generated PDF documents remain multilingual (FR / EN / DE).

## Color Tokens

| Token | Light Mode | Dark Mode | Role |
|---|---|---|---|
| `ChiffresTheme.vermilion` | `#E54328` | `#F2573D` | Global app tint, primary CTA, active tab, active filter pills, icon `=` key |
| `ChiffresTheme.canvas` | `#F5F4F0` | `#111214` | Main screen background (warm archival paper / deep Braun graphite) |
| `ChiffresTheme.surface` | `#FFFFFF` | `#1B1D21` | Primary cards, grouped list rows, secondary action buttons |
| `ChiffresTheme.surfaceSubtle` | `#EBE9E3` | `#25282E` | Quiet pills, fiscal year badge, subtle nested controls |
| `ChiffresTheme.hairline` | `#E2DFD7` | `#2D3038` | 0.5 pt precision Swiss borders and dividers |
| `ChiffresTheme.positive` | `#168A52` | `#34C77B` | Revenue, Paid invoices, Billed time entries, Swiss QR confirmation |
| `ChiffresTheme.warning` | `#C67A00` | `#F5A623` | Needs Review receipts, Partially Paid invoices |
| `ChiffresTheme.critical` | `#C92A2A` | `#FF5B5B` | Overdue invoices, destructive actions |
| `ChiffresTheme.info` | `#3B5B8A` | `#7CA6E8` | Sent invoices, Unbilled time indicator |

## Typography

- **Face:** System San Francisco (`SF Pro`) using Dynamic Type text styles (`.largeTitle` through `.caption2`).
- **Numerals:** `.monospacedDigit()` on every monetary figure, duration, invoice number, and date so columns align cleanly like a Swiss ledger.

## Signature Components

- **`ChiffresBrandMark`:** Vector SwiftUI mark mirroring the app icon (dark graphite casing, warm ivory bezel and 3×3 key grid, single Swiss Vermilion `=` key), used in Onboarding and Settings.
- **Swiss Ledger Summary Card (`IOSDashboardView`):** Replaces equal-weight metric tiles with a single authoritative **Net Profit** figure, a 4 pt proportional Revenue-vs-Expenses bar, and a hairline-divided 3-column breakdown (**Revenue**, **Expenses**, **Unbilled**).
- **Tactile Action Dock:** Full-width 48 pt+ touch-target action bar (`Scan Receipt` in vermilion, `Log Time` and `Import PDF` on hairline-bordered surfaces).
- **Native HIG Controls:** Standard `TabView`, `NavigationStack`, `List`, `Form`, `Picker`, and `.buttonStyle(.plain)` on custom interactive rows to prevent accidental tint leakage onto row text.
