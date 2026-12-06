#!/usr/bin/env bash
set -euo pipefail

# Chiffres iOS — one-command TestFlight release:
#   test → bump build number → archive (iOS) → upload to App Store Connect → commit & push build bump.
#
#   ./scripts/release-ios.sh
#   Options:
#     --yes           skip the confirmation prompt
#     --skip-tests    skip `swift test`
#     --no-publish    archive into dist/ without uploading to TestFlight or committing/pushing
#
# One-time setup & details: docs/RELEASING.md

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_common.sh"

ASSUME_YES=0; RUN_TESTS=1; PUBLISH=1

while [[ $# -gt 0 ]]; do
  case "$1" in
    --yes) ASSUME_YES=1; shift ;;
    --skip-tests) RUN_TESTS=0; shift ;;
    --no-publish) PUBLISH=0; shift ;;
    -h|--help) sed -n '3,13p' "$0"; exit 0 ;;
    *) die "Unknown option: $1" ;;
  esac
done

cd "$REPO_ROOT"
load_asc_config

# --- 1. Preflight ------------------------------------------------------------------------------
if [[ "$PUBLISH" -eq 1 ]]; then
  "$SCRIPT_DIR/release-ios-check.sh"
  [[ -z "$(git status --porcelain)" ]] || die "Working tree is not clean. Commit or stash changes first."
  [[ "$(git rev-parse --abbrev-ref HEAD)" == "main" ]] || die "Releases must be cut from the main branch."
  git fetch origin main --quiet
  [[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || die "main is not in sync with origin/main (pull/push first)."
else
  command -v xcodegen >/dev/null || die "xcodegen not found"
  command -v xcodebuild >/dev/null || die "xcodebuild not found"
fi

TEAM_ID="$(project_setting DEVELOPMENT_TEAM)"
[[ -n "$TEAM_ID" ]] || die "Could not read DEVELOPMENT_TEAM from project.yml"

# --- 2. Version & Build ------------------------------------------------------------------------
VERSION="$(project_setting MARKETING_VERSION)"
CUR_BUILD="$(project_setting CURRENT_PROJECT_VERSION)"
[[ -n "$VERSION" && -n "$CUR_BUILD" ]] || die "Could not read version/build from project.yml"
BUILD=$((CUR_BUILD + 1))

info "Releasing $APP_NAME iOS $VERSION (build $CUR_BUILD → $BUILD) to TestFlight"
if [[ "$ASSUME_YES" -ne 1 ]]; then
  read -r -p "Proceed with iOS TestFlight build $VERSION ($BUILD)? [y/N] " ANSWER
  [[ "$ANSWER" =~ ^[Yy]$ ]] || die "Aborted."
fi

DIST="$REPO_ROOT/dist/ios-$VERSION-$BUILD"
rm -rf "$DIST"; mkdir -p "$DIST"

# --- 3. Tests ----------------------------------------------------------------------------------
if [[ "$RUN_TESTS" -eq 1 ]]; then
  info "[1/5] Running ChiffresKit tests..."
  (cd Packages/ChiffresKit && swift test)
else
  info "[1/5] Skipping tests"
fi

# --- 4. Bump build number & regenerate project -------------------------------------------------
info "[2/5] Bumping build number ($CUR_BUILD → $BUILD) in project.yml..."
PROJECT_YML_BAK="$DIST/.project.yml.bak"
cp project.yml "$PROJECT_YML_BAK"
restore_project_yml() {
  if [[ -f "$PROJECT_YML_BAK" ]]; then
    cp "$PROJECT_YML_BAK" project.yml
    rm -f "$PROJECT_YML_BAK"
    xcodegen generate >/dev/null 2>&1 || true
  fi
}
trap restore_project_yml EXIT

sed -i '' -E "s/^([[:space:]]*CURRENT_PROJECT_VERSION:).*/\1 \"$BUILD\"/" project.yml
xcodegen generate >/dev/null

# --- 5. Archive --------------------------------------------------------------------------------
info "[3/5] Archiving $IOS_SCHEME (Release, iOS)..."
ARCHIVE_PATH="$DIST/$IOS_SCHEME.xcarchive"
ARCHIVE_LOG="$DIST/archive.log"

ASC_AUTH_ARGS=()
if [[ -n "$ASC_KEY_ID" && -n "$ASC_ISSUER_ID" && -f "$ASC_KEY_PATH" ]]; then
  ASC_AUTH_ARGS=(
    -allowProvisioningUpdates
    -authenticationKeyPath "$ASC_KEY_PATH"
    -authenticationKeyID "$ASC_KEY_ID"
    -authenticationKeyIssuerID "$ASC_ISSUER_ID"
  )
fi

if ! xcodebuild \
  -project Chiffres.xcodeproj -scheme "$IOS_SCHEME" -configuration Release \
  -destination "generic/platform=iOS" -derivedDataPath "$DERIVED_DATA" \
  -archivePath "$ARCHIVE_PATH" \
  ${ASC_AUTH_ARGS[@]+"${ASC_AUTH_ARGS[@]}"} \
  archive >"$ARCHIVE_LOG" 2>&1; then
  grep -E "error:|ARCHIVE FAILED" "$ARCHIVE_LOG" | tail -n 30 >&2 || tail -n 30 "$ARCHIVE_LOG" >&2
  die "Archive failed (log: $ARCHIVE_LOG)"
fi
ok "Archived $ARCHIVE_PATH"

# --- 6. Export / Upload to App Store Connect ---------------------------------------------------
EXPORT_PLIST="$DIST/ExportOptions.plist"
EXPORT_DEST="upload"
[[ "$PUBLISH" -ne 1 ]] && EXPORT_DEST="export"

cat >"$EXPORT_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key>
	<string>app-store-connect</string>
	<key>destination</key>
	<string>${EXPORT_DEST}</string>
	<key>teamID</key>
	<string>${TEAM_ID}</string>
	<key>signingStyle</key>
	<string>automatic</string>
	<key>stripSwiftSymbols</key>
	<true/>
	<key>uploadSymbols</key>
	<true/>
	<key>manageAppVersionAndBuildNumber</key>
	<false/>
</dict>
</plist>
EOF

if [[ "$PUBLISH" -ne 1 ]]; then
  if [[ ${#ASC_AUTH_ARGS[@]} -gt 0 ]]; then
    info "[4/5] Exporting IPA locally (dry-run, no upload)..."
    EXPORT_LOG="$DIST/export.log"
    if ! xcodebuild -exportArchive \
      -archivePath "$ARCHIVE_PATH" \
      -exportOptionsPlist "$EXPORT_PLIST" \
      -exportPath "$DIST/export" \
      ${ASC_AUTH_ARGS[@]+"${ASC_AUTH_ARGS[@]}"} >"$EXPORT_LOG" 2>&1; then
      grep -E "error:|EXPORT FAILED" "$EXPORT_LOG" | tail -n 30 >&2 || tail -n 30 "$EXPORT_LOG" >&2
      die "Export failed (log: $EXPORT_LOG)"
    fi
    ok "Exported IPA to $DIST/export"
  else
    info "[4/5] Skipping IPA export in dry-run (App Store Connect API key not configured yet)"
  fi
  restore_project_yml
  ok "Dry-run complete (not published). Artifacts in $DIST"
  exit 0
fi

info "[4/5] Uploading to App Store Connect / TestFlight..."
EXPORT_LOG="$DIST/upload.log"
if ! xcodebuild -exportArchive \
  -archivePath "$ARCHIVE_PATH" \
  -exportOptionsPlist "$EXPORT_PLIST" \
  ${ASC_AUTH_ARGS[@]+"${ASC_AUTH_ARGS[@]}"} >"$EXPORT_LOG" 2>&1; then
  grep -E "error:|EXPORT FAILED" "$EXPORT_LOG" | tail -n 30 >&2 || tail -n 30 "$EXPORT_LOG" >&2
  die "Upload failed (log: $EXPORT_LOG)"
fi
ok "Uploaded $APP_NAME iOS $VERSION ($BUILD) to App Store Connect"

# --- 7. Commit & push build bump ---------------------------------------------------------------
rm -f "$PROJECT_YML_BAK"
info "[5/5] Committing and pushing build number bump ($BUILD) to main..."
git add project.yml
git commit -m "chore(ios): TestFlight $VERSION ($BUILD)"
git push origin main

ok "TestFlight build $VERSION ($BUILD) uploaded."
echo "  Check processing & distribute to testers at: https://appstoreconnect.apple.com/apps"
