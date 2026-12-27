#!/bin/sh
# Builds the App Store versions: no updater, no yt-dlp, and the Mac app in
# Apple's sandbox. For trying them here; uploading needs Apple's signing.
#   tools/store.sh mac 0.8.0 12      (version, then build number: one higher
#   tools/store.sh iphone 0.8.0 12    than the last one uploaded)
# Built from a copy in /private/tmp/honu-store: the app holds the path of the
# folder it was built in, and yours has your name in it.
set -e
[ -n "$3" ] || { sed -n '2,7p' "$0"; exit 1; }
cd "$(dirname "$0")/.."
copy=/private/tmp/honu-store
[ "$1" != iphone ] || tools/mpv.sh
mkdir -m 700 "$copy" 2>/dev/null || [ -O "$copy" ] || { echo "$copy isn't yours"; exit 1; }
rsync -a --delete --exclude .git --exclude /app/build --exclude .dart_tool \
  --exclude /tools/mpv/build ./ "$copy/"
cd "$copy/app"
set -- "$1" --release --build-name="$2" --build-number="$3" \
  --dart-define=HONU_VERSION="$2" --dart-define=HONU_STORE=true
# Debug notes hold the path of Xcode's own folder, in your home too.
export FLUTTER_XCODE_DEPLOYMENT_POSTPROCESSING=YES FLUTTER_XCODE_STRIP_STYLE=debugging
case $1 in
  mac)
    shift
    FLUTTER_XCODE_HONU_ENTITLEMENTS=Store flutter build macos "$@"
    app=$copy/app/build/macos/Build/Products/Release/Honu.app
    codesign -d --entitlements - "$app" 2>/dev/null |
      grep -q com.apple.security.app-sandbox ||
      { echo "Not in Apple's sandbox: don't upload this"; exit 1; }
    ;;
  iphone)
    shift
    flutter build ios --no-codesign "$@"
    app=$copy/app/build/ios/iphoneos/Runner.app
    ;;
  *) echo "mac or iphone?"; exit 1 ;;
esac
if LC_ALL=C grep -rqF "$HOME" "$app"; then
  echo "Your folder's name is in the app: don't upload this"
  exit 1
fi
echo "$app"
