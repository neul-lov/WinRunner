#!/bin/sh
# dist/WinRunner.app을 만든다. 이 맥에서만 쓰는 임시 서명을 한다.
set -eu
cd "$(dirname "$0")/.."
home=$(cd .. && pwd)
swift build -c release
bin=$(swift build -c release --show-bin-path)
app=dist/WinRunner.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$bin/WinRunnerApp" "$app/Contents/MacOS/WinRunner"
plist="$app/Contents/Info.plist"
/usr/libexec/PlistBuddy \
  -c "Add :CFBundleExecutable string WinRunner" \
  -c "Add :CFBundleIdentifier string local.winrunner.app" \
  -c "Add :CFBundleName string WinRunner" \
  -c "Add :CFBundlePackageType string APPL" \
  -c "Add :CFBundleShortVersionString string 0.1" \
  -c "Add :CFBundleVersion string 1" \
  -c "Add :CFBundleDevelopmentRegion string ko" \
  -c "Add :LSMinimumSystemVersion string 15.0" \
  -c "Add :NSHighResolutionCapable bool true" \
  -c "Add :WinRunnerHome string $home" "$plist" >/dev/null
codesign --force --sign - "$app"
echo "$PWD/$app"
