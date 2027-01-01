#!/bin/sh
# DirectX 8~12를 Metal로 그리는 게임용 엔진(engines/wine-devel-11.23-dxmt-fast)을 만든다.
# 기본 엔진(Wine 11.23 공식 빌드, 없으면 받는다)을 복사하고, 고친 Wine 파일과 그래픽 파일(engine/graphics/build.sh)을 넣는다.
# 동기화를 빠르게 고친 ntdll.so와 wineserver(engine/ntdll-sync.patch)도 넣는다. 둘은 서로 짝이라 함께 바꿔야 한다.
# 예전 엔진(wine-devel-11.23-dxmt)이 있으면 건드리지 않는다. 앱에서 엔진을 골라 되돌릴 수 있다.
# 메모장도 BOM 없는 UTF-8 파일을 알아보게 고쳐 두 엔진에 넣는다.
# 쓰던 엔진은 지우지 않고 engines-old/<이름>-<날짜>로 옮긴다. 되돌리려면 윈도우 프로그램을 모두 끄고 그 폴더를 engines/<이름>으로 다시 옮긴다.
# Homebrew의 bison, gettext, llvm, lld, freetype과 engine/graphics/build.sh에 적힌 것이 필요하다. 없으면 무엇을 설치할지 알리고 멈춘다.
set -eu
app=$(cd "$(dirname "$0")/.." && pwd)
home=${WINRUNNER_HOME:-$(dirname "$app")}
base=$home/engines/wine-devel-11.23
name=wine-devel-11.23-dxmt-fast
downloads=$home/downloads
work=$app/.build/engine

# 켜져 있는 프로그램의 엔진을 바꾸면 ntdll.so와 wineserver의 짝이 어긋나 새로 켜는 프로그램이 죽는다. 다 끄고 하게 멈춘다.
stop_if_running() {
  for engine in "$base" "$home/engines/$name"; do
    wine="$engine/Wine Devel.app/Contents/Resources/wine"
    [ -z "$(lsof -t "$wine/bin/wineserver" "$wine/lib/wine/x86_64-unix/ntdll.so" 2>/dev/null)" ] ||
      { echo "이 엔진으로 켠 윈도우 프로그램이 있습니다. 모두 끄고 다시 실행하세요: $engine" >&2; exit 1; }
  done
}
stop_if_running

# 몇십 분 걸리는 일이라 필요한 것이 없으면 처음에 알린다.
brew=$(brew --prefix)
for tool in bison gettext llvm lld freetype; do
  [ -d "$brew/opt/$tool" ] || { echo "먼저 설치하세요: brew install bison gettext llvm lld freetype" >&2; exit 1; }
done
"$app/engine/graphics/build.sh" check

rm -rf "$work"; mkdir -p "$work/build" "$downloads"

fetch() { # 주소, 파일, SHA-256. 체크섬이 다르면 멈춘다.
  [ -f "$2" ] || { curl -fL "$1" -o "$2.part" && mv "$2.part" "$2"; }
  echo "$3  $2" | shasum -a 256 -c -
}
fetch https://dl.winehq.org/wine/source/11.x/wine-11.23.tar.xz "$downloads/wine-11.23.tar.xz" \
  b3eeee8837383b3eefb65e5b95851a2568d1dc54702cb100207dd0082b1a227f

# 기본 엔진. 앱은 manifest.json이 있는 폴더만 엔진으로 본다.
if [ ! -d "$base" ]; then
  fetch https://github.com/Gcenx/macOS_Wine_builds/releases/download/11.23/wine-devel-11.23-macos-x64.tar.xz \
    "$downloads/wine-devel-11.23-macos-x64.tar.xz" 65b8b5c9a3efce2c9048e3f1210d2e16800266fd641b4ed608a74332fad23a40
  mkdir -p "$work/base" "$home/engines"
  tar xJf "$downloads/wine-devel-11.23-macos-x64.tar.xz" -C "$work/base"
  [ -x "$work/base/Wine Devel.app/Contents/Resources/wine/bin/wine" ] || { echo "받은 기본 엔진의 모양이 다릅니다." >&2; exit 1; }
  cat > "$work/base/manifest.json" <<JSON
{
  "formatVersion": 1,
  "id": "wine-devel-11.23",
  "name": "Wine Devel",
  "version": "11.23",
  "cpuMode": "rosetta",
  "supports32Bit": true,
  "directXVersions": [],
  "winePath": "Wine Devel.app/Contents/Resources/wine/bin/wine",
  "wineserverPath": "Wine Devel.app/Contents/Resources/wine/bin/wineserver"
}
JSON
  mv "$work/base" "$base"
