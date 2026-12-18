#!/usr/bin/env bash
set -euo pipefail

# Chiffres — one-command release: test → build universal → sign → notarize → DMG + ZIP →
# Sparkle appcast (chiffres.xml) → git tag → GitHub Release in $RELEASE_REPO
# (default: jminguely/helvet).
#
#   ./scripts/release.sh --bump patch|minor|major      # or: --version 1.2.0
#   Options:
#     --notes "text" | --notes-file FILE   override auto-generated release notes
#     --yes                                skip the confirmation prompt
#     --skip-tests                         skip `swift test`
#     --no-publish                         build, sign & notarize into dist/ but do not tag/push/upload
#
# One-time setup & details: docs/RELEASING.md

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_common.sh"

VERSION=""; BUMP=""; NOTES=""; NOTES_FILE=""; ASSUME_YES=0; RUN_TESTS=1; PUBLISH=1

while [[ $# -gt 0 ]]; do
  case "$1" in
    --version) VERSION="$2"; shift 2 ;;
    --bump) BUMP="$2"; shift 2 ;;
    --notes) NOTES="$2"; shift 2 ;;
    --notes-file) NOTES_FILE="$2"; shift 2 ;;
    --yes) ASSUME_YES=1; shift ;;
    --skip-tests) RUN_TESTS=0; shift ;;
    --no-publish) PUBLISH=0; shift ;;
    -h|--help) sed -n '3,13p' "$0"; exit 0 ;;
    *) die "Unknown option: $1" ;;
  esac
done

cd "$REPO_ROOT"

# --- 1. Preflight ------------------------------------------------------------------------------
if [[ "$PUBLISH" -eq 1 ]]; then
  "$SCRIPT_DIR/release-check.sh"
else
  command -v xcodegen >/dev/null || die "xcodegen not found"
  ensure_sparkle_tools
fi
DEV_ID="$(find_developer_id)"
[[ -n "$DEV_ID" ]] || die "No Developer ID Application certificate found (see docs/RELEASING.md)"

if [[ "$PUBLISH" -eq 1 ]]; then
  [[ -z "$(git status --porcelain)" ]] || die "Working tree is not clean. Commit or stash changes first."
  [[ "$(git rev-parse --abbrev-ref HEAD)" == "main" ]] || die "Releases must be cut from the main branch."
  git fetch origin main --quiet
  [[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || die "main is not in sync with origin/main (pull/push first)."
fi

# --- 2. Version --------------------------------------------------------------------------------
CUR_VERSION="$(project_setting MARKETING_VERSION)"
CUR_BUILD="$(project_setting CURRENT_PROJECT_VERSION)"
[[ -n "$CUR_VERSION" && -n "$CUR_BUILD" ]] || die "Could not read version from project.yml"

if [[ -z "$VERSION" ]]; then
  [[ -n "$BUMP" ]] || die "Specify --bump patch|minor|major or --version X.Y.Z (current: $CUR_VERSION)"
  IFS='.' read -r MAJ MIN PAT <<<"$CUR_VERSION"; MAJ=${MAJ:-0}; MIN=${MIN:-0}; PAT=${PAT:-0}
  case "$BUMP" in
    patch) PAT=$((PAT+1)) ;;
    minor) MIN=$((MIN+1)); PAT=0 ;;
    major) MAJ=$((MAJ+1)); MIN=0; PAT=0 ;;
    *) die "--bump must be patch, minor or major" ;;
  esac
  VERSION="$MAJ.$MIN.$PAT"
fi
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "Version must look like 1.2.3 (got '$VERSION')"
BUILD=$((CUR_BUILD+1))
LOCAL_TAG="v$VERSION"
RELEASE_TAG="${RELEASE_TAG_PREFIX}${VERSION}"
git rev-parse "$LOCAL_TAG" >/dev/null 2>&1 && die "Local tag $LOCAL_TAG already exists."
info "Releasing $APP_NAME $CUR_VERSION ($CUR_BUILD) → $VERSION ($BUILD)"
info "  Source tag:  $LOCAL_TAG"
info "  Release:     $RELEASE_REPO @ $RELEASE_TAG"
info "  Appcast:     $RELEASE_REPO @ $APPCAST_TAG/$APPCAST_ASSET"

# --- 3. Release notes --------------------------------------------------------------------------
DIST="$REPO_ROOT/dist/$VERSION"
rm -rf "$DIST"; mkdir -p "$DIST"
NOTES_PATH="$DIST/release-notes.md"
if [[ -n "$NOTES_FILE" ]]; then
  cp "$NOTES_FILE" "$NOTES_PATH"
elif [[ -n "$NOTES" ]]; then
  printf '%s\n' "$NOTES" > "$NOTES_PATH"
