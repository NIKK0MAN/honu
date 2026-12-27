#!/bin/bash
# Builds mpv, FFmpeg and what they use from source for the iPhone app, once.
# LGPL, no GPL parts. Needs Xcode, Python 3.10 or later and the internet: 53 MB
# of sources and 2 MB of build tools. The sources stay in tools/mpv/build.
#   tools/mpv.sh
set -eo pipefail
here="$(cd "$(dirname "$0")" && pwd)/mpv"
to="$here/../../app/packages/honu_mpv/ios/honu_mpv/Frameworks"
sources_in=$here/build
# Not in the home folder: FFmpeg and mpv write where they were built into the
# app, and that would give away who built them.
work=/private/tmp/honu-mpv
min=15.0
# What was built, and how: change either and it builds again.
made=$(cat "$0" "$here"/*.patch "$here/meson.build" | shasum -a 256 | cut -d' ' -f1)
[ "$(cat "$to/version" 2>/dev/null)" = "$made" ] && exit 0
mkdir -m 700 "$work" 2>/dev/null || [ -O "$work" ] || { echo "$work is someone else's"; exit 1; }
mkdir -p "$sources_in" "$work/src"

github=https://github.com
sources="
ca9648b3add91f598ae8fecdddc18d8e58adc210efff22fd14a3ed39664aa7da ffmpeg-9.0.3.tar.xz https://ffmpeg.org/releases/ffmpeg-9.0.3.tar.xz
bcfebbfa2b65a6d88dc97ea18117831072373e38b5785a2afb874ed4df5070dd mpv-0.42.0.tar.gz $github/mpv-player/mpv/archive/refs/tags/v0.42.0.tar.gz
f9e62d3774a9c4cfd198ec3abaa88294aaade2e31c04d5ab02bcf4abc98b1df5 libplacebo-7.387.0.tar.gz $github/haasn/libplacebo/archive/refs/tags/v7.387.0.tar.gz
bc54b818e87f49c0b3281dd85d24adaede0e63b4e822e3fbd49c005a38b9595b mbedtls-3.6.8.tar.bz2 $github/Mbed-TLS/mbedtls/releases/download/mbedtls-3.6.8/mbedtls-3.6.8.tar.bz2
2dca25c0e0c837ddf00b52011b3f82cac1e4ddd3ad018227806b0c2288864acc libass-0.17.5.tar.xz $github/libass/libass/releases/download/0.17.5/libass-0.17.5.tar.xz
e2ec49090744383cdbe7df808c1cedaafba06a97be8dc4211fe546ba585f12cb harfbuzz-15.2.0.tar.xz $github/harfbuzz/harfbuzz/releases/download/15.2.0/harfbuzz-15.2.0.tar.xz
1de5e8073d035388b71d0b2d452b1da1f8caeea8a7702997b401fe1b6250727f fribidi-1.0.18.tar.xz $github/fribidi/fribidi/releases/download/v1.0.18/fribidi-1.0.18.tar.xz
93cd47eb719c325107f2d3cf087d06299e944c3b48a40b55537302304dea1dd5 freetype-2.15.0.tar.xz https://download.savannah.gnu.org/releases/freetype/freetype-2.15.0.tar.xz
ca96b1d0ba3f01f55de7231d775892b64994ba061aaeeaaa4f662a390b3abf9e dav1d-1.5.5.tar.xz https://downloads.videolan.org/pub/videolan/dav1d/1.5.5/dav1d-1.5.5.tar.xz
e97a60cfc00a1c147a674b097bb1422abd9fa78a2d9ce3f3fdcc2e78a34ac5f0 uchardet-0.0.8.tar.xz https://www.freedesktop.org/software/uchardet/releases/uchardet-0.0.8.tar.xz
e14a33089712b681d74d94e2a11362643bd7d769ae8f7e7caefe955f57f7eacd fast_float-8.0.2.tar.gz $github/fastfloat/fast_float/archive/refs/tags/v8.0.2.tar.gz
"
echo "$sources" | while read -r sum file url; do
  [ -n "$sum" ] || continue
  [ -f "$sources_in/$file" ] || curl -fsSL -o "$sources_in/$file" "$url"
  echo "$sum  $sources_in/$file" | shasum -a 256 -c - >/dev/null
  rm -rf "$work/src/${file%.tar.*}"
  tar -xf "$sources_in/$file" -C "$work/src"
done
if ! [ -x "$work/tools/bin/meson" ]; then
  python3 -m venv "$work/tools"
  "$work/tools/bin/pip" -q --disable-pip-version-check install --only-binary :all: \
    meson==1.13.1 ninja==1.13.2 pkgconf==3.0.7.post0 Jinja2==3.1.6 MarkupSafe==3.0.4
fi
export PATH="$work/tools/bin:$PATH"

cd "$work/src"
cp "$here/meson.build" uchardet-0.0.8/
rm -rf libplacebo-7.387.0/3rdparty/fast_float
mv fast_float-8.0.2 libplacebo-7.387.0/3rdparty/fast_float
# Its Vulkan placeholder wants Vulkan's own headers; nothing here calls it.
sed -i '' "s#'vulkan/stubs.c'#[]#" libplacebo-7.387.0/src/vulkan/meson.build
patch -s -p1 -d mpv-0.42.0 < "$here/mpv.patch"
# Only tells files on network drives apart. Apple counts it as asking how full
# the disk is, and has no reason that fits.
sed -i '' "s/cc.has_function('fstatfs'.*)}/false}/" mpv-0.42.0/meson.build
patch -s -p1 -d ffmpeg-9.0.3 < "$here/ffmpeg-hdr.patch"
# TLS 1.3 shares its keys between connections, which mpv opens on threads.
for on in MBEDTLS_THREADING_C MBEDTLS_THREADING_PTHREAD; do
  (cd mbedtls-3.6.8 && python3 scripts/config.py set $on)
done

# build <name> <sdk> <arch> <target>
build() {
  local out=$work/$1 sdk clang cc options arch=$3
  sdk=$(xcrun --sdk "$2" --show-sdk-path)
  clang=$(xcrun --sdk "$2" -f clang)
  local flags="-target $4 -isysroot $sdk"
  cc="$clang $flags"
  rm -rf "$out"
  mkdir -p "$out/build"
  export PKG_CONFIG_LIBDIR=$out/lib/pkgconfig
  [ "$arch" = arm64 ] && arch=aarch64
  local list="'-target', '$4', '-isysroot', '$sdk'"
  cat > "$out/cross.ini" <<INI
[binaries]
c = ['$clang', $list]
cpp = ['$clang++', $list]
objc = ['$clang', $list]
objcpp = ['$clang++', $list]
ar = '$(xcrun -f ar)'
strip = '$(xcrun -f strip)'
pkg-config = '$work/tools/bin/pkg-config'
[built-in options]
c_link_args = ['-Wl,-headerpad_max_install_names']
cpp_link_args = ['-Wl,-headerpad_max_install_names']
objc_link_args = ['-Wl,-headerpad_max_install_names']
[host_machine]
system = 'darwin'
subsystem = 'ios'
kernel = 'xnu'
cpu_family = '$arch'
cpu = '$arch'
endian = 'little'
INI
  # one <source> [options]
  one() {
    local name=$1
    shift
    meson setup "$out/build/$name" "$work/src/$name" --cross-file "$out/cross.ini" \
      --prefix "$out" --libdir lib --buildtype release --default-library shared \
      --wrap-mode nofallback -Dauto_features=disabled "$@"
    meson install -C "$out/build/$name"
  }
  options=true
  [ "$arch" = x86_64 ] && options=false # its assembly needs another tool
  one dav1d-1.5.5 -Denable_tools=false -Denable_tests=false -Denable_asm=$options
  one fribidi-1.0.18 -Ddocs=false -Dbin=false -Dtests=false
  one freetype-2.15.0 -Dzlib=system
  one harfbuzz-15.2.0 -Dutilities=disabled -Dtests=disabled -Ddocs=disabled \
    -Dsubset=disabled -Draster=disabled -Dvector=disabled -Dgpu=disabled
  one uchardet-0.0.8
  options=enabled
  [ "$arch" = x86_64 ] && options=disabled
  one libass-0.17.5 -Dcoretext=enabled -Dasm=$options
  one libplacebo-7.387.0 -Ddemos=false -Ddovi=enabled

  cp -R mbedtls-3.6.8 "$out/build/"
  make -j4 -C "$out/build/mbedtls-3.6.8/library" shared SHARED=1 APPLE_BUILD=1 CC="$cc" \
    LDFLAGS=-Wl,-headerpad_max_install_names
  cp "$out/build/mbedtls-3.6.8/library/"*.dylib "$out/lib/"
  cp -R "$out/build/mbedtls-3.6.8/include/"{mbedtls,psa} "$out/include/"

  mkdir "$out/build/ffmpeg"
  # VP9 and AV1 stay with the processor: Honu hasn't tried iOS's own.
  options="--disable-hwaccel=vp9_videotoolbox --disable-hwaccel=av1_videotoolbox"
  [ "$arch" = x86_64 ] && options="$options --disable-x86asm"
  (cd "$out/build/ffmpeg" && "$work/src/ffmpeg-9.0.3/configure" \
    --prefix="$out" --enable-cross-compile --target-os=darwin --arch="$arch" \
    --cc="$cc" --objcc="$cc" --ld="$cc" --as="$cc" --host-cc="$(xcrun --sdk macosx -f clang)" \
    --host-cflags="-isysroot $(xcrun --sdk macosx --show-sdk-path)" \
    --host-ldflags="-isysroot $(xcrun --sdk macosx --show-sdk-path)" \
    --pkg-config="$work/tools/bin/pkg-config" \
    --extra-cflags="-I$out/include" \
    --extra-ldflags="-L$out/lib -Wl,-headerpad_max_install_names" \
    --disable-autodetect --disable-programs --disable-doc --disable-debug --disable-static \
    --enable-shared --enable-pic --enable-small --disable-avdevice \
    --disable-encoders --disable-muxers --disable-devices --disable-filters \
    --enable-filter=overlay,equalizer \
    --enable-version3 --enable-mbedtls --enable-zlib --enable-libdav1d \
    --enable-audiotoolbox --enable-videotoolbox $options &&
    make -j4 && make install)

  one mpv-0.42.0 -Dgpl=false -Dcplayer=false -Dlibmpv=true -Dbuild-date=false \
    -Diconv=enabled -Duchardet=enabled -Dzlib=enabled -Daudiounit=enabled \
    -Dgl=enabled -Dplain-gl=enabled -Dios-gl=enabled
}
echo "Building, about 3 minutes…"
jobs=
start() {
  build "$@" > "$work/$1.log" 2>&1 &
  jobs="$jobs $1:$!"
}
start phone iphoneos arm64 "arm64-apple-ios$min"
start sim iphonesimulator arm64 "arm64-apple-ios$min-simulator"
start intel iphonesimulator x86_64 "x86_64-apple-ios$min-simulator"
failed=
for job in $jobs; do
  wait "${job#*:}" || { tail -30 "$work/${job%:*}.log"; failed=1; }
done
[ -z "$failed" ]

# Each library becomes a framework of its own.
parts="Ass:ass Avcodec:avcodec Avfilter:avfilter Avformat:avformat Avutil:avutil Dav1d:dav1d
Freetype:freetype Fribidi:fribidi Harfbuzz:harfbuzz Mbedcrypto:mbedcrypto Mbedtls:mbedtls
Mbedx509:mbedx509 Mpv:mpv Placebo:placebo Swresample:swresample Swscale:swscale Uchardet:uchardet"
# framework <build> <Name> <library> <folder>
framework() {
  local lib=$work/$1/lib f=$4/$2.framework old part
  mkdir -p "$f"
  cp -L "$lib/lib$3.dylib" "$f/$2"
  chmod u+w "$f/$2"
  install_name_tool -id "@rpath/$2.framework/$2" "$f/$2" 2>/dev/null
  otool -L "$f/$2" | awk 'NR>1{print $1}' | while read -r old; do
    case $old in /usr/lib/* | /System/* | @rpath/*.framework/*) continue ;; esac
    part=$(basename "$old" | sed -E 's/^lib([a-z]+[0-9]*[a-z]*).*/\1/')
    for name in $parts; do
      [ "${name#*:}" = "$part" ] || continue
      name=${name%:*}
      install_name_tool -change "$old" "@rpath/$name.framework/$name" "$f/$2" 2>/dev/null
    done
  done
  otool -l "$f/$2" | awk '/LC_RPATH/{r=1} r&&/ path /{print $2; r=0}' | while read -r old; do
    install_name_tool -delete_rpath "$old" "$f/$2" 2>/dev/null
  done
  strip -x "$f/$2" 2>/dev/null
  if otool -L "$f/$2" | awk 'NR>1{print $1}' | grep -vqE '^(/usr/lib/|/System/|@rpath/[A-Za-z0-9]+\.framework/)'; then
    echo "$2 needs a library that isn't in the app:"
    otool -L "$f/$2"
    exit 1
  fi
}
rm -rf "$work/out" "$work/new"
for name in $parts; do
  part=${name#*:} name=${name%:*}
  for one in phone sim intel; do framework $one $name $part "$work/out/$one"; done
  lipo -create "$work/out/"{sim,intel}"/$name.framework/$name" -output "$work/out/both"
  mv "$work/out/both" "$work/out/sim/$name.framework/$name"
  for one in phone:iPhoneOS sim:iPhoneSimulator; do
    f=$work/out/${one%:*}/$name.framework
    plist=$f/Info.plist
    plutil -create xml1 "$plist"
    for pair in CFBundleExecutable=$name CFBundleName=$name CFBundleIdentifier=dev.honu.mpv.$name \
      CFBundlePackageType=FMWK CFBundleInfoDictionaryVersion=6.0 CFBundleShortVersionString=1.0 \
      CFBundleVersion=1 MinimumOSVersion=$min; do
      plutil -insert "${pair%%=*}" -string "${pair#*=}" "$plist"
    done
    plutil -insert CFBundleSupportedPlatforms -json "[\"${one#*:}\"]" "$plist"
    asks=$(nm -u "$f/$name")
    if echo "$asks" | grep -qE '_(f?statv?fs|f?getattrlist(at|bulk)?)$'; then
      echo "$name asks about the disk, which the privacy file doesn't cover."
      exit 1
    fi
    # Apple wants a privacy file inside each framework that asks for file
    # dates or the clock.
    if echo "$asks" | grep -qE '_(f?stat|lstat|fstatat|mach_absolute_time)$'; then
      cp "$to/../Sources/honu_mpv/PrivacyInfo.xcprivacy" "$f/"
    fi
    if [ $name = Mpv ]; then
      mkdir "$f/Headers" "$f/Modules"
      cp "$work/phone/include/mpv/"*.h "$f/Headers/"
      printf '#include "client.h"\n#include "render.h"\n#include "render_gl.h"\n#include "stream_cb.h"\n' > "$f/Headers/Mpv.h"
      printf 'framework module Mpv {\n  umbrella header "Mpv.h"\n  export *\n  module * { export * }\n}\n' > "$f/Modules/module.modulemap"
    fi
  done
  xcodebuild -create-xcframework -framework "$work/out/phone/$name.framework" \
    -framework "$work/out/sim/$name.framework" -output "$work/new/$name.xcframework" >/dev/null
done
if grep -rlq "/Users/" "$work/new"; then
  echo "A path from this computer is in what was built."
  exit 1
fi
rm -rf "$to"
mv "$work/new" "$to"
echo "$made" > "$to/version"
echo "Done: $(du -sh "$to" | cut -f1)"