fi

# wineserver가 파일 변경을 알아채는 데 쓰는 libinotify(MIT)의 머리 파일. 라이브러리는 받아 둔 엔진에 들어 있다.
fetch https://raw.githubusercontent.com/libinotify-kqueue/libinotify-kqueue/20240724/sys/inotify.h \
  "$downloads/libinotify-20240724.h" 8b59eb4e1c93299a20855b4eeae7903162b486a60ff8e11221b21a7364dbf0d4

tar xJf "$downloads/wine-11.23.tar.xz" -C "$work"
patch -d "$work/wine-11.23" -p1 < "$app/engine/winemac-dxmt.patch"
patch -d "$work/wine-11.23" -p1 < "$app/engine/winemac-mac-apps.patch"
patch -d "$work/wine-11.23" -p1 < "$app/engine/winemac-windows-mode.patch"
patch -d "$work/wine-11.23" -p1 < "$app/engine/notepad-utf8.patch"
patch -d "$work/wine-11.23" -p1 < "$app/engine/winemac-start-race.patch"
patch -d "$work/wine-11.23" -p1 < "$app/engine/winemac-previews.patch"
patch -d "$work/wine-11.23" -p1 < "$app/engine/winemac-letter-keys.patch"
patch -d "$work/wine-11.23" -p1 < "$app/engine/ntdll-sync.patch"
patch -d "$work/wine-11.23" -p1 < "$app/engine/ntdll-sync-fixes.patch"
patch -d "$work/wine-11.23" -p1 < "$app/engine/ntdll-vulkan.patch"
patch -d "$work/wine-11.23" -p1 < "$app/engine/ntdll-rosetta-suspend.patch"
patch -d "$work/wine-11.23" -p1 < "$app/engine/wow64cpu-rosetta.patch"
patch -d "$work/wine-11.23" -p1 < "$app/engine/mfreadwrite-shared.patch"
patch -d "$work/wine-11.23" -p1 < "$app/engine/msvproc-chroma.patch"
patch -d "$work/wine-11.23" -p1 < "$app/engine/winegstreamer-nv12.patch"
patch -d "$work/wine-11.23" -p1 < "$app/engine/winecoreaudio-follow-default.patch"
patch -d "$work/wine-11.23" -p1 < "$app/engine/rtworkq-io-threads.patch"
patch -d "$work/wine-11.23" -p1 < "$app/engine/winhttp-local-wpad.patch"
# 고치지 않은 윈도우 프로그램이 그대로 돌아가게 하는 것들. 이유는 각 파일의 앞부분에 있다.
for fix in winemac-remote-layer dwrite-names-and-emoji kernelbase-korean-era wineserver-empty-relocs ntdll-writecopy ntdll-font-paths; do
  patch -d "$work/wine-11.23" -p1 < "$app/engine/$fix.patch"
done
# 레지스트리 저장 때 멈추지 않게, 소리 지연을 게임별로 줄일 수 있게, 파일과 기다림과 시작을 빠르게,
# 화면 크기를 바꾸는 게임이 비율대로 가운데에 나오게 한다. 순서를 지켜야 한다.
for fix in wineserver-background-save mmdevapi-app-period ntdll-fast-clock ntdll-files wineserver-fd ntdll-waits \
  win32u-message-queue win32u-start-time win32u-emulate-modes winemac-scaled-raw-mouse; do
  patch -d "$work/wine-11.23" -p1 < "$app/engine/$fix.patch"
