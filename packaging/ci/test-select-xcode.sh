#!/usr/bin/env bash
# Tests for select-xcode.sh against fake Xcode bundles. CI runs this.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
failures=0

xcode() { # xcode <dir> <app name> <version>: a bundle with just what the script reads
  mkdir -p "$1/$2/Contents/Developer"
  plutil -create xml1 "$1/$2/Contents/Info.plist"
  plutil -insert CFBundleShortVersionString -string "$3" "$1/$2/Contents/Info.plist"
}

expect() { # expect <label> <wanted version> <apps dir> <expected path, or "fail">
  local got status=0
  got="$("$here/select-xcode.sh" "$2" "$3" 2>/dev/null)" || status=$?
  if [ "$4" = fail ]; then
    [ "$status" -ne 0 ] && { echo "ok   $1"; return; }
  elif [ "$status" -eq 0 ] && [ "$got" = "$4" ]; then
    echo "ok   $1"; return
  fi
  echo "FAIL $1: status $status, got '$got', expected '$4'"
  failures=$((failures + 1))
}

apps="$(cd "$work" && pwd -P)/apps"
mkdir -p "$apps"
xcode "$apps" Xcode-26.5.0.app 26.5
xcode "$apps" Xcode_27.2.app 27.2
xcode "$apps" Xcode-27.2.1.app 27.2.1
xcode "$apps" Xcode-27.20.app 27.20
expect "exact version" 27.2 "$apps" "$apps/Xcode_27.2.app/Contents/Developer"
expect "a trailing .0 is the same version" 27.2.0 "$apps" "$apps/Xcode_27.2.app/Contents/Developer"
expect "a patch release is its own version" 27.2.1 "$apps" "$apps/Xcode-27.2.1.app/Contents/Developer"
expect "the image's 26.5" 26.5.0 "$apps" "$apps/Xcode-26.5.0.app/Contents/Developer"
expect "missing version fails" 27.3 "$apps" fail

# Only the link is in the folder searched, so the real bundle can only be
# reached through it.
other="$work/other"
mkdir -p "$other" "$work/store"
xcode "$work/store" Xcode-27.2.0.app 27.2.0
ln -s "$work/store/Xcode-27.2.0.app" "$other/Xcode.app"
expect "a symlinked Xcode.app resolves to the real bundle" 27.2 "$other" "$(cd "$work/store" && pwd -P)/Xcode-27.2.0.app/Contents/Developer"

# A link beside its target is still one Xcode.
both="$work/both"
mkdir -p "$both"
xcode "$both" Xcode_27.2.app 27.2
ln -s "$both/Xcode_27.2.app" "$both/Xcode.app"
expect "a link beside its target is one match" 27.2 "$both" "$(cd "$both" && pwd -P)/Xcode_27.2.app/Contents/Developer"

beta="$work/beta"
mkdir -p "$beta"
xcode "$beta" Xcode_27.2.app 27.2
xcode "$beta" Xcode-beta.app 27.2
expect "a beta with the release's version fails, not guessed" 27.2 "$beta" fail

empty="$work/empty"
mkdir -p "$empty"
expect "no Xcode at all fails" 27.2 "$empty" fail

broken="$work/broken"
mkdir -p "$broken/Xcode.app/Contents"
expect "a bundle without Info.plist is skipped" 27.2 "$broken" fail

[ "$failures" -eq 0 ] && echo "select-xcode: all passed" || { echo "select-xcode: $failures failed"; exit 1; }
