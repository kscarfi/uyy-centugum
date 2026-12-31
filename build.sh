#!/bin/bash
# Builds "build/Uyy Çentuğum!.app". With "dmg" it also makes the installer image.
set -euo pipefail
cd "$(dirname "$0")"
NAME="Uyy Çentuğum!"
B="$PWD/build"; W="$B/work"; APP="$B/$NAME.app"
mkdir -p "$W"; rm -rf "$APP"
OPT=-O; [[ "${1:-}" == dev ]] && OPT="${CENTIK_OPT:--Onone} -DDEV"   # "dev" builds faster
FLAGS=($OPT -enable-bare-slash-regex -swift-version 5 -target arm64-apple-macos14.0 -module-cache-path "$W/cache")
# Some Command Line Tools installs keep an old duplicate module map that breaks
# every Swift build. Hide it for this build only; nothing on the system changes.
D=/Library/Developer/CommandLineTools/usr/include/swift
if [[ -f $D/module.modulemap && -f $D/bridging.modulemap ]]; then
  : > "$W/empty.modulemap"
  printf '{"version":0,"case-sensitive":"false","roots":[{"type":"directory","name":"%s","contents":[{"type":"file","name":"module.modulemap","external-contents":"%s"}]}]}' "$D" "$W/empty.modulemap" > "$W/vfs.yaml"
  FLAGS+=(-vfsoverlay "$W/vfs.yaml" -Xcc -ivfsoverlay -Xcc "$W/vfs.yaml")
fi
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# Marking the build as SDK 26 gives windows and controls the current macOS look.
swiftc "${FLAGS[@]}" -j 8 -Xlinker -platform_version -Xlinker macos -Xlinker 14.0 -Xlinker 26.0 Sources/*.swift -o "$APP/Contents/MacOS/Centik" & P1=$!
clang -fobjc-arc -dynamiclib -arch arm64 -arch arm64e -mmacosx-version-min=14.0 -framework Foundation Helper/NowPlaying.m -o "$APP/Contents/Resources/NowPlaying.dylib" & P2=$!
wait $P1; wait $P2
cp Helper/nowplaying.pl Resources/emoji-tr.txt Resources/emoji-en.txt Resources/en.txt "$APP/Contents/Resources/"
cp -R Resources/tr.lproj Resources/en.lproj "$APP/Contents/Resources/"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# Test builds get their own identity, so they never touch the installed app's data.
[[ "${1:-}" == dev ]] && plutil -replace CFBundleIdentifier -string app.centik.Centik.dev "$APP/Contents/Info.plist"
if [[ ! "$W/AppIcon.icns" -nt Resources/icon.swift ]]; then
  mkdir -p "$W/AppIcon.iconset"
  swiftc "${FLAGS[@]}" Resources/icon.swift -o "$W/icon" && "$W/icon" "$W/AppIcon.iconset"
  iconutil -c icns "$W/AppIcon.iconset" -o "$W/AppIcon.icns"
fi
cp "$W/AppIcon.icns" "$APP/Contents/Resources/"
# With a Developer ID in CENTIK_SIGN the result can be notarized by Apple; without one it is
# signed for local use and macOS warns on the first launch.
if [[ -n "${CENTIK_SIGN:-}" ]]; then
  codesign --force --options runtime --timestamp -s "$CENTIK_SIGN" "$APP/Contents/Resources/NowPlaying.dylib"
  codesign --force --options runtime --timestamp --entitlements Resources/Centik.entitlements -s "$CENTIK_SIGN" "$APP"
else
  # CENTIK_SELF is our own certificate: macOS still warns on a first download, but sees every
  # version as the same app, so permissions survive updates. "-" ties them to one build.
  codesign --force -s "${CENTIK_SELF:--}" "$APP/Contents/Resources/NowPlaying.dylib"
  codesign --force -s "${CENTIK_SELF:--}" "$APP"
fi
if [[ "${1:-}" == dmg ]]; then
  rm -f "${B:?}/${NAME:?}.dmg"
  swiftc "${FLAGS[@]}" Resources/dmg.swift -o "$W/zemin" && "$W/zemin" "$W"
  tiffutil -cathidpicheck "$W/zemin.png" "$W/zemin@2x.png" -out "$W/zemin.tiff" 2> /dev/null
  # dmgbuild lays out the window without needing Finder. It stays inside build/.
  # It needs Python 3.11 or newer; without it the image is plain but works.
  [[ -x "$W/venv/bin/dmgbuild" ]] || { python3 -m venv "$W/venv" && "$W/venv/bin/pip" install -q dmgbuild==2.0.0; } || echo "dmgbuild kurulamadı, pencere sade olacak."
  if [[ ! -x "$W/venv/bin/dmgbuild" ]]; then
    mkdir -p "$W/dmg"; ditto "$APP" "$W/dmg/$NAME.app"; ln -sfn /Applications "$W/dmg/Uygulamalar"
    hdiutil create -quiet -volname "$NAME" -srcfolder "$W/dmg" -format UDZO "$B/$NAME.dmg"
  else
    "$W/venv/bin/dmgbuild" -s Resources/dmg.py -D app="$APP" -D icon="$W/AppIcon.icns" -D background="$W/zemin.tiff" "$NAME" "$B/$NAME.dmg" > /dev/null
  fi
fi
echo "Hazır: $B"