done
# MPC-HC, ShareX, Notepad3, Rainmeter가 켜지자마자 꺼지던 것을 고친다. 위의 것들 다음에 넣어야 한다.
# 키운 전체 화면의 커서 자리, PS 패드, 소리 지연도 여기서 고친다.
for fix in win32u-menu-lock ntdll-msync-signaled-first ntdll-mui kernelbase-directory-changes-ex \
  win32u-scaled-cursor-present win32u-cursor-centered-mode winebus-playstation-xinput winecoreaudio-small-io; do
  patch -d "$work/wine-11.23" -p1 < "$app/engine/$fix.patch"
done
# 무료 게임 네 개에서 찾은 것: OpenGL 게임이 켤 때 멈춤, 셰이더 번역(DirectX 9~12)의 빠진 기능과 틀린 계산과 느린 속도,
# 전체 화면 확장이 없다고 꺼지는 Vulkan 프로그램. 시험은 engine/tests/glswitch.cpp, dx7.cpp.
for fix in winemac-opengl-start-hang vkd3d-shader-hlsl winevulkan-full-screen-exclusive; do
  patch -d "$work/wine-11.23" -p1 < "$app/engine/$fix.patch"
done
# 맥에서 쓰던 대로 Command+C, V, X, A, Z를 윈도우 프로그램에서도 쓴다.
patch -d "$work/wine-11.23" -p1 < "$app/engine/winemac-command-shortcuts.patch"
# 작업 여러 개가 서로를 기다리는 프로그램이 멈추지 않게 하고(스레드 풀), 1ms 타이머를 많이 쓸 때 wineserver의 CPU를 줄인다.
for fix in ntdll-thread-pool wineserver-timers; do
  patch -d "$work/wine-11.23" -p1 < "$app/engine/$fix.patch"
done
# 언리얼 5 게임의 영상이 검게 나오지 않게 하고, 쓰는 메모리를 맥의 가상 주소 크기 대신 실제 크기로 답한다.
for fix in winegstreamer-2d-samples ntdll-memory-usage; do
  patch -d "$work/wine-11.23" -p1 < "$app/engine/$fix.patch"
done
# 메모장이 옛 한글 파일의 마지막 글자를 깨뜨리던 것과, 위의 패치들에 남아 있던 문제를 고친다. 이유는 각 파일의 앞부분에 있다.
for fix in notepad-ansi-tail win32u-menu-lock-copy ntdll-msync-remove-wait ntdll-thread-pool-load; do
  patch -d "$work/wine-11.23" -p1 < "$app/engine/$fix.patch"
done
# 작업이 몰릴 때 스레드가 지나치게 느는 것, 기다림을 바꾼 뒤 신호가 사라지는 것, 타이머를 쓴 프로그램이 쉬는 동안 CPU를 쓰는 것,
# 맥의 시간대를 틀리게 고르는 것을 고치고, 켜지는 시간과 짧은 자물쇠를 빠르게 한다. 순서를 지켜야 한다.
for fix in ntdll-thread-pool-reuse ntdll-lost-wait-signal ntdll-long-timeouts ntdll-mac-timezone win32u-registry-fonts ntdll-srw-spin; do
  patch -d "$work/wine-11.23" -p1 < "$app/engine/$fix.patch"
done
# 맥에서 복사한 파일을 윈도우 프로그램에 붙일 수 있게 하고, 자모가 풀린 한글과 위아래가 거꾸로 적힌 그림을 바로잡는다.
patch -d "$work/wine-11.23" -p1 < "$app/engine/winemac-clipboard.patch"
# Command를 누른 채 다른 창으로 옮겨도 Ctrl이나 Alt가 눌린 채 남지 않게 한다.
patch -d "$work/wine-11.23" -p1 < "$app/engine/winemac-command-focus.patch"
mkdir -p "$work/inotify/sys"
cp "$downloads/libinotify-20240724.h" "$work/inotify/sys/inotify.h"
ln -s "$base/Wine Devel.app/Contents/Resources/wine/lib/libinotify.0.dylib" "$work/inotify/libinotify.dylib"

