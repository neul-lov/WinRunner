#!/bin/sh
# DirectX 10, 11을 Metal로 그리는 엔진(engines/wine-devel-11.23-dxmt)을 만든다.
# 받아 둔 Wine 11.23 엔진을 복사하고, DXMT와 함께 쓰도록 고친 맥 창 코드(winemac.so)와 DXMT 파일을 넣는다.
# 메모장도 BOM 없는 UTF-8 파일을 알아보게 고쳐 두 엔진에 넣는다.
# Homebrew의 bison, gettext, llvm, lld가 필요하다.
set -eu
app=$(cd "$(dirname "$0")/.." && pwd)
home=${WINRUNNER_HOME:-$(dirname "$app")}
base=$home/engines/wine-devel-11.23
name=wine-devel-11.23-dxmt
downloads=$home/downloads
work=$app/.build/engine
rm -rf "$work"; mkdir -p "$work/build" "$work/dxmt" "$downloads"

fetch() { # 주소, 파일, SHA-256. 체크섬이 다르면 멈춘다.
  [ -f "$2" ] || { curl -fL "$1" -o "$2.part" && mv "$2.part" "$2"; }
  echo "$3  $2" | shasum -a 256 -c -
}
fetch https://dl.winehq.org/wine/source/11.x/wine-11.23.tar.xz "$downloads/wine-11.23.tar.xz" \
  b3eeee8837383b3eefb65e5b95851a2568d1dc54702cb100207dd0082b1a227f
fetch https://github.com/3Shain/dxmt/releases/download/v0.81/dxmt-v0.81.tar.gz "$downloads/dxmt-v0.81.tar.gz" \
  476e59eccd974c3dc74510ea8a9d8d923684414ff1a67c3c76d919cc05eccbe3

tar xJf "$downloads/wine-11.23.tar.xz" -C "$work"
tar xzf "$downloads/dxmt-v0.81.tar.gz" -C "$work/dxmt" --strip-components 1
patch -d "$work/wine-11.23" -p1 < "$app/engine/winemac-dxmt.patch"
patch -d "$work/wine-11.23" -p1 < "$app/engine/winemac-mac-apps.patch"
patch -d "$work/wine-11.23" -p1 < "$app/engine/winemac-windows-mode.patch"
patch -d "$work/wine-11.23" -p1 < "$app/engine/notepad-utf8.patch"

# winemac.so와 메모장만 쓰므로 나머지 기능은 끄고 설정한다.
brew=$(brew --prefix)
export MACOSX_DEPLOYMENT_TARGET=10.15
export PATH="$brew/opt/bison/bin:$brew/opt/gettext/bin:$brew/opt/llvm/bin:$brew/opt/lld/bin:/usr/bin:/bin:/usr/sbin:/sbin"
cd "$work/build"
arch -x86_64 ../wine-11.23/configure --build=x86_64-apple-darwin --enable-archs=x86_64 \
  --without-freetype --without-x --without-gstreamer --without-gnutls --without-sdl \
  CC="/usr/bin/clang -arch x86_64" OBJC="/usr/bin/clang -arch x86_64" > configure.log 2>&1
arch -x86_64 /usr/bin/make -j8 dlls/winemac.drv/winemac.so programs/notepad/x86_64-windows/notepad.exe > make.log 2>&1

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
cp dlls/winemac.drv/winemac.so "$work/dxmt/x86_64-unix/winemetal.so" "$lib/x86_64-unix/"
cp "$work"/dxmt/x86_64-windows/*.dll "$lib/x86_64-windows/"
cp "$work"/dxmt/i386-windows/*.dll "$lib/i386-windows/"
cat > "$new/manifest.json" <<JSON
{
  "formatVersion": 1,
  "id": "$name",
  "name": "Wine Devel + DXMT 0.81",
  "version": "11.23",
  "cpuMode": "rosetta",
  "supports32Bit": true,
  "directXVersions": [10, 11],
  "winePath": "Wine Devel.app/Contents/Resources/wine/bin/wine",
  "wineserverPath": "Wine Devel.app/Contents/Resources/wine/bin/wineserver"
}
JSON
if [ -e "$home/engines/$name" ]; then mv "$home/engines/$name" "$work/old"; fi
mv "$new" "$home/engines/$name"
rm -rf "$work"
"$app/scripts/warm-engine.sh" "$home/engines/$name"
echo "만든 엔진: $home/engines/$name"
