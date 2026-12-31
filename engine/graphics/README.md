# 그래픽 파일 만들기 (DXMT, DXVK, KosmicKrisp)

DirectX 8~12를 그리는 파일을 `build.sh` 하나로 소스에서 만든다. `scripts/build-engine.sh`가 Wine을 만든 뒤 이것을 부르고, 결과(`.build/graphics/pack`)를 새 엔진에 넣는다.

| 무엇 | 받을 소스 | 넣을 패치 (순서대로) |
|---|---|---|
| DXMT (DX10~12) | 3Shain/dxmt 커밋 4e7b2c7 (`feat/d3d12-11`) | `dxmt-winrunner-2.patch`, `../dxmt-surface-dc.patch`, `../dxmt-d3d12-video.patch`, `../dxmt-sampler-reduction.patch`, `../dxmt-minmax-apple10.patch`, `../dxmt-gaps-cache.patch` |
| DXVK (DX8, DX9) | DXVK 3.2.1 (커밋 83247ae) | `dxvk-3.2.1-kosmickrisp-2.patch` |
| KosmicKrisp (DXVK가 쓰는 Vulkan) | Mesa 26.3.3 | `mesa-26.3.3-present-wait.patch` |

`../dxmt-async-pipelines`, `../dxmt-cross-process`, `../dxmt-device-close`, `../dxmt-device-close-event`는 `dxmt-winrunner-2.patch` 안에 이미 들어 있어 따로 넣지 않는다.

- `dxmt-d3d12-video`: DX12에서 영상(NV12, P010, P016)이 검게 나오던 것, 되지 않는 형식까지 된다고 답하던 것, 빈 깊이 버퍼에서 끝나지 않던 반복. Wine 쪽 짝은 `../winegstreamer-2d-samples.patch`.
- `dxmt-sampler-reduction`: `dxmt-winrunner-2`가 더한 샘플러 값 하나를 채우지 않아, D3D11 장치를 자주 만드는 게임이 어쩌다 통째로 멈추던 것. 빼면 안 된다.
- `dxmt-minmax-apple10`: 최솟값/최댓값 필터는 애플 표에 Apple10(M5)부터라고 적혀 있다. 그 앞의 맥(M1~M4)에서는 안 된다고 알리고, 그래도 쓰는 게임에는 보통 필터를 준다. 시험은 `../tests/minmax.cpp`.
- `dxmt-gaps-cache`: 게임이 비워 둔 샘플러 주소 값 때문에 어쩌다 통째로 멈추던 것, 게임을 끄던 복사 다섯 가지, DX10 화면 버퍼가 풀리지 않던 것 등과, 변환한 DX12 셰이더를 저장해 두고 다시 쓰기. **`src/airconv`의 결과가 바뀌는 패치를 더하면 `d3d12_shader_cache.hpp`의 `kD3D12ShaderCacheRevision`을 올려야 한다.** 올리지 않으면 예전에 저장한 셰이더를 계속 쓴다. 시험은 `../tests/staging.cpp`와 `../tests/pso12.cpp`.

## 만들기

필요한 것: macOS 26 이상, Rosetta, Xcode와 Metal 도구(`xcodebuild -downloadComponent MetalToolchain`), Homebrew의 cmake, ninja, pkgconf, bison, llvm, python@3.14, libclc, spirv-tools, spirv-llvm-translator. `build.sh check`가 빠진 것을 알려 준다.

    engine/graphics/build.sh <Wine 소스> <Wine을 만든 폴더> [llvm dxmt dxvk kosmickrisp pack 가운데 몇 단계]

엔진은 건드리지 않는다. 받는 파일은 체크섬을, git 소스는 커밋을 확인한다. 작업 폴더는 `GFX_WORK`로, 동시에 돌릴 작업 수는 `JOBS`(기본 4)로 바꾼다. 받은 것과 만든 것이 작업 폴더에 남아 다음에는 바뀐 것만 만든다. 처음 만들 때는 LLVM 때문에 오래 걸린다.

라이선스: DXMT LGPL-2.1, DXVK zlib, Mesa MIT, Wine LGPL-2.1. DXMT와 DXVK는 AI가 쓴 코드를 받지 않으므로 이 패치를 원래 프로젝트에 올리지 않는다.
