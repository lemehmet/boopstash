#!/usr/bin/env bash
# Print the Developer directory of the installed Xcode whose version is the
# one asked for: `select-xcode.sh 27.2 [applications dir]`.
#
# CI pins Xcode by version, not by path: the self-hosted runner's image and
# GitHub's images name the app differently (Xcode.app, Xcode_27.2.app,
# Xcode-27.2.0.app), and what matters is the version inside. "27.2" matches
# 27.2 and 27.2.0, never 27.2.1 or 27.20. Exits non-zero, listing what is
# installed, when no Xcode has that version.
set -euo pipefail
shopt -s nullglob

want="${1:?usage: select-xcode.sh <version> [applications dir]}"
apps="${2:-/Applications}"

normalize() { # 27.2.0 -> 27.2; 27.0 stays 27.0 (a major alone is never asked for)
  local v="$1"
  while [[ "$v" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)*\.0$ ]]; do v="${v%.0}"; done
  echo "$v"
}

want="$(normalize "$want")"
found=()
for app in "$apps"/Xcode*.app; do
  version="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist" 2>/dev/null)" || continue
  found+=("$(basename "$app") $version")
  if [ "$(normalize "$version")" = "$want" ] && [ -d "$app/Contents/Developer" ]; then
    # Resolve a symlinked Xcode.app so the path printed is the real one.
    (cd "$app/Contents/Developer" && pwd -P)
    exit 0
  fi
done

echo "No Xcode $want in $apps. Installed: ${found[*]:-none}" >&2
exit 1
