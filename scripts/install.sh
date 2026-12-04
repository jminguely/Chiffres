#!/usr/bin/env bash
set -euo pipefail

# Chiffres — One-command macOS Release build & installation script.
# Usage:
#   ./scripts/install.sh                 # Run tests, build Release, install to /Applications, and launch
#   ./scripts/install.sh --skip-tests    # Skip swift test for faster rebuilds
#   ./scripts/install.sh --debug         # Build Debug instead of Release
#   ./scripts/install.sh --no-launch     # Install without launching the app
#   ./scripts/install.sh --dest ~/Applications

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

CONFIG="Release"
RUN_TESTS=1
LAUNCH_APP=1
DEST_DIR="/Applications"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --skip-tests) RUN_TESTS=0; shift ;;
    --debug) CONFIG="Debug"; shift ;;
    --release) CONFIG="Release"; shift ;;
    --no-launch) LAUNCH_APP=0; shift ;;
    --dest) DEST_DIR="$2"; shift 2 ;;
    -h|--help)
      sed -n '3,10p' "$0"
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

echo "▸ Chiffres macOS Build & Install ($CONFIG)"
cd "$REPO_ROOT"

command -v xcodegen >/dev/null 2>&1 || { echo "✗ xcodegen not found (install with: brew install xcodegen)" >&2; exit 1; }
command -v xcodebuild >/dev/null 2>&1 || { echo "✗ xcodebuild not found (install Xcode CLI tools)" >&2; exit 1; }

if [[ "$RUN_TESTS" -eq 1 ]]; then
  echo "▸ [1/5] Running ChiffresKit unit & migration tests..."
  (cd "$REPO_ROOT/Packages/ChiffresKit" && swift test)
else
  echo "▸ [1/5] Skipping tests (--skip-tests)"
fi

echo "▸ [2/5] Regenerating Chiffres.xcodeproj via XcodeGen..."
xcodegen generate

echo "▸ [3/5] Compiling Chiffres.app ($CONFIG, arm64)..."
DERIVED_DATA="$REPO_ROOT/DerivedData"
BUILD_LOG="$(mktemp -t chiffres-build.XXXXXX.log)"
trap 'rm -f "$BUILD_LOG"' EXIT

if ! xcodebuild \
  -project "$REPO_ROOT/Chiffres.xcodeproj" \
  -scheme Chiffres \
  -configuration "$CONFIG" \
  -destination "platform=macOS,arch=arm64" \
  -derivedDataPath "$DERIVED_DATA" \
  CODE_SIGN_IDENTITY="-" \
  build >"$BUILD_LOG" 2>&1; then
  echo "✗ Xcode build failed. Errors:" >&2
  grep -E "error:|BUILD FAILED" "$BUILD_LOG" | tail -n 40 >&2 || tail -n 40 "$BUILD_LOG" >&2
  exit 1
fi
grep -E "^\*\* " "$BUILD_LOG" || true

BUILT_APP="$DERIVED_DATA/Build/Products/$CONFIG/Chiffres.app"
if [[ ! -d "$BUILT_APP" ]]; then
  echo "✗ Build failed — $BUILT_APP not found." >&2
  exit 1
fi

# Fallback to ~/Applications if /Applications is not writable
if [[ ! -w "$DEST_DIR" ]]; then
  echo "  Note: $DEST_DIR is not writable without sudo; falling back to $HOME/Applications"
  DEST_DIR="$HOME/Applications"
  mkdir -p "$DEST_DIR"
fi

TARGET_APP="$DEST_DIR/Chiffres.app"

echo "▸ [4/5] Installing to $TARGET_APP..."
if pgrep -x "Chiffres" >/dev/null 2>&1; then
  echo "  Closing running Chiffres instance..."
  osascript -e 'tell application "Chiffres" to quit' >/dev/null 2>&1 || true
  for _ in {1..15}; do
    pgrep -x "Chiffres" >/dev/null 2>&1 || break
    sleep 0.2
  done
  pkill -x "Chiffres" >/dev/null 2>&1 || true
fi

rm -rf "$TARGET_APP"
ditto "$BUILT_APP" "$TARGET_APP"

# Ensure local ad-hoc signature & register updated bundle + .chiffres UTI with LaunchServices
codesign --force --deep --sign - "$TARGET_APP" >/dev/null 2>&1 || true
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
if [[ -x "$LSREGISTER" ]]; then
  "$LSREGISTER" -f "$TARGET_APP" >/dev/null 2>&1 || true
fi

echo "✓ Installed: $TARGET_APP"

if [[ "$LAUNCH_APP" -eq 1 ]]; then
  echo "▸ [5/5] Launching Chiffres..."
  open "$TARGET_APP"
else
  echo "▸ [5/5] Done (skipped launch due to --no-launch)."
fi
