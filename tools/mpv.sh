#!/bin/sh
# Fetches mpv and FFmpeg for the iPhone app (26 MB), once: from
# https://github.com/media-kit/libmpv-darwin-build, LGPL, no GPL parts.
#   tools/mpv.sh [the archive, if you have it already]
set -e
name=libmpv-xcframeworks_v0.7.3_ios-universal-video-full
sum=8d9068dd553b39f07ed9efe67f9acd212e7f7cebaba1caa39320e99ef85757a9
to="$(cd "$(dirname "$0")/.." && pwd)/app/packages/honu_mpv/ios/honu_mpv/Frameworks"
# Apple wants a privacy file inside each framework that asks for file dates,
# the clock or the disk.
privacy() {
  for part in Mpv Avformat Avutil Harfbuzz Mbedx509 Xml2; do
    for f in "$to/$part.xcframework"/*/"$part.framework"; do
      cp "$to/../Sources/honu_mpv/PrivacyInfo.xcprivacy" "$f/"
    done
  done
}
[ "$(cat "$to/version" 2>/dev/null)" = "$sum" ] && { privacy; exit 0; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
file=$1
if [ -z "$file" ]; then
  file=$tmp/mpv.tar.gz
  curl -fsSL -o "$file" \
    "https://github.com/media-kit/libmpv-darwin-build/releases/download/v0.7.3/$name.tar.gz"
fi
echo "$sum  $file" | shasum -a 256 -c - >/dev/null
tar -xzf "$file" -C "$tmp"
rm -rf "$to"
mv "$tmp/$name" "$to"
echo "$sum" > "$to/version"
privacy
