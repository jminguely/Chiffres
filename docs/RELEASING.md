# Releasing Chiffres

macOS releases are cut locally with one command and published to the shared public
`jminguely/helvet` distribution repository. Signing keys never leave your Mac.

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
7. Signs the ZIP with the Sparkle EdDSA key and prepends the release to `chiffres.xml` (history is carried over from the rolling `appcasts` release).
8. Commits the version bump and pushes the local source tag `v<version>` to `jminguely/Chiffres`.
9. Creates `chiffres-v<version>` on `jminguely/helvet` with the DMG and ZIP (`--latest=false`), then uploads `chiffres.xml` to the rolling `appcasts` prerelease.

Release notes are generated from commit subjects since the last tag (`chore`, `docs`, `ci` and `test` commits are left out) and shown for confirmation before anything is published.

## One-time setup

1. **Apple Developer Program** membership and a **Developer ID Application** certificate in your login keychain (Xcode → Settings → Accounts → Manage Certificates, or developer.apple.com).
2. **Notarization credentials** stored in the keychain, using an [app-specific password](https://account.apple.com):
   ```bash
   xcrun notarytool store-credentials helvet-notary --apple-id you@example.com --team-id TEAMID
   ```
3. **Sparkle EdDSA key.** The public key is committed as `SUPublicEDKey` in `project.yml`; the private key lives in your login keychain (account `ch.minguely.Chiffres`).
   - **Back it up**: `DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys --account ch.minguely.Chiffres -x ~/sparkle-private-key` and store the file somewhere safe (password manager). If the key is lost, existing installs can no longer be updated automatically and must reinstall manually.
   - Restore on another Mac with `generate_keys --account ch.minguely.Chiffres -f <file>`.
4. **Public distribution repository.** The updater downloads from GitHub Releases without credentials, so `jminguely/helvet` must be public:
   ```bash
   gh repo edit jminguely/helvet --visibility public --accept-visibility-change-consequences
   ```
5. `gh auth login`.

`make release-check` verifies all of the above.

## How updates reach users

`Info.plist` points Sparkle at `https://github.com/jminguely/helvet/releases/download/appcasts/chiffres.xml`. That rolling asset is updated after each Chiffres release; the source repository keeps tags `v<version>`, while binaries and appcasts live in the shared distribution repository.

Installed apps check daily, verify the EdDSA signature and the Apple signature, download in the background and install on quit.

### One-time migration from the old feed

Existing installs running Chiffres **1.6.7 or older** still request the old URL:
`https://github.com/jminguely/Chiffres/releases/latest/download/appcast.xml`.

Before making `jminguely/Chiffres` private:

1. Publish the first migration release normally on `jminguely/helvet`.
2. Take the generated `dist/<version>/chiffres.xml`; its newest enclosure points to the ZIP in `chiffres-v<version>` on `jminguely/helvet`.
3. Upload that same feed under the legacy filename `appcast.xml` to the latest public release in `jminguely/Chiffres`:
   ```bash
   cp dist/<version>/chiffres.xml dist/<version>/appcast.xml
   LEGACY_TAG="$(gh release view --repo jminguely/Chiffres --json tagName -q .tagName)"
   gh release upload "$LEGACY_TAG" dist/<version>/appcast.xml \
     --repo jminguely/Chiffres --clobber
   ```
4. Confirm that an existing install discovers the migration release.
5. Only then make the source repository private. Do not remove or change the Sparkle EdDSA key.

## Pulling a bad release

Mark the per-app release on `jminguely/helvet` as a draft or delete it, then remove or correct its item in the rolling `chiffres.xml`. Publish a fixed version with a higher build number (builds that already installed the bad version will move forward on the next check).

## Troubleshooting

- **Notarization rejected**: `xcrun notarytool log <submission-id> --keychain-profile helvet-notary`.
- **Build log**: `dist/<version>/build.log`.
- **Test an update locally**: install an older release, publish a newer one, then use *Chiffres → Check for Updates…*.

---

# Releasing Chiffres iOS (TestFlight)

iOS builds are distributed to friends via **TestFlight** (external testers invited by email). Releases are cut locally with one command, independently from macOS releases:

```bash
make release-ios-check    # preflight: verifies App Store Connect API key & prerequisites
make release-ios          # test → bump build → archive → upload to TestFlight → commit & push
make release-ios-dry      # archive locally into dist/ without uploading or committing
```

Options for `make release-ios`: `YES=1` to skip the confirmation prompt, `SKIP_TESTS=1` to skip `swift test`.

## Versioning

`make release-ios` keeps the current `MARKETING_VERSION` (shared with macOS) and automatically increments `CURRENT_PROJECT_VERSION` across `project.yml` (keeping `ChiffresIOS` and `ChiffresShareExtension` in sync), then commits and pushes the bump to `main` (without creating a git tag or GitHub Release).

`ITSAppUsesNonExemptEncryption` is set to `false` in `project.yml`, so builds skip the manual export compliance prompt in App Store Connect.

## One-time setup (Apple / App Store Connect)

1. **Create the iOS App in App Store Connect** (https://appstoreconnect.apple.com/apps):
   - Platform: **iOS**
   - Bundle ID: `ch.minguely.Chiffres.ios` (automatic signing registers `ch.minguely.Chiffres.ios`, `ch.minguely.Chiffres.ios.ShareExtension`, and App Group `group.ch.minguely.Chiffres` on your team `7Q735N778K`).
2. **Create an App Store Connect API Key**:
   - Open *Users and Access → Integrations → App Store Connect API* (https://appstoreconnect.apple.com/access/integrations/api).
   - Generate a key with the **App Manager** role.
   - Download `AuthKey_<KEY_ID>.p8` (can only be downloaded once) and store it locally:
     ```bash
     mkdir -p ~/.appstoreconnect/private_keys
     mv ~/Downloads/AuthKey_<KEY_ID>.p8 ~/.appstoreconnect/private_keys/
     chmod 600 ~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8
     ```
   - Save the Key ID and Issuer ID in `~/.appstoreconnect/chiffres.env` (never committed):
     ```bash
     cat > ~/.appstoreconnect/chiffres.env <<'EOF'
     ASC_KEY_ID=<YOUR_KEY_ID>
     ASC_ISSUER_ID=<YOUR_ISSUER_ID>
     EOF
     chmod 600 ~/.appstoreconnect/chiffres.env
     ```
3. **Verify**: run `make release-ios-check`.
4. **Invite friends on TestFlight** (after the first `make release-ios` finishes processing):
   - In App Store Connect → **TestFlight → External Testing**, create a group (e.g. *Amis*) and add your friends' emails.
   - Fill in the Beta App Information (contact email + short description of what to test) and submit the first build of each new `MARKETING_VERSION` for **Beta App Review** (typically < 24h; subsequent builds of the same version are usually approved almost immediately).
   - Builds expire after **90 days** — run `make release-ios` before expiry to push a fresh build automatically to testers.
