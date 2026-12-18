# Chiffres

Native macOS (Swift 6 / SwiftUI) freelance administration app for Swiss solo freelancers: estimates, invoices, time tracking, vouchers and a cash-basis ledger (**Grand Livre**). It can import an existing **GrandTotal** database.

All data stays on your Mac, in a portable `.chiffres` package you control.

## Install

1. Download the latest `Chiffres-<version>.dmg` from the [Helvet Releases page](https://github.com/jminguely/helvet/releases).
2. Open it and drag **Chiffres** to **Applications**.

Requires macOS 15 or later (Apple Silicon and Intel).

### Updates

Chiffres updates itself, powered by [Sparkle](https://sparkle-project.org):

- It checks for a new version **once a day**, downloads it in the background and installs it **when you quit** the app. A **Restart to Update** button appears in the sidebar if you would rather update right away.
- **Chiffres → Check for Updates…** checks on demand. Preferences live under **Settings → Software Updates**.
- Updates are verified with an EdDSA signature and Apple notarization.
- Before every update Chiffres saves a snapshot of your package in `backups/` (`chiffres-pre-update-*.sqlite`, last 5 kept).

## Features

- **Portable `.chiffres` package**: one self-contained folder (`chiffres.sqlite` in atomic `DELETE` journal mode, rolling 14-day backups, vector `assets/`, frozen `pdfs/`) that is safe in `~/Documents/Work/` or iCloud Drive.
- **Idempotent GrandTotal import**: replays `.grandtotal` event logs with a dry-run preview, protection for locally edited records, extraction of logo/signature assets and frozen historical PDFs, and post-import total verification.
- **Estimates & invoices**: line items (`Cost`, nested `Group`, `Title`, `SubTotal`, percentage discounts/surcharges, `Note`, `PageBreak`, `Catalog`), full or deposit estimate conversion, payment logging, soft-locking with audited unlock, multi-currency (`CHF`, `EUR`), Swiss VAT toggle, and per-document `FR` / `EN` / `DE` localization.
- **Layout editor & native PDF engine**: Swiss minimalist templates, live multi-page A4 preview, SIX SPC 0200 Swiss QR-bill with Swiss Cross, signature block and 2-column terms annex.
- **Dashboard & recurring**: pending/overdue invoices, estimate pipeline, YTD income vs. expenses with a year-over-year chart, unbilled time, upcoming renewals, top clients, and recurring templates with `{YYYY}` tokens.
- **Revenue analytics**: cash-basis HT revenue by year, client, or custom date range, with VAT/TTC breakdown, invoiced and outstanding comparisons, historical CHF conversion, interactive charts, payment drill-down, pagination, and CSV export.
- **Time log**: flexible duration entry (`1:30`, `1h30`, `45m`, `1.5`) and one-click conversion of unbilled entries into grouped hourly invoice lines.
- **Vouchers & read-only Stripe sync**: manual and Stripe-paid gift vouchers, custom A4/A5/A6/DL voucher layouts, and succeeded `PaymentIntents` pulled with a **read-only** restricted API key stored in the macOS Keychain.
- **Expenses, Receipts & Grand Livre**: cash-basis ledger with custom categories, PDF/image receipt attachments (`receipts/<YYYY>/`), *Needs Review* inbox, CSV import, yearly Grand Livre / income statement (PDF + CSV) and one-click fiscal-year export including `<YYYY>/Receipts/`.
- **iOS & iPadOS Companion (`ChiffresIOS` + Share Extension)**: connects to your portable `.chiffres` package in iCloud Drive via read-only SQLite + conflict-free append-only `inbox/` events. Scan paper receipts or Swiss QR-bills with on-device Vision OCR/QR extraction, import PDFs from Files/Mail/WhatsApp via the Share Extension, browse & share invoice/estimate PDFs, log payments, and check YTD KPIs on iPhone & iPad.

## Build from source

Requirements: macOS 15+, Xcode 16+ (Swift 6), [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
make install        # run tests, build Release, install to /Applications, launch
make install-fast   # same, skipping tests
make test           # run the ChiffresKit test suite
make dev            # generate the Xcode project and open it
make branding       # regenerate app icon / brand assets
```

`scripts/install.sh` accepts `--skip-tests`, `--debug`, `--no-launch` and `--dest <dir>`. Local builds are ad-hoc signed; they are for development only.

### Tests

`make test` runs self-contained unit tests. Two integration tests that replay a real GrandTotal database are skipped unless you point them at one:

```bash
CHIFFRES_LIVE_GT_PATH=/path/to/GT.grandtotal make test
```

## Project layout

| Path | Content |
| --- | --- |
| `App/` | SwiftUI app target (views, `AppState`, `UpdateController`) |
| `Packages/ChiffresKit/` | `ChiffresCore` (models, SQLite via GRDB, accounting), `ChiffresPDF` (rendering, Swiss QR), `ChiffresMigration` (GrandTotal import) |
| `scripts/` | build, install and release tooling |
| `docs/RELEASING.md` | how to publish a new version |
| `project.yml` | XcodeGen project definition (single source of truth for version numbers) |

## Releasing (maintainers)

```bash
make release-check          # verify signing, notarization, Sparkle key, GitHub access
make release BUMP=patch     # or minor / major, or VERSION=1.2.0
```

See [docs/RELEASING.md](docs/RELEASING.md) for the one-time setup and the full pipeline.
