# Product

<!-- impeccable:product-schema 1 -->

## Platform

ios

## Users

Swiss solo freelancers (the author included) doing their own admin on a Mac: quoting, invoicing, tracking time, logging payments and expenses. Sessions are short and task-driven, usually at a desk.

## Product Purpose

Chiffres is a freelance administration app: estimates, invoices, time log, vouchers, expenses and a cash-basis ledger (Grand Livre). It exists so a freelancer can run the paperwork without a cloud subscription and hand clean numbers to their accountant. Success is a correct, well-formatted document sent quickly, and a trustworthy year-end export.

## Positioning

Local-first, Swiss-specific alternative to cloud invoicing tools, and a successor path for GrandTotal users (it imports existing GrandTotal databases). All data lives in a portable `.chiffres` package the user controls.

## Operating Context

- Native Apple platforms: macOS 15+ SwiftUI primary desktop app (`Chiffres`) plus iOS/iPadOS 18+ companion app (`ChiffresIOS`) with Share Extension (`ChiffresShareExtension`), sharing `ChiffresCore` and `ChiffresPDF`.
- Documents are produced as A4 PDFs with a SIX Swiss QR-bill, per-document language (FR / EN / DE) and currency (CHF, EUR).
- The editor sits beside a live PDF preview; sent documents are soft-locked with an audited unlock.
- Data is stored in a `.chiffres` folder (SQLite, backups, assets, frozen PDFs), possibly in iCloud Drive.
- Updates ship via Sparkle; Stripe is synced read-only.

## Capabilities and Constraints

- Estimates and invoices with line items (cost, group, title, subtotal, percentage discount/surcharge, note, page break, catalog), deposit conversion, payment logging, Swiss VAT toggle.
- Layout editor, vouchers, dashboard, recurring templates, time log, expenses, Grand Livre exports.
- macOS Revenue analytics with cash-basis HT/TTC totals, invoice comparisons, client/date filters, historical CHF conversion, drill-down, paginated payments and CSV export.
- Constraints to preserve: local-first storage, GrandTotal compatibility, Swiss conventions (TVA, QR-bill, CHF formatting), FR/EN/DE document languages.
- The app UI itself is in English while documents are multilingual.
- iOS/iPadOS companion scope: receipt scanning (camera + PDF/photo import + Share Extension + on-device Swiss QR-bill/OCR prefill), expense review, invoice/estimate browsing & PDF sharing, quick payment logging, and YTD dashboard via read-only SQLite + conflict-free append-only `.chiffres/inbox/`.

## Evidence on Hand

README.md describes real features. No customer testimonials, benchmarks or pricing exist; do not invent them.

## Product Principles

- Correct numbers first: totals, VAT and currency must always be visible and trustworthy.
- Show what is needed for the task at hand; keep rarely changed settings one step away.
- The user owns their data; nothing should imply a cloud dependency.
- Respect macOS conventions and keyboard use over novelty.
- Swiss formatting and multilingual output are core, not add-ons.

## Accessibility & Inclusion

No special standard established; follow standard macOS accessibility (Dynamic labels, VoiceOver, light and dark mode).
