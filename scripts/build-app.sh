#!/bin/sh
# dist/WinRunner.app과, 열면 바로 윈도우 모드로 가는 dist/윈도우.app을 만든다. 이 맥의 작업 폴더 경로가 들어가고 이 맥에서만 쓰는 임시 서명을 하므로, 다른 맥에서는 거기서 새로 만든다.
# 'debug'를 붙이면 자동 조작 시험(Sources/App/SelfTest.swift)이 든 .build/debug-app/WinRunner.app을 만든다.
set -eu
cd "$(dirname "$0")/.."
home=$(cd .. && pwd)
config=${1:-release}
swift build -c "$config"
bin=$(swift build -c "$config" --show-bin-path)
app=dist/WinRunner.app
id=local.winrunner.app
# 시험용 앱이 진짜 앱의 설정을 바꾸지 않게 따로 이름을 준다.
if [ "$config" = debug ]; then app=.build/debug-app/WinRunner.app; id=local.winrunner.debug; fi
final=$app; app=$(dirname "$final")/new/WinRunner.app # 켜져 있는 앱이 만들다 만 파일을 열지 않게, 다 만든 뒤 한 번에 바꾼다.
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$bin/WinRunnerApp" "$app/Contents/MacOS/WinRunner"
plist="$app/Contents/Info.plist"
/usr/libexec/PlistBuddy \
  -c "Add :CFBundleExecutable string WinRunner" \
  -c "Add :CFBundleIdentifier string $id" \
  -c "Add :NSMicrophoneUsageDescription string 게임과 프로그램의 음성 대화에 마이크를 씁니다." \
  -c "Add :CFBundleName string WinRunner" \
  -c "Add :CFBundlePackageType string APPL" \
  -c "Add :CFBundleShortVersionString string 0.1" \
  -c "Add :CFBundleVersion string 1" \
  -c "Add :CFBundleDevelopmentRegion string ko" \
  -c "Add :LSMinimumSystemVersion string 15.0" \
  -c "Add :NSHighResolutionCapable bool true" "$plist" >/dev/null
/usr/libexec/PlistBuddy \
  -c "Add :NSAppTransportSecurity dict" \
  -c "Add :NSAppTransportSecurity:NSAllowsArbitraryLoadsInWebContent bool true" \
  -c "Add :CFBundleURLTypes array" \
  -c "Add :CFBundleURLTypes:0:CFBundleURLName string $id" \
  -c "Add :CFBundleURLTypes:0:CFBundleURLSchemes array" \
  -c "Add :CFBundleURLTypes:0:CFBundleURLSchemes:0 string winrunner" \
  -c "Add :WinRunnerHome string $home" "$plist" >/dev/null
mkdir -p "$app/Contents/Resources"
swift scripts/draw-icon.swift .build/icon.iconset
iconutil -c icns .build/icon.iconset -o "$app/Contents/Resources/icon.icns"
/usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string icon" "$plist"

# WinRunner가 멈춰도 작업 관리자를 여는 지킴이. 같은 실행 파일을 이름이 다른 작은 앱으로 넣는다.
keeper="$app/Contents/Helpers/TaskManager.app"
mkdir -p "$keeper/Contents/MacOS"
cp "$bin/WinRunnerApp" "$keeper/Contents/MacOS/TaskManager"
/usr/libexec/PlistBuddy \
  -c "Add :CFBundleExecutable string TaskManager" \
  -c "Add :CFBundleIdentifier string $id.tasks" \
  -c "Add :CFBundleName string 작업 관리자" \
  -c "Add :CFBundlePackageType string APPL" \
  -c "Add :CFBundleVersion string 1" \
  -c "Add :CFBundleDevelopmentRegion string ko" \
  -c "Add :LSMinimumSystemVersion string 15.0" \
  -c "Add :LSUIElement bool true" \
  -c "Add :NSHighResolutionCapable bool true" \
  -c "Add :WinRunnerHome string $home" "$keeper/Contents/Info.plist" >/dev/null
codesign --force --sign - "$keeper"
codesign --force --sign - "$app"
rm -rf "$final"; mv "$app" "$final"; rmdir "$(dirname "$app")"; app=$final

launcher=$(dirname "$app")/윈도우.app
rm -rf "$launcher"
mkdir -p "$launcher/Contents/MacOS" "$launcher/Contents/Resources"
cp "$bin/WinRunnerLauncher" "$launcher/Contents/MacOS/"
cp "$app/Contents/Resources/icon.icns" "$launcher/Contents/Resources/"
/usr/libexec/PlistBuddy \
  -c "Add :CFBundleExecutable string WinRunnerLauncher" \
  -c "Add :CFBundleIdentifier string $id.launcher" \
  -c "Add :CFBundleName string 윈도우" \
  -c "Add :CFBundleIconFile string icon" \
  -c "Add :CFBundlePackageType string APPL" \
  -c "Add :CFBundleVersion string 1" \
  -c "Add :LSMinimumSystemVersion string 15.0" \
  -c "Add :LSUIElement bool true" \
  -c "Add :NSHighResolutionCapable bool true" \
  -c "Add :WinRunnerApp string $PWD/$app" "$launcher/Contents/Info.plist" >/dev/null
codesign --force --sign - "$launcher"
echo "$PWD/$app"
