#!/bin/zsh
# pack2.sh: 새로 만든 파일을 pack2/에 모으고 합친 엔진 복사본(m2)에 넣는다. KosmicKrisp는 pack/의 것을 그대로 쓴다
set -e; cd ${0:A:h}; q=pack2/lib/wine; T="eng/m2/Wine Devel.app/Contents/Resources/wine"
for a in x86_64 i386; do cp out/$a-windows/{d3d10core,d3d11,dxgi,winemetal}.dll $q/$a-windows/; done
cp out/x86_64-windows/{d3d12,nvapi64,nvngx}.dll $q/x86_64-windows/; cp out/x86_64-unix/winemetal.so $q/x86_64-unix/; cp -c pack/lib/libvulkan_kosmickrisp.dylib pack2/lib/kk.new; mv -f pack2/lib/kk.new pack2/lib/libvulkan_kosmickrisp.dylib
for a in 64:x86_64 32:i386; do for n in 8 9; do cp v3b${a%%:*}/src/d3d$n/d3d$n.dll $q/${a##*:}-windows/; bi/tools/winebuild/winebuild --builtin $q/${a##*:}-windows/d3d$n.dll; done; done
for f in $q/*-windows/*.dll; do head -c 96 $f | grep -aq "Wine builtin DLL" || { echo "builtin 표시 없음: $f"; exit 1; }; done
for f in $(cd pack2; find lib -type f); do cp -c pack2/$f "$T/$f.new"; mv -f "$T/$f.new" "$T/$f"; done; find pack2 -type f | wc -l
