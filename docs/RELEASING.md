# Releasing Chiffres

Releases are cut locally with one command. Signing keys never leave your Mac.

```bash
make release-check            # preflight: shows what is still missing
make release BUMP=patch       # 1.0.0 → 1.0.1   (minor: 1.1.0, major: 2.0.0)
make release VERSION=1.2.0    # explicit version
make release-dry BUMP=patch   # build + sign + notarize into dist/, no tag/upload
```

Options for `make release`: `NOTES="…"` or `NOTES_FILE=path` to override the generated notes, `YES=1` to skip the confirmation prompt.

## Choosing the version

Use [semantic versioning](https://semver.org): **patch** for fixes and polish, **minor** for new user-facing features, **major** for big overhauls. The build number (`CFBundleVersion`, which Sparkle compares) is incremented automatically on every release.

## What the pipeline does

1. Preflight (`scripts/release-check.sh`), clean working tree on `main`, in sync with `origin`.
2. Runs the test suite.
3. Bumps `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` in `project.yml`.
4. Builds a universal (arm64 + x86_64) Release with Hardened Runtime, signed with your *Developer ID Application* certificate.
5. Notarizes and staples the app, then zips it (`Chiffres-<v>.zip`, used by the updater).
6. Builds, signs, notarizes and staples `Chiffres-<v>.dmg` (used for first installs).
7. Signs the zip with the Sparkle EdDSA key and prepends the release to `appcast.xml` (history is carried over from the previous release).
8. Commits the version bump, tags `v<version>`, pushes, and creates the GitHub Release with the DMG, ZIP and `appcast.xml`.

Release notes are generated from commit subjects since the last tag (`chore`, `docs`, `ci` and `test` commits are left out) and shown for confirmation before anything is published.

## One-time setup

1. **Apple Developer Program** membership and a **Developer ID Application** certificate in your login keychain (Xcode → Settings → Accounts → Manage Certificates, or developer.apple.com).
2. **Notarization credentials** stored in the keychain, using an [app-specific password](https://account.apple.com):
   ```bash
   xcrun notarytool store-credentials chiffres-notary --apple-id you@example.com --team-id TEAMID
   ```
3. **Sparkle EdDSA key.** The public key is committed as `SUPublicEDKey` in `project.yml`; the private key lives in your login keychain (account `ch.minguely.Chiffres`).
   - **Back it up**: `DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys --account ch.minguely.Chiffres -x ~/sparkle-private-key` and store the file somewhere safe (password manager). If the key is lost, existing installs can no longer be updated automatically and must reinstall manually.
   - Restore on another Mac with `generate_keys --account ch.minguely.Chiffres -f <file>`.
4. **Public repository.** The updater downloads from GitHub Releases without credentials, so the repository must be public:
   ```bash
   gh repo edit jminguely/Chiffres --visibility public --accept-visibility-change-consequences
   ```
5. `gh auth login`.

`make release-check` verifies all of the above.

## How updates reach users

`Info.plist` points Sparkle at `https://github.com/jminguely/Chiffres/releases/latest/download/appcast.xml`. Because every release uploads a full `appcast.xml`, the *latest* release always serves the complete history. Installed apps check daily, verify the EdDSA signature and the Apple signature, download in the background and install on quit.

## Pulling a bad release

Mark the GitHub Release as a draft or delete it: `releases/latest` then resolves to the previous release, whose appcast no longer lists the bad version. Publish a fixed version with a higher number (builds that already installed it will move forward on the next check).

## Troubleshooting

- **Notarization rejected**: `xcrun notarytool log <submission-id> --keychain-profile chiffres-notary`.
- **Build log**: `dist/<version>/build.log`.
- **Test an update locally**: install an older release, publish a newer one, then use *Chiffres → Check for Updates…*.
