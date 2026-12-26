#!/bin/sh
# The video engine (libmdk) comes set to look in Homebrew's folders too, so on
# a Mac with FFmpeg installed Honu ran a mix of its own copy and that one.
# Take those folders out, and its two plugins that look for RED's and
# Blackmagic's own software: Honu uses only what's inside the app.
set -e
mdk="$TARGET_BUILD_DIR/$FRAMEWORKS_FOLDER_PATH/mdk.framework"
for plugin in braw r3d; do
  if [ -e "$mdk/Versions/A/libmdk-$plugin.dylib" ]; then
    rm "$mdk/Versions/A/libmdk-$plugin.dylib"
    changed=1
  fi
done
for lib in "$mdk"/Versions/A/mdk "$mdk"/Versions/A/*.dylib; do
  for folder in /opt/homebrew/lib /usr/local/lib; do
    if otool -l "$lib" | grep -q "path $folder "; then
      install_name_tool -delete_rpath "$folder" "$lib"
      changed=1
    fi
  done
  # Changing a library breaks its signature.
  if [ -n "$changed" ]; then codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" "$lib"; fi
done
if [ -n "$changed" ]; then codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" "$mdk"; fi
