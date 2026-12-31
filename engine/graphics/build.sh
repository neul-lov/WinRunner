#!/bin/zsh
# DirectX 8~12를 그리는 파일(DXMT, DXVK, KosmicKrisp)을 소스에서 만들어 <작업 폴더>/pack에 엔진의 wine 폴더와 같은 모양으로 모은다.
#   build.sh <Wine 소스> <Wine을 만든 폴더> [단계...]    단계: llvm dxmt dxvk kosmickrisp pack (안 적으면 모두, 이 순서로)
#   build.sh check                                       필요한 도구가 있는지만 본다
# 엔진은 건드리지 않는다. scripts/build-engine.sh가 이 스크립트를 부른다.
# 작업 폴더는 GFX_WORK로 바꿀 수 있고, 안 적으면 저장소의 .build/graphics이다. 받은 소스와 만든 것이 남아 있어 다음에는 바뀐 것만 만든다.
set -e
here=${0:A:h}; engine=${here:h}; g=${GFX_WORK:-${engine:h}/.build/graphics}
brew=$(PATH=$PATH:/opt/homebrew/bin:/usr/local/bin brew --prefix); jobs=${JOBS:-4}
base=$brew/opt/bison/bin:$brew/opt/llvm/bin:$brew/bin:/usr/bin:/bin:/usr/sbin:/sbin
export PATH=$base
# 부른 쪽(build-engine.sh)이 Wine을 위해 정한 값이 섞이지 않게 한다.
unset MACOSX_DEPLOYMENT_TARGET C_INCLUDE_PATH CC CXX OBJC

check() {
  local miss=()
  [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 26 ] || { echo "KosmicKrisp(DirectX 8, 9)에 macOS 26 이상이 필요합니다." >&2; return 1; }
  arch -x86_64 /usr/bin/true 2>/dev/null || { echo "Rosetta가 필요합니다: softwareupdate --install-rosetta" >&2; return 1; }
  xcrun metal --version >/dev/null 2>&1 || { echo "Metal 도구가 필요합니다: xcodebuild -downloadComponent MetalToolchain" >&2; return 1; }
  for f in cmake ninja git; do command -v $f >/dev/null || miss+=($f); done
  command -v pkg-config >/dev/null || miss+=(pkgconf)
  [ -x $brew/opt/bison/bin/bison ] || miss+=(bison)
  [ -x $brew/opt/llvm/bin/llvm-config ] || miss+=(llvm)
  $brew/bin/python3 -c 'import sys; sys.exit(sys.version_info < (3, 10))' 2>/dev/null || miss+=(python@3.14)
  # Mesa의 OpenCL 도구가 쓴다. 셋은 llvm과 큰 버전이 같아야 한다.
  if command -v pkg-config >/dev/null; then
    pkg-config --exists libclc || miss+=(libclc)
    pkg-config --exists SPIRV-Tools || miss+=(spirv-tools)
    pkg-config --exists LLVMSPIRVLib || miss+=(spirv-llvm-translator)
  else miss+=(libclc spirv-tools spirv-llvm-translator); fi
  [ $#miss = 0 ] || { echo "먼저 설치하세요: brew install $miss" >&2; return 1; }
}
if [ "$1" = check ]; then check; exit; fi

[ -f "$1/dlls/ntdll/ntdll.spec" ] && [ -x "$2/tools/winebuild/winebuild" ] || { echo "쓰는 법: $0 <Wine 소스> <Wine을 만든 폴더> [단계...]" >&2; exit 1; }
src=${1:A} built=${2:A}; shift 2
steps=(${@:-llvm dxmt dxvk kosmickrisp pack}); steps=(${=steps})
for s in $steps; do case $s in llvm|dxmt|dxvk|kosmickrisp|pack) ;; *) echo "모르는 단계: $s" >&2; exit 1;; esac; done
check
mkdir -p $g/dl

