#!/usr/bin/env bash
# Set the version shown on the website: tool/website_version.sh 0.4.0
set -euo pipefail
v="${1:?usage: $0 X.Y.Z}"
[[ "$v" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Not a version: $v" >&2; exit 1; }
cd "$(dirname "$0")/../website"
perl -pi -e "s/Version [0-9]+\.[0-9]+\.[0-9]+/Version $v/g" index.html
grep -c "Version $v" index.html >/dev/null || { echo "No version text found in index.html" >&2; exit 1; }
