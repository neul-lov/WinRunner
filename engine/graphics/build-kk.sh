#!/bin/zsh
# KosmicKrisp(Mesa의 Vulkan → Metal 드라이버)를 로제타로 도는 Wine이 쓸 수 있게 x86_64로 만든다.
set -e
g=~/develop/win-runner/gfx
export PATH=$g/kktools:$g/dl/pv/bin:/opt/homebrew/opt/bison/bin:/usr/bin:/bin MACOSX_DEPLOYMENT_TARGET=26.0
[ -e $g/kk/build.ninja ] || meson setup $g/kk $g/dl/mesa --cross-file $g/x64.ini --buildtype=release -Dplatforms=macos -Dvulkan-drivers=kosmickrisp -Dgallium-drivers= -Dopengl=false -Dzstd=disabled -Dllvm=disabled -Dmesa-clc=system -Dprecomp-compiler=system -Dbuild-tests=false
nice ninja -C $g/kk -j4 src/kosmickrisp/vulkan/libvulkan_kosmickrisp.dylib