fetch() { # 주소, SHA-256, 풀 폴더, [꺼낼 것...]. 체크섬이 다르면 멈춘다.
  local f=$g/dl/${1:t}; [ -e $3/.fetched ] && return 0
  [ -f $f ] || { curl -fL "$1" -o $f.part && mv $f.part $f; }
  echo "$2  $f" | shasum -a 256 -c - || return 1
  rm -rf "${3:?}"; mkdir -p $3; tar xJf $f -C $3 --strip-components 1 "${@:4}"; touch $3/.fetched; rm $f
}
clone() { # 주소, 커밋, 폴더. 가지가 바뀌거나 지워져도 같은 소스를 받는다.
  [ -e $3/.git ] || { rm -rf "${3:?}.part"; git init -q $3.part; git -C $3.part remote add origin $1
    git -C $3.part fetch -q --depth 1 origin $2; git -C $3.part checkout -q --detach FETCH_HEAD; mv $3.part $3; }
  [ "$(git -C $3 rev-parse HEAD)" = $2 ] || { echo "소스의 커밋이 다릅니다: $3" >&2; return 1; }
  git -C $3 submodule update -q --init --recursive --depth 1
}
patched() { # 소스 폴더, 되돌리는 명령, 패치... 패치가 전과 같으면 그대로 두어 다시 만들지 않는다.
  local d=$1 undo=$2 sum; shift 2; sum=$(cat "$@" | shasum -a 256)
  [ "$(cat $d/.winrunner-patches 2>/dev/null)" = "$sum" ] && return 0
  rm -f $d/.winrunner-patches; (cd $d; eval $undo)
  for p in "$@"; do patch -d $d -p1 -N --no-backup-if-mismatch < $p; done
  echo "$sum" > $d/.winrunner-patches
}
clean='git submodule foreach -q --recursive git reset -q --hard; git reset -q --hard; git clean -fdq -e toolchains -e subprojects/.wraplock'

mingw=$g/mingw
fetch https://github.com/mstorsjo/llvm-mingw/releases/download/20260908/llvm-mingw-20260908-ucrt-macos-universal.tar.xz \
  d1dc5d1ecf3a3ced5ed5544c72f1acd0c8e84eb3024d520ecc6b143eec62a149 $mingw
[ -x $g/py/bin/meson ] || { rm -rf "${g:?}/py"; $brew/bin/python3 -m venv $g/py; $g/py/bin/pip -q install meson==1.13.1 mako==1.4.3 packaging==26.4 pyyaml==6.0.5; }

# DXMT의 셰이더 변환기에 필요한 LLVM 15.0.7(x86_64 정적 라이브러리)
build_llvm() {
  [ -e $g/llvm-darwin/.done ] && return 0
  local n=llvm-project-15.0.7.src
  fetch https://github.com/llvm/llvm-project/releases/download/llvmorg-15.0.7/$n.tar.xz \
    8b5fcb24b4128cf04df1b0b9410ce8b1a729cb3c544e6da885d234280dedeac6 $g/llvm $n/llvm $n/cmake $n/third-party
  PATH=/usr/bin:$base cmake -B $g/llvm-build -S $g/llvm/llvm -DCMAKE_INSTALL_PREFIX=$g/llvm-darwin -DCMAKE_OSX_ARCHITECTURES=x86_64 -DLLVM_HOST_TRIPLE=x86_64-apple-darwin \
    -DLLVM_ENABLE_ASSERTIONS=Off -DLLVM_ENABLE_ZSTD=Off -DLLVM_ENABLE_ZLIB=Off -DLLVM_ENABLE_TERMINFO=Off -DLLVM_ENABLE_LIBXML2=Off -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_CXX_FLAGS="-D_LIBCPP_KEEP_TRANSITIVE_INCLUDES_LLVM23" -DLLVM_TARGETS_TO_BUILD="" -DLLVM_BUILD_TOOLS=Off -DLLVM_INCLUDE_TESTS=Off \
    -DLLVM_INCLUDE_BENCHMARKS=Off -DLLVM_INCLUDE_EXAMPLES=Off -DLLVM_VERSION_PRINTER_SHOW_HOST_TARGET_INFO=Off -DCMAKE_POLICY_VERSION_MINIMUM=3.5 -G Ninja
  nice ninja -C $g/llvm-build -j$jobs; cmake --install $g/llvm-build
  touch $g/llvm-darwin/.done; rm -rf "${g:?}/llvm-build" "${g:?}/llvm"
}