else
  LAST_TAG="$(git describe --tags --abbrev=0 --match 'v*' 2>/dev/null || true)"
  RANGE="${LAST_TAG:+$LAST_TAG..}HEAD"
  git log "$RANGE" --no-merges --pretty='- %s' | grep -v -E '^- (chore|docs|ci|test)(\(|:)' > "$NOTES_PATH" || true
  [[ -s "$NOTES_PATH" ]] || echo "- Bug fixes and improvements" > "$NOTES_PATH"
fi
echo
echo "Release notes for $VERSION:"; sed 's/^/    /' "$NOTES_PATH"; echo
if [[ "$ASSUME_YES" -ne 1 ]]; then
  read -r -p "Proceed with release $VERSION? [y/N] " ANSWER
  [[ "$ANSWER" =~ ^[Yy]$ ]] || die "Aborted."
fi

# --- 4. Tests ----------------------------------------------------------------------------------
if [[ "$RUN_TESTS" -eq 1 ]]; then
  info "[1/8] Running tests..."
  (cd Packages/ChiffresKit && swift test)
else
  info "[1/8] Skipping tests"
fi

# --- 5. Bump version & build universal --------------------------------------------------------
info "[2/8] Bumping version in project.yml..."
PROJECT_YML_BAK="$DIST/.project.yml.bak"
cp project.yml "$PROJECT_YML_BAK"
restore_project_yml() {
  if [[ -f "$PROJECT_YML_BAK" ]]; then
    cp "$PROJECT_YML_BAK" project.yml
    rm -f "$PROJECT_YML_BAK"
    xcodegen generate >/dev/null 2>&1 || true
  fi
}
sed -i '' -E "s/^([[:space:]]*MARKETING_VERSION:).*/\1 \"$VERSION\"/; s/^([[:space:]]*CURRENT_PROJECT_VERSION:).*/\1 \"$BUILD\"/" project.yml
xcodegen generate >/dev/null

info "[3/8] Building universal Release (arm64 + x86_64), Hardened Runtime, Developer ID..."
BUILD_LOG="$DIST/build.log"
if ! xcodebuild \
  -project Chiffres.xcodeproj -scheme Chiffres -configuration Release \
  -destination "generic/platform=macOS" -derivedDataPath "$DERIVED_DATA" \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$DEV_ID" \
  CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
  ENABLE_HARDENED_RUNTIME=YES OTHER_CODE_SIGN_FLAGS="--timestamp" \
  build >"$BUILD_LOG" 2>&1; then
  grep -E "error:|BUILD FAILED" "$BUILD_LOG" | tail -n 30 >&2 || tail -n 30 "$BUILD_LOG" >&2
  restore_project_yml
  die "Build failed (log: $BUILD_LOG)"
fi

APP="$DERIVED_DATA/Build/Products/Release/$APP_NAME.app"
[[ -d "$APP" ]] || die "Built app not found at $APP"
STAGED_APP="$DIST/$APP_NAME.app"
ditto "$APP" "$STAGED_APP"

# Re-sign Sparkle's nested binaries inside-out, then the app bundle (strips get-task-allow and adds secure timestamps).
SPARKLE_FW="$STAGED_APP/Contents/Frameworks/Sparkle.framework"
if [[ -d "$SPARKLE_FW" ]]; then
  codesign --force --options runtime --timestamp --sign "$DEV_ID" "$SPARKLE_FW/Versions/B/XPCServices/Installer.xpc"
  codesign --force --options runtime --timestamp --sign "$DEV_ID" "$SPARKLE_FW/Versions/B/XPCServices/Downloader.xpc"
  codesign --force --options runtime --timestamp --sign "$DEV_ID" "$SPARKLE_FW/Versions/B/Autoupdate"
  codesign --force --options runtime --timestamp --sign "$DEV_ID" "$SPARKLE_FW/Versions/B/Updater.app"
  codesign --force --options runtime --timestamp --sign "$DEV_ID" "$SPARKLE_FW"
fi
codesign --force --options runtime --timestamp \
  --entitlements "$REPO_ROOT/App/Chiffres.entitlements" \
  --sign "$DEV_ID" "$STAGED_APP"

codesign --verify --deep --strict --verbose=1 "$STAGED_APP" 2>&1 | tail -n 2
lipo -archs "$STAGED_APP/Contents/MacOS/$APP_NAME" | grep -q "x86_64" || die "Binary is not universal"

