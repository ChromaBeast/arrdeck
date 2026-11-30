#!/usr/bin/env bash
# Builds the Google Play app bundle and audits it.
#   tool/build_play.sh
# Output: apps/flutter/build/app/outputs/bundle/release/app-release.aab
# Needs apps/flutter/android/key.properties (upload key). Without it the build stops,
# since Play rejects debug-signed bundles.
set -euo pipefail
cd "$(dirname "$0")/../apps/flutter"

[ -f android/key.properties ] || { echo "android/key.properties is missing (upload key)"; exit 1; }
export PATH="$HOME/.rustup/toolchains/stable-aarch64-apple-darwin/bin:$HOME/.cargo/bin:$PATH"

# Play channel: removes the GitHub updater (manifest overlay + Dart flag).
ORG_GRADLE_PROJECT_channel=play flutter build appbundle --release --dart-define=PLAY=true "$@"

AAB=build/app/outputs/bundle/release/app-release.aab
MANIFEST=$(find build/app/intermediates/merged_manifest/release -name AndroidManifest.xml | head -1)

echo
echo "== Audit =="
grep -o 'package="[^"]*"\|android:versionCode="[^"]*"\|android:versionName="[^"]*"' "$MANIFEST" | tr '\n' ' '; echo
grep -o 'android:targetSdkVersion="[^"]*"\|android:minSdkVersion="[^"]*"' "$MANIFEST" | tr '\n' ' '; echo
echo "Permissions:"; grep -o 'uses-permission android:name="[^"]*"' "$MANIFEST" | sed 's/.*name="/  /; s/"$//'
fail=0
for bad in REQUEST_INSTALL_PACKAGES INSTALL_PACKAGES EXTERNAL_STORAGE ota_update firebase c2dm; do
  if grep -qi "$bad" "$MANIFEST"; then echo "FAIL: manifest still contains $bad"; fail=1; fi
done
if grep -q 'android:debuggable="true"' "$MANIFEST"; then echo "FAIL: debuggable"; fail=1; fi
signer=$(keytool -printcert -jarfile "$AAB" 2>/dev/null | grep -m1 "Owner:" || true)
echo "Signer: ${signer:-none}"
case "$signer" in *"Android Debug"*|"") echo "FAIL: bundle is not upload-key signed"; fail=1;; esac
echo "SHA-256: $(shasum -a 256 "$AAB" | cut -d' ' -f1)"
echo "Commit:  $(git rev-parse --short HEAD)$(git diff --quiet || echo ' (dirty)')"
[ $fail -eq 0 ] && echo "OK: $AAB" || exit 1
