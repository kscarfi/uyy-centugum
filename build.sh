#!/bin/bash
# Builds "build/Uyy Çentuğum!.app". With "dmg" it also makes the installer image.
set -euo pipefail
cd "$(dirname "$0")"
NAME="Uyy Çentuğum!"
B="$PWD/build"; W="$B/work"; APP="$B/$NAME.app"
mkdir -p "$W"; rm -rf "$APP"
OPT=-O; [[ "${1:-}" == dev ]] && OPT="-Onone -DDEV"   # "dev" builds faster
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
cp Helper/nowplaying.pl "$APP/Contents/Resources/"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# Test builds get their own identity, so they never touch the installed app's data.
[[ "${1:-}" == dev ]] && plutil -replace CFBundleIdentifier -string app.centik.Centik.dev "$APP/Contents/Info.plist"
if [[ ! "$W/AppIcon.icns" -nt Resources/icon.swift ]]; then
  mkdir -p "$W/AppIcon.iconset"
  swiftc "${FLAGS[@]}" Resources/icon.swift -o "$W/icon" && "$W/icon" "$W/AppIcon.iconset"
  iconutil -c icns "$W/AppIcon.iconset" -o "$W/AppIcon.icns"
fi
cp "$W/AppIcon.icns" "$APP/Contents/Resources/"
codesign --force -s - "$APP/Contents/Resources/NowPlaying.dylib"
codesign --force -s - "$APP"
if [[ "${1:-}" == dmg ]]; then
  rm -rf "$W/dmg" "$B/$NAME.dmg"; mkdir "$W/dmg"
  cp -R "$APP" "$W/dmg/"; ln -s /Applications "$W/dmg/Uygulamalar"
  hdiutil create -quiet -volname "$NAME" -srcfolder "$W/dmg" -format UDZO "$B/$NAME.dmg"
fi
echo "Hazır: $B"
