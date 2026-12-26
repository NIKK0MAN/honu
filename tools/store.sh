#!/bin/sh
# Builds the App Store versions: no updater, no yt-dlp, and the Mac app in
# Apple's sandbox. For trying them here; uploading needs Apple's signing.
#   tools/store.sh mac 0.8.0 12      (version, then build number: one higher
#   tools/store.sh iphone 0.8.0 12    than the last one uploaded)
set -e
[ -n "$3" ] || { sed -n '2,5p' "$0"; exit 1; }
cd "$(dirname "$0")/../app"
set -- "$1" --release --build-name="$2" --build-number="$3" \
  --dart-define=HONU_VERSION="$2" --dart-define=HONU_STORE=true
case $1 in
  mac) shift; FLUTTER_XCODE_HONU_ENTITLEMENTS=Store flutter build macos "$@" ;;
  iphone) shift; ../tools/mpv.sh; flutter build ios --no-codesign "$@" ;;
  *) echo "mac or iphone?"; exit 1 ;;
esac