# 몇 파일만 쓰므로 나머지 기능은 끄고 설정한다. winegstreamer는 DLL만 만들어서 GStreamer 없이도 된다. pipe2는 새 SDK에만 있어 옛 macOS에서 죽으므로 끈다(공식 빌드도 같다).
export MACOSX_DEPLOYMENT_TARGET=10.15
export PATH="$brew/opt/bison/bin:$brew/opt/gettext/bin:$brew/opt/llvm/bin:$brew/opt/lld/bin:/usr/bin:/bin:/usr/sbin:/sbin"
cd "$work/build"
arch -x86_64 ../wine-11.23/configure --build=x86_64-apple-darwin --enable-archs=i386,x86_64 \
  --without-freetype --without-x --without-gstreamer --enable-winegstreamer --without-gnutls --without-sdl \
  CC="/usr/bin/clang -arch x86_64" OBJC="/usr/bin/clang -arch x86_64" \
  INOTIFY_CFLAGS="-I$work/inotify" INOTIFY_LIBS="-L$work/inotify -linotify" ac_cv_func_pipe2=no > configure.log 2>&1
# win32u.so는 글꼴(FreeType)과 Vulkan 설정이 있어야 한다. 빠지면 글자가 하나도 안 나온다. Homebrew의 freetype 머리 파일이 필요하다.
sed -i '' -e 's|/\* #undef HAVE_FT2BUILD_H \*/|#define HAVE_FT2BUILD_H 1|' \
  -e 's|/\* #undef SONAME_LIBFREETYPE \*/|#define SONAME_LIBFREETYPE "libfreetype.6.dylib"|' \
  -e 's|/\* #undef SONAME_LIBVULKAN \*/|#define SONAME_LIBVULKAN "libvulkan.1.dylib"|' include/config.h
export C_INCLUDE_PATH="$brew/opt/freetype/include/freetype2"
arch -x86_64 /usr/bin/make -j8 dlls/winemac.drv/winemac.so dlls/winecoreaudio.drv/winecoreaudio.so programs/notepad/x86_64-windows/notepad.exe programs/notepad/i386-windows/notepad.exe \
  dlls/win32u/win32u.so dlls/ntdll/x86_64-windows/ntdll.dll dlls/ntdll/i386-windows/ntdll.dll \
  dlls/mmdevapi/x86_64-windows/mmdevapi.dll dlls/mmdevapi/i386-windows/mmdevapi.dll dlls/winebus.sys/x86_64-windows/winebus.sys \
  dlls/ntdll/ntdll.so server/wineserver dlls/wow64cpu/x86_64-windows/wow64cpu.dll \
  dlls/mfreadwrite/x86_64-windows/mfreadwrite.dll dlls/msvproc/x86_64-windows/msvproc.dll \
  dlls/winegstreamer/x86_64-windows/winegstreamer.dll \
  dlls/rtworkq/x86_64-windows/rtworkq.dll dlls/rtworkq/i386-windows/rtworkq.dll \
  dlls/dwrite/x86_64-windows/dwrite.dll dlls/dwrite/i386-windows/dwrite.dll \
  dlls/kernelbase/x86_64-windows/kernelbase.dll dlls/kernelbase/i386-windows/kernelbase.dll \
  dlls/kernel32/x86_64-windows/kernel32.dll dlls/kernel32/i386-windows/kernel32.dll \
  dlls/wined3d/x86_64-windows/wined3d.dll dlls/wined3d/i386-windows/wined3d.dll \
  dlls/winevulkan/x86_64-windows/winevulkan.dll dlls/winevulkan/i386-windows/winevulkan.dll \
  dlls/winhttp/x86_64-windows/winhttp.dll dlls/winhttp/i386-windows/winhttp.dll > make.log 2>&1
strings - dlls/win32u/win32u.so | grep -q libfreetype.6 || { echo "win32u.so에 글꼴 설정이 빠졌습니다." >&2; exit 1; }

# DirectX 8~12 파일. 처음에는 LLVM까지 만들어 오래 걸리고, 다음부터는 .build/graphics에 남은 것을 쓴다.
"$app/engine/graphics/build.sh" "$work/wine-11.23" "$work/build"
graphics=${GFX_WORK:-$app/.build/graphics}/pack

stop_if_running # 만드는 사이에 켰을 수도 있다.

