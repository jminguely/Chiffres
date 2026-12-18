#!/usr/bin/env bash
# Shared configuration & helpers for release scripts. Source this file; do not execute it.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# --- Configuration (override via environment) -------------------------------------------------
RELEASE_REPO="${RELEASE_REPO:-jminguely/helvet}"
RELEASE_TAG_PREFIX="${RELEASE_TAG_PREFIX:-chiffres-v}"
APPCAST_TAG="${APPCAST_TAG:-appcasts}"
APPCAST_ASSET="${APPCAST_ASSET:-chiffres.xml}"
NOTARY_PROFILE="${NOTARY_PROFILE:-helvet-notary}"         # `xcrun notarytool store-credentials` profile name
SPARKLE_ACCOUNT="${SPARKLE_ACCOUNT:-ch.minguely.Chiffres}" # Keychain account of the Sparkle EdDSA key
APP_NAME="Chiffres"
IOS_SCHEME="ChiffresIOS"
DERIVED_DATA="$REPO_ROOT/DerivedData"
SPARKLE_BIN="$DERIVED_DATA/SourcePackages/artifacts/sparkle/Sparkle/bin"
ASC_CONFIG_FILE="${ASC_CONFIG_FILE:-$HOME/.appstoreconnect/chiffres.env}"

# Loads App Store Connect API Key settings from $ASC_CONFIG_FILE if not already set in env.
load_asc_config() {
  local prev_key_id="${ASC_KEY_ID:-}"
  local prev_issuer_id="${ASC_ISSUER_ID:-}"
  local prev_key_path="${ASC_KEY_PATH:-}"
  if [[ -f "$ASC_CONFIG_FILE" ]]; then
    # shellcheck disable=SC1090
    source "$ASC_CONFIG_FILE"
  fi
  ASC_KEY_ID="${prev_key_id:-${ASC_KEY_ID:-}}"
  ASC_ISSUER_ID="${prev_issuer_id:-${ASC_ISSUER_ID:-}}"
  ASC_KEY_PATH="${prev_key_path:-${ASC_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8}}"
}

info() { echo "▸ $*"; }
ok()   { echo "✓ $*"; }
warn() { echo "! $*" >&2; }
die()  { echo "✗ $*" >&2; exit 1; }

# Prints the SHA-1 hash of the first "Developer ID Application" identity (or $DEVELOPER_ID if set).
find_developer_id() {
  if [[ -n "${DEVELOPER_ID:-}" ]]; then echo "$DEVELOPER_ID"; return; fi
  security find-identity -v -p codesigning 2>/dev/null \
    | awk '/Developer ID Application/ {print $2; exit}'
}

# Ensures Sparkle's command line tools (sign_update, generate_keys) are available.
ensure_sparkle_tools() {
  if [[ ! -x "$SPARKLE_BIN/sign_update" ]]; then
    info "Resolving Sparkle package..."
    (cd "$REPO_ROOT" && xcodegen generate >/dev/null \
      && xcodebuild -project Chiffres.xcodeproj -scheme Chiffres \
           -derivedDataPath "$DERIVED_DATA" -resolvePackageDependencies >/dev/null 2>&1) || true
  fi
  [[ -x "$SPARKLE_BIN/sign_update" ]] || die "Sparkle tools not found in $SPARKLE_BIN"
}

# Reads a `KEY: "value"` setting from project.yml.
project_setting() {
  sed -nE "s/^[[:space:]]*$1:[[:space:]]*\"?([^\"]*)\"?[[:space:]]*$/\1/p" "$REPO_ROOT/project.yml" | head -n1
}
