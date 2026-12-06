---
version: 1
slug: "app-sources-contentview-swift"
primary_target: "App/Sources/ContentView.swift"
related_targets: ["App/Sources/Theme/ChiffresTheme.swift","App/Sources/Components/StatusBadges.swift","ChiffresIOS/Sources/Theme/ChiffresTheme.swift"]
---

# Surface Brief — Chiffres macOS Workspace

- **Scope:** macOS primary app (`App/Sources`) + shared design tokens synced to `ChiffresIOS/Sources/Theme/ChiffresTheme.swift` and `DESIGN.md`.
- **Mode:** Operate (adaptive Light & Dark Mode, native SwiftUI macOS 15+ with custom branded chrome).
- **Audience & Task:** Swiss solo freelancer running quoting, invoicing, time tracking, expenses, and Grand Livre at a Mac desk in daylight or evening light.
- **Constraints:** Preserve all working behavior, keyboard shortcuts, PDF live preview, and native data-entry speed; eliminate macOS system blue and global vermilion tint leakage across secondary buttons, toggles, and links.

## Direction contract

THESIS: A Swiss precision billing workspace styled like an SBB timetable and station clock—strictly monochrome neutral surfaces, crisp ink hierarchy, and custom branded navigation chrome—refusing both macOS system-blue stock chrome and rainbow status clutter.

OWN-WORLD: Adaptive monochrome palette (`#F4F4F6` cool-alabaster canvas / `#FFFFFF` elevated cards / `#ECECEF` subtle rail in Light Mode; `#111113` obsidian canvas / `#1A1A1E` elevated cards / `#161619` rail in Dark Mode) with 0.5pt–1pt neutral hairlines (`#E2E2E6` / `#2A2A30`), deep ink (`#111113` / `#F4F4F6`), strictly monochrome secondary buttons/inputs/toggles, quiet neutral micro-dot status pills, and Swiss Vermilion (`#E54328` / `#F2573D`) reserved solely for the active sidebar indicator, primary CTA button, brand mark `=` key, and critical overdue alerts.

STORY: The freelancer immediately sees where they are, scans tabular CHF figures without color noise, spots overdue items or primary actions in a single glance, and edits documents beside a crisp A4 PDF preview with quiet confidence.

FIRST VIEWPORT: Custom branded left navigation rail (224pt, subtle neutral contrast against the canvas, Chiffres monochrome+vermilion header mark, monochrome nav rows with a crisp vermilion indicator dot/pill on the active section, compact package footer) beside a softly tinted canvas hosting elevated monochrome list/editor/dashboard cards, tabular figures, and a single vermilion primary CTA (`+ New` / `Save`) per workspace.

FORM: SBB Timetable & Clock (position 1 of 7, IMPECCABLE'S PICK), seed:0ce9d4a052b5b39e.

FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance.