# 기본 엔진도 윈도우 모드에서만 창이 보이도록 맥 창 코드만 바꾼다. 원본은 winemac.so.orig로 남긴다.
unix="Wine Devel.app/Contents/Resources/wine/lib/wine/x86_64-unix"
[ -f "$base/$unix/winemac.so.orig" ] || cp -p "$base/$unix/winemac.so" "$base/$unix/winemac.so.orig"
cp dlls/winemac.drv/winemac.so "$base/$unix/winemac.so.new"
mv "$base/$unix/winemac.so.new" "$base/$unix/winemac.so"
windows="Wine Devel.app/Contents/Resources/wine/lib/wine/x86_64-windows"
[ -f "$base/$windows/notepad.exe.orig" ] || cp -p "$base/$windows/notepad.exe" "$base/$windows/notepad.exe.orig"
cp programs/notepad/x86_64-windows/notepad.exe "$base/$windows/notepad.exe.new"
mv "$base/$windows/notepad.exe.new" "$base/$windows/notepad.exe"

new=$work/$name
cp -Rc "$base" "$new" # APFS 복사라 디스크를 거의 더 쓰지 않는다.
lib="$new/Wine Devel.app/Contents/Resources/wine/lib/wine"
cp dlls/winemac.drv/winemac.so "$lib/x86_64-unix/"
# 이어폰을 뺐다 꽂아도 게임 소리가 지금 쓰는 출력 장치로 따라가게 한다.
cp dlls/winecoreaudio.drv/winecoreaudio.so "$lib/x86_64-unix/"
wine="$new/Wine Devel.app/Contents/Resources/wine"
cp -R "$graphics/lib" "$graphics/share" "$wine/"
# Rosetta에서 다른 스레드가 멈춰 세운 순간 스레드가 끝없이 도는 오류도 고쳤다(스팀이 코어 하나를 계속 쓰던 것). 시험은 engine/tests/suspend-spin.c.
cp dlls/ntdll/ntdll.so dlls/win32u/win32u.so "$lib/x86_64-unix/"
cp dlls/mmdevapi/x86_64-windows/mmdevapi.dll dlls/winebus.sys/x86_64-windows/winebus.sys "$lib/x86_64-windows/"
# 32비트 프로그램도 게임별 소리 지연 설정을 따르고, 32비트 프로그램이 연 메모장도 한글 파일을 바로 읽게 한다.
cp dlls/mmdevapi/i386-windows/mmdevapi.dll programs/notepad/i386-windows/notepad.exe "$lib/i386-windows/"
# Rosetta에서 32비트 프로그램이 64비트 코드로 넘어갈 때 잘못된 모드로 이어져 무한 반복하는 오류를 막는다.
cp dlls/wow64cpu/x86_64-windows/wow64cpu.dll "$lib/x86_64-windows/"
# Unity 게임의 영상이 까맣게 나오거나 색이 번지지 않게 한다. 64비트 게임에만 적용된다.
cp dlls/mfreadwrite/x86_64-windows/mfreadwrite.dll dlls/msvproc/x86_64-windows/msvproc.dll "$lib/x86_64-windows/"
# 언리얼 게임이 영상을 재생하지 못해 멈추지 않게 한다(DXMT에는 NV12 텍스처가 없다). 64비트 게임에만 적용된다.
cp dlls/winegstreamer/x86_64-windows/winegstreamer.dll "$lib/x86_64-windows/"
# 영상 여러 개를 동시에 열 때와, 스팀이 켜지며 없는 주소를 찾을 때 멈추지 않게 한다.
for arch in x86_64 i386; do
  cp dlls/rtworkq/$arch-windows/rtworkq.dll dlls/winhttp/$arch-windows/winhttp.dll "$lib/$arch-windows/"
  # 크롬 기반 프로그램에서 이모지가 네모로, Consolas나 맑은 고딕이 Arial로 나오지 않게 한다.
  cp dlls/dwrite/$arch-windows/dwrite.dll "$lib/$arch-windows/"
  # 한국어 윈도우에서 Inno Setup 7으로 만든 설치 프로그램이 켜지자마자 죽지 않게 한다.
  cp dlls/kernelbase/$arch-windows/kernelbase.dll dlls/ntdll/$arch-windows/ntdll.dll "$lib/$arch-windows/"
  cp dlls/kernel32/$arch-windows/kernel32.dll "$lib/$arch-windows/"
  # 셰이더 번역기(d3dcompiler)는 wined3d.dll 안에 있다.
  cp dlls/wined3d/$arch-windows/wined3d.dll dlls/winevulkan/$arch-windows/winevulkan.dll "$lib/$arch-windows/"
