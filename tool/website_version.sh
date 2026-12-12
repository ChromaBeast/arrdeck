#!/usr/bin/env bash
# Set the version shown on the website: tool/website_version.sh 0.4.0
set -euo pipefail
v="${1:?usage: $0 X.Y.Z}"
[[ "$v" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Not a version: $v" >&2; exit 1; }
cd "$(dirname "$0")/../website"
for f in index.html privacy.html; do
  perl -pi -e "s/Version [0-9]+\.[0-9]+\.[0-9]+/Version $v/g; s/(<th scope=\"row\">Version<\/th><td>)[0-9]+\.[0-9]+\.[0-9]+/\${1}$v/g; s/(\"softwareVersion\":\")[0-9]+\.[0-9]+\.[0-9]+/\${1}$v/g" "$f"
  grep -q "Version $v" "$f" || { echo "No version text found in $f" >&2; exit 1; }
done
