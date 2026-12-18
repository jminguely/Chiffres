#!/usr/bin/env bash
set -uo pipefail

# Chiffres — release preflight. Verifies everything `make release` needs, without changing anything.
#   ./scripts/release-check.sh

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/_common.sh"

FAILED=0
check() { # check <label> <command...>
  local label="$1"; shift
  if "$@" >/dev/null 2>&1; then ok "$label"; else echo "✗ $label"; FAILED=1; fi
}

echo "Chiffres release preflight"
echo

for tool in xcodegen xcodebuild gh python3 hdiutil ditto codesign lipo; do
  check "tool: $tool" command -v "$tool"
done

DEV_ID="$(find_developer_id)"
if [[ -n "$DEV_ID" ]]; then
  ok "Developer ID Application certificate found ($DEV_ID)"
else
  echo "✗ No 'Developer ID Application' certificate in your keychain."
  echo "    Create one at https://developer.apple.com/account/resources/certificates (requires a paid Apple Developer account)."
  FAILED=1
fi

if xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
  ok "notarytool keychain profile '$NOTARY_PROFILE'"
else
  echo "✗ notarytool keychain profile '$NOTARY_PROFILE' missing or invalid. Create it with:"
  echo "    xcrun notarytool store-credentials $NOTARY_PROFILE --apple-id <you@example.com> --team-id <TEAMID>"
  echo "    (use an app-specific password from https://account.apple.com)"
  FAILED=1
fi

ensure_sparkle_tools
PUBKEY_KEYCHAIN="$("$SPARKLE_BIN/generate_keys" --account "$SPARKLE_ACCOUNT" -p 2>/dev/null || true)"
PUBKEY_PLIST="$(sed -nE '/SUPublicEDKey/{n;s/.*<string>(.*)<\/string>.*/\1/p;}' "$REPO_ROOT/App/Info.plist")"
if [[ -z "$PUBKEY_KEYCHAIN" ]]; then
  echo "✗ Sparkle EdDSA key not found in Keychain (account '$SPARKLE_ACCOUNT'). Generate/import it with generate_keys."
  FAILED=1
elif [[ "$PUBKEY_KEYCHAIN" != "$PUBKEY_PLIST" ]]; then
  echo "✗ SUPublicEDKey in project.yml does not match the Keychain key."
  FAILED=1
else
  ok "Sparkle EdDSA key matches SUPublicEDKey"
fi

if gh auth status >/dev/null 2>&1; then
  ok "gh authenticated"
  VISIBILITY="$(gh repo view "$RELEASE_REPO" --json visibility -q .visibility 2>/dev/null || true)"
  if [[ "$VISIBILITY" == "PUBLIC" ]]; then
    ok "$RELEASE_REPO is public (updates can be downloaded without credentials)"
  else
    echo "✗ $RELEASE_REPO is '${VISIBILITY:-unknown}'. Sparkle needs a PUBLIC repo for appcast & release downloads."
    echo "    Make it public: gh repo edit $RELEASE_REPO --visibility public --accept-visibility-change-consequences"
    FAILED=1
  fi
else
  echo "✗ gh is not authenticated (run: gh auth login)"
  FAILED=1
fi

echo
if [[ "$FAILED" -eq 0 ]]; then ok "Ready to release."; else die "Fix the items above, then re-run."; fi
