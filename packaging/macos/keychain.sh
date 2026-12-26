#!/bin/sh
# Release runners only: imports the Developer ID certificates into a throwaway
# keychain and hands the identity names to later steps.
set -eu
: "${MACOS_APPLICATION_P12:?}" "${MACOS_INSTALLER_P12:?}" "${MACOS_P12_PASSWORD:?}"
: "${RUNNER_TEMP:?}" "${GITHUB_ENV:?}"
keychain="$RUNNER_TEMP/release.keychain-db"
password=$(openssl rand -hex 24)
security create-keychain -p "$password" "$keychain"
security set-keychain-settings -lut 3600 "$keychain"
security unlock-keychain -p "$password" "$keychain"
for kind in APPLICATION INSTALLER; do
  eval "encoded=\$MACOS_${kind}_P12"
  printf '%s' "$encoded" | base64 -d > "$RUNNER_TEMP/$kind.p12"
  security import "$RUNNER_TEMP/$kind.p12" -k "$keychain" -P "$MACOS_P12_PASSWORD" -T /usr/bin/codesign -T /usr/bin/productbuild
  rm -f "$RUNNER_TEMP/$kind.p12"
done
security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" >/dev/null
security list-keychains -d user -s "$keychain" login.keychain-db
identity() { security find-identity -v "$keychain" | sed -n "s/.*\"\($1: [^\"]*\)\".*/\1/p" | head -1; }
app=$(identity 'Developer ID Application')
pkg=$(identity 'Developer ID Installer')
[ -n "$app" ] && [ -n "$pkg" ] || { echo 'Developer ID certificates not found after import' >&2; exit 1; }
echo "GR_APP_IDENTITY=$app" >> "$GITHUB_ENV"
echo "GR_PKG_IDENTITY=$pkg" >> "$GITHUB_ENV"
echo "GR_SIGN_IDENTITY=$app" >> "$GITHUB_ENV"
