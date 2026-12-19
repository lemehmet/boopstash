#!/usr/bin/env bash
# Print the Developer directory of the installed Xcode whose version is the
# one asked for: `select-xcode.sh 27.2 [applications dir]`.
#
# CI pins Xcode by version, not by path: the self-hosted runner's image and
# GitHub's images name the app differently (Xcode.app, Xcode_27.2.app,
# Xcode-27.2.0.app), and what matters is the version inside. "27.2" matches
# 27.2 and 27.2.0, never 27.2.1 or 27.20. Exits non-zero, listing what is
# installed, when no Xcode has that version, and when two different bundles
# do (a beta has the same short version as its release).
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
matches=()
for app in "$apps"/Xcode*.app; do
  version="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist" 2>/dev/null)" || continue
  found+=("$(basename "$app") $version")
  if [ "$(normalize "$version")" = "$want" ] && [ -d "$app/Contents/Developer" ]; then
    # Resolved, so a symlinked Xcode.app and the bundle it points at count once.
    dir="$(cd "$app/Contents/Developer" && pwd -P)"
    case " ${matches[*]:-} " in *" $dir "*) ;; *) matches+=("$dir") ;; esac
  fi
done

case "${#matches[@]}" in
  1) echo "${matches[0]}"; exit 0 ;;
  0) echo "No Xcode $want in $apps. Installed: ${found[*]:-none}" >&2 ;;
  # A beta carries the release's short version: never guess between them.
  *) echo "More than one Xcode $want in $apps (a beta beside the release?): ${matches[*]}" >&2 ;;
esac
exit 1