notarize_file() {
  local target="$1"
  local out status sub_id
  out="$(xcrun notarytool submit "$target" --keychain-profile "$NOTARY_PROFILE" --wait --output-format json)"
  status="$(python3 -c 'import json,sys; print(json.load(sys.stdin).get("status",""))' <<<"$out")"
  sub_id="$(python3 -c 'import json,sys; print(json.load(sys.stdin).get("id",""))' <<<"$out")"
  if [[ "$status" != "Accepted" ]]; then
    warn "Notarization failed for $(basename "$target") (status: ${status:-unknown}, id: ${sub_id:-none})"
    [[ -n "$sub_id" ]] && xcrun notarytool log "$sub_id" --keychain-profile "$NOTARY_PROFILE" >&2 || true
    [[ "$PUBLISH" -ne 1 ]] && restore_project_yml
    die "Notarization rejected."
  fi
  ok "Notarized $(basename "$target") (id: $sub_id)"
}

# --- 6. Notarize app, build ZIP ---------------------------------------------------------------
ZIP="$DIST/$APP_NAME-$VERSION.zip"
DMG="$DIST/$APP_NAME-$VERSION.dmg"

info "[4/8] Notarizing app (this takes a few minutes)..."
ditto -c -k --keepParent "$STAGED_APP" "$DIST/notarize-upload.zip"
notarize_file "$DIST/notarize-upload.zip"
rm -f "$DIST/notarize-upload.zip"
xcrun stapler staple "$STAGED_APP"
ditto -c -k --keepParent "$STAGED_APP" "$ZIP"

# --- 7. DMG -----------------------------------------------------------------------------------
info "[5/8] Building DMG..."
STAGE_DMG="$DIST/dmg-root"
mkdir -p "$STAGE_DMG"
ditto "$STAGED_APP" "$STAGE_DMG/$APP_NAME.app"
ln -s /Applications "$STAGE_DMG/Applications"
hdiutil create -volname "$APP_NAME $VERSION" -srcfolder "$STAGE_DMG" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE_DMG"
codesign --force --sign "$DEV_ID" --timestamp "$DMG"
info "[6/8] Notarizing DMG..."
notarize_file "$DMG"
xcrun stapler staple "$DMG"

# --- 8. Sparkle signature + appcast -----------------------------------------------------------
info "[7/8] Signing update archive & updating $APPCAST_ASSET..."
SIGN_OUT="$("$SPARKLE_BIN/sign_update" --account "$SPARKLE_ACCOUNT" "$ZIP")"
ED_SIG="$(sed -nE 's/.*sparkle:edSignature="([^"]+)".*/\1/p' <<<"$SIGN_OUT")"
LENGTH="$(stat -f%z "$ZIP")"
[[ -n "$ED_SIG" ]] || die "Could not obtain EdDSA signature: $SIGN_OUT"

APPCAST="$DIST/$APPCAST_ASSET"
gh release download "$APPCAST_TAG" --repo "$RELEASE_REPO" --pattern "$APPCAST_ASSET" \
  --dir "$DIST" --clobber >/dev/null 2>&1 \
  || info "  (no previous $APPCAST_ASSET found — creating a new one)"
python3 "$SCRIPT_DIR/update_appcast.py" \
  --appcast "$APPCAST" \
  --title "$APP_NAME" \
  --version "$VERSION" \
  --build "$BUILD" \
  --url "https://github.com/$RELEASE_REPO/releases/download/$RELEASE_TAG/$APP_NAME-$VERSION.zip" \
  --signature "$ED_SIG" \
  --length "$LENGTH" \
  --notes-file "$NOTES_PATH"

if [[ "$PUBLISH" -ne 1 ]]; then
  restore_project_yml
  ok "Built (not published). Artifacts in $DIST"
  exit 0
fi
rm -f "$PROJECT_YML_BAK"

# --- 9. Publish -------------------------------------------------------------------------------
info "[8/8] Tagging and publishing GitHub Release $RELEASE_TAG..."
git add project.yml
git commit -m "chore(release): $VERSION ($BUILD)"
git tag -a "$LOCAL_TAG" -m "$APP_NAME $VERSION"
git push origin main "$LOCAL_TAG"

gh release create "$RELEASE_TAG" "$DMG" "$ZIP" \
  --repo "$RELEASE_REPO" \
  --title "$APP_NAME $VERSION" \
  --notes-file "$NOTES_PATH" \
  --latest=false

if gh release view "$APPCAST_TAG" --repo "$RELEASE_REPO" >/dev/null 2>&1; then
  gh release upload "$APPCAST_TAG" "$APPCAST" --repo "$RELEASE_REPO" --clobber
else
  gh release create "$APPCAST_TAG" "$APPCAST" \
    --repo "$RELEASE_REPO" \
    --title "Sparkle Appcasts" \
    --notes "Rolling Sparkle 2 appcast feeds for Helvet macOS apps." \
    --prerelease \
    --latest=false
fi

ok "Released $APP_NAME $VERSION — Sparkle feed updated at:"
echo "  https://github.com/$RELEASE_REPO/releases/tag/$RELEASE_TAG"
echo "  https://github.com/$RELEASE_REPO/releases/download/$APPCAST_TAG/$APPCAST_ASSET"
