#!/usr/bin/env bash
# Sets the GitHub Actions secrets used by .github/workflows/play.yml.
#   tool/play_secrets.sh /path/to/play-service-account.json
# Reads the upload key from apps/flutter/android/key.properties. Nothing is printed.
set -euo pipefail
cd "$(dirname "$0")/.."
json=${1:?usage: tool/play_secrets.sh <play-service-account.json>}
props=apps/flutter/android/key.properties
[ -f "$props" ] || { echo "$props is missing"; exit 1; }
get() { grep "^$1=" "$props" | cut -d= -f2- | tr -d '\r\n'; }
store=$(get storeFile)
[ -f "$store" ] || { echo "Keystore not found: $store"; exit 1; }

base64 < "$store" | tr -d '\n' | gh secret set ANDROID_KEYSTORE_BASE64
get storePassword | gh secret set ANDROID_KEYSTORE_PASSWORD
get keyAlias | gh secret set ANDROID_KEY_ALIAS
get keyPassword | gh secret set ANDROID_KEY_PASSWORD
gh secret set PLAY_SERVICE_ACCOUNT_JSON < "$json"
gh secret list