# DXMT (DirectX 10~12). DXMT가 이어 붙을 Wine의 파일은 방금 만든 것을 쓴다.
build_dxmt() {
  local w=$g/wine a d; rm -rf "${w:?}"; mkdir -p $w/bin $w/lib/wine/{x86_64-windows,i386-windows,x86_64-unix}
  cp $built/tools/winebuild/winebuild $w/bin/; cp $built/dlls/{winemac.drv/winemac,ntdll/ntdll}.so $w/lib/wine/x86_64-unix/
  for a in x86_64 i386; do
    cp $built/libs/winecrt0/$a-windows/libwinecrt0.a $w/lib/wine/$a-windows/
    for d in ntdll dbghelp; do PATH=$mingw/bin:$PATH $w/bin/winebuild -w --implib -o $w/lib/wine/$a-windows/lib$d.a --cc-cmd=clang -b $a-windows --export $src/dlls/$d/$d.spec; done
  done
  clone https://github.com/3Shain/dxmt 4e7b2c77d6f5b2537515b295b38d2650706fef7b $g/dxmt
  patched $g/dxmt $clean $here/dxmt-winrunner-2.patch $engine/dxmt-{surface-dc,d3d12-video,sampler-reduction,minmax-apple10,gaps-cache}.patch
  mkdir -p $g/dxmt/toolchains; ln -sfn $g/llvm-darwin $g/dxmt/toolchains/llvm-darwin
  local -x PATH=$mingw/bin:$g/py/bin:/usr/bin:$base # LLVM은 Xcode의 clang과 짝이다.
  cd $g/dxmt
  [ -e $g/dxmt64/build.ninja ] || meson setup --cross-file build-win64.txt -Denable_nvapi=true -Denable_nvngx=true -Denable_d3d12=true \
    -Dnative_llvm_path=toolchains/llvm-darwin -Dwine_install_path=$w $g/dxmt64 --buildtype release --prefix $g/dxmt-out --strip
  [ -e $g/dxmt32/build.ninja ] || meson setup --cross-file build-win32.txt -Dwine_install_path=$w $g/dxmt32 --buildtype release --prefix $g/dxmt-out --strip
  for a in 64 32; do nice ninja -C $g/dxmt$a -j$jobs; meson install -C $g/dxmt$a >/dev/null; done
}

# DXVK 3.2.1 (DirectX 8, 9)
build_dxvk() {
  clone https://github.com/KhronosGroup/glslang 92c05fc8eec9fdbe7f927cf4498116c88e26c368 $g/glslang
  [ -x $g/glslang/b/StandAlone/glslang ] || { PATH=/usr/bin:$base cmake -S $g/glslang -B $g/glslang/b -DCMAKE_BUILD_TYPE=Release -DENABLE_OPT=0 -DGLSLANG_TESTS=OFF -G Ninja; nice ninja -C $g/glslang/b -j$jobs; }
  clone https://github.com/doitsujin/dxvk 83247ae03db742faee609d31619a86dcdbfe0a3e $g/dxvk
  patched $g/dxvk $clean $here/dxvk-3.2.1-kosmickrisp-2.patch
  local a; local -x PATH=$mingw/bin:$g/glslang/b/StandAlone:$g/py/bin:$base
  cd $g/dxvk
  for a in 64 32; do
    [ -e $g/dxvk$a/build.ninja ] || meson setup --cross-file build-win$a.txt --buildtype release -Denable_d3d10=false -Denable_d3d11=false -Denable_dxgi=false $g/dxvk$a
    nice ninja -C $g/dxvk$a -j$jobs src/d3d9/d3d9.dll src/d3d8/d3d8.dll
  done
}