done
cp "$app/engine/fonts/TwemojiMozilla.ttf" "$wine/share/wine/fonts/"
cp "$app/engine/fonts/LICENSE.md" "$wine/share/wine/fonts/TwemojiMozilla-LICENSE.md"
# .NET Framework 프로그램이 켜지다가 가끔(약 15번에 한 번) 꺼지지 않게 한다. 이름표가 있어야 이미 있는 보틀도 새로 받는다.
mono="$wine/share/wine/mono/wine-mono-11.3.0"
python3 "$app/engine/mono-assembly-load.py" "$mono/lib/mono/4.5/mscorlib.dll"
printf ' assembly-load' > "$mono/winrunner-fix"
cp server/wineserver "$wine/bin/"
# 공식 빌드처럼 엔진에 든 라이브러리를 찾게 한다.
install_name_tool -add_rpath @loader_path/../../ "$lib/x86_64-unix/ntdll.so"
install_name_tool -add_rpath @loader_path/../../ "$lib/x86_64-unix/win32u.so"
install_name_tool -change libinotify.dylib @rpath/libinotify.0.dylib -add_rpath @loader_path/../lib "$wine/bin/wineserver"
codesign -f -s - "$lib/x86_64-unix/ntdll.so" "$lib/x86_64-unix/win32u.so" "$wine/bin/wineserver"
"$wine/bin/wineserver" --version

# DXMT_*: 레티나 화면에서 게임이 반쪽 해상도를 거칠게 늘린 모래알처럼 보이지 않게 MetalFX로 2배 키운다. 스팀 창은 빼 둔다.
cat > "$new/manifest.json" <<JSON
{
  "formatVersion": 1,
  "id": "$name",
  "name": "Wine Devel + DXMT + DXVK + msync",
  "version": "11.23",
  "cpuMode": "rosetta",
  "supports32Bit": true,
  "directXVersions": [8, 9, 10, 11, 12],
  "winePath": "Wine Devel.app/Contents/Resources/wine/bin/wine",
  "wineserverPath": "Wine Devel.app/Contents/Resources/wine/bin/wineserver",
  "environment": {
    "WINEMSYNC": "1",
    "DXMT_METALFX_SPATIAL_SWAPCHAIN": "1",
    "DXMT_CONFIG": "[BlueArchive.exe];d3d11.preferredMaxFrameRate=60;[cs2.exe];d3d11.asyncPipelines=True;[steam.exe];d3d11.metalSpatialUpscaleFactor=1;[steamwebhelper.exe];d3d11.metalSpatialUpscaleFactor=1;[steamwebhelper_real.exe];d3d11.metalSpatialUpscaleFactor=1"
  }
}
JSON
stop_if_running
# 쓰던 엔진은 engines 밖에 둔다. engines 안에 있으면 앱이 같은 이름의 엔진 둘을 보게 된다.
old=
if [ -e "$home/engines/$name" ]; then
  old="$home/engines-old/$name-$(date +%Y%m%d-%H%M%S)"
  mkdir -p "$home/engines-old"
  mv "$home/engines/$name" "$old"
fi
mv "$new" "$home/engines/$name" || { [ -z "$old" ] || mv "$old" "$home/engines/$name"; echo "새 엔진을 넣지 못해 쓰던 엔진을 그대로 두었습니다." >&2; exit 1; }
cd "$app"; rm -rf "$work"
"$app/scripts/warm-engine.sh" "$home/engines/$name"
echo "만든 엔진: $home/engines/$name"
[ -z "$old" ] || echo "쓰던 엔진: $old (새 엔진이 잘 되면 지워도 된다)"
