#!/bin/zsh
# KosmicKrisp(Mesa)를 만들 때 쓰는 도구(mesa_clc, vtn_bindgen2, kk_clc)를 맥 자체용으로 만든다.
set -e
g=~/develop/win-runner/gfx; X=$g/dl/bx
export PATH=$g/dl/pv/bin:/opt/homebrew/opt/bison/bin:/opt/homebrew/opt/llvm/bin:/opt/homebrew/bin:/usr/bin:/bin
export PKG_CONFIG_PATH=$X/libclc/23.1.8/share/pkgconfig:$X/spirv-tools/1.4.370.0/lib/pkgconfig:$X/spirv-llvm-translator/23.1.4/lib/pkgconfig
export CC=/usr/bin/clang CXX=/usr/bin/clang++ OBJC=/usr/bin/clang
[ -e $g/kk0/build.ninja ] || meson setup $g/kk0 $g/dl/mesa --buildtype=release -Dplatforms=macos -Dvulkan-drivers=kosmickrisp -Dgallium-drivers= -Dopengl=false -Dzstd=disabled -Dinstall-mesa-clc=true -Dinstall-precomp-compiler=true -Dmesa-clc=enabled --prefix $g/kk0out
nice ninja -C $g/kk0 -j4