# KosmicKrisp: DXVK가 쓰는 Vulkan → Metal 드라이버. 만들 때 쓰는 도구는 맥 자체용으로, 드라이버는 Rosetta로 도는 Wine에 맞게 x86_64로 만든다.
build_kosmickrisp() {
  fetch https://archive.mesa3d.org/mesa-26.3.3.tar.xz 36d5dd6f96244ceb3ab27e93cd20da63c8c57800151d032955d4d7adc81df025 $g/mesa
  # 압축 파일이라 되돌릴 git이 없다. 패치가 바뀌었으면 .fetched를 지우고 새로 받게 한다.
  [ ! -e $g/mesa/.winrunner-patches ] || [ "$(cat $here/mesa-26.3.3-present-wait.patch | shasum -a 256)" = "$(cat $g/mesa/.winrunner-patches)" ] ||
    { rm -rf "${g:?}/mesa"; build_kosmickrisp; return; }
  patched $g/mesa true $here/mesa-26.3.3-present-wait.patch
  local o=(--buildtype=release -Dplatforms=macos -Dvulkan-drivers=kosmickrisp -Dgallium-drivers= -Dopengl=false -Dzstd=disabled)
  local tools=(src/compiler/clc/mesa_clc src/compiler/spirv/vtn_bindgen2 src/kosmickrisp/clc/kk_clc)
  ( export PATH=$g/py/bin:$base CC=/usr/bin/clang CXX=/usr/bin/clang++ OBJC=/usr/bin/clang
    [ -e $g/kk-tools/build.ninja ] || meson setup $g/kk-tools $g/mesa $o -Dinstall-mesa-clc=true -Dinstall-precomp-compiler=true -Dmesa-clc=enabled --prefix $g/kk-tools/out
    nice ninja -C $g/kk-tools -j$jobs $tools )
  mkdir -p $g/kk-bin; for t in $tools; do ln -sf $g/kk-tools/$t $g/kk-bin/; done; ln -sf $brew/bin/ninja $g/kk-bin/
  ( export PATH=$g/kk-bin:$g/py/bin:$brew/opt/bison/bin:/usr/bin:/bin MACOSX_DEPLOYMENT_TARGET=26.0 # Homebrew의 arm64 라이브러리를 집지 않게 한다.
    [ -e $g/kk/build.ninja ] || meson setup $g/kk $g/mesa --cross-file $here/x64.ini $o -Dllvm=disabled -Dmesa-clc=system -Dprecomp-compiler=system -Dbuild-tests=false
    nice ninja -C $g/kk -j$jobs src/kosmickrisp/vulkan/libvulkan_kosmickrisp.dylib )
}

build_pack() {
  local p=$g/pack.new a f n; rm -rf "${p:?}"; mkdir -p $p/lib/wine/{x86_64-windows,i386-windows,x86_64-unix} $p/share/vulkan/icd.d
  for a in x86_64 i386; do cp $g/dxmt-out/$a-windows/{d3d10core,d3d11,dxgi,winemetal}.dll $p/lib/wine/$a-windows/; done
  cp $g/dxmt-out/x86_64-windows/{d3d12,nvapi64,nvngx}.dll $p/lib/wine/x86_64-windows/
  cp $g/dxmt-out/x86_64-unix/winemetal.so $p/lib/wine/x86_64-unix/
  for a in 64:x86_64 32:i386; do for n in 8 9; do
    f=$p/lib/wine/${a#*:}-windows/d3d$n.dll; cp $g/dxvk${a%:*}/src/d3d$n/d3d$n.dll $f; $built/tools/winebuild/winebuild --builtin $f
  done; done
  cp $g/kk/src/kosmickrisp/vulkan/libvulkan_kosmickrisp.dylib $p/lib/; cp $here/kosmickrisp_icd.json $p/share/vulkan/icd.d/
  # 이 표시가 없으면 Wine이 엔진의 파일로 보지 않는다.
  for f in $p/lib/wine/*-windows/*.dll; do head -c 96 $f | LC_ALL=C grep -aq "Wine builtin DLL" || { echo "builtin 표시 없음: $f" >&2; return 1; }; done
  for f in $p/lib/wine/x86_64-unix/winemetal.so $p/lib/libvulkan_kosmickrisp.dylib; do lipo $f -verify_arch x86_64; done
  [ $(find $p -type f | wc -l) = 18 ] || { echo "파일 수가 다릅니다: $p" >&2; return 1; }
  rm -rf "${g:?}/pack"; mv $p $g/pack; echo "그래픽 파일: $g/pack"
}

for s in $steps; do echo "== $s"; build_$s; done
