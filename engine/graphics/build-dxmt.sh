#!/bin/zsh
# DXMT(가지 winrunner)를 DX12까지 켜서 만든다. 결과는 gfx/out
set -e
o=~/develop/win-runner/app/.build/opt; g=~/develop/win-runner/gfx; m=$(ls -d $o/dl/mingw/llvm-mingw-*/ | head -1)
export PATH=$m/bin:$o/dl/tools/venv/bin:$PATH
cd $g/dxmt-main
[ -e $g/b64/build.ninja ] || meson setup --cross-file build-win64.txt -Denable_nvapi=true -Denable_nvngx=true -Denable_d3d12=true -Dnative_llvm_path=toolchains/llvm-darwin -Dwine_install_path=$g/wtool $g/b64 --buildtype release --prefix $g/out --strip
[ -e $g/b32/build.ninja ] || meson setup --cross-file build-win32.txt -Dwine_install_path=$g/wtool $g/b32 --buildtype release --prefix $g/out --strip
nice -n 10 ninja -C $g/b64 -j5; meson install -C $g/b64 >/dev/null
nice -n 10 ninja -C $g/b32 -j5; meson install -C $g/b32 >/dev/null
