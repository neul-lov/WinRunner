#!/bin/zsh
# DXVK 3.2.1(가지 winrunner)의 d3d8, d3d9만 만든다.
set -e
o=~/develop/win-runner/app/.build/opt; g=~/develop/win-runner/gfx; m=$(ls -d $o/dl/mingw/llvm-mingw-*/ | head -1)
export PATH=$m/bin:$g/dl/glslang/b/StandAlone:$g/dl/pv/bin:$PATH
cd $g/dl/dxvk
for a in 64 32; do [ -e $g/v3b$a/build.ninja ] || meson setup --cross-file build-win$a.txt --buildtype release -Denable_d3d10=false -Denable_d3d11=false -Denable_dxgi=false $g/v3b$a; nice ninja -k0 -C $g/v3b$a -j4 src/d3d9/d3d9.dll src/d3d8/d3d8.dll; done
