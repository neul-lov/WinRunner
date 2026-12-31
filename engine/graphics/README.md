# 그래픽 파일 만들기 (DXMT, DXVK, KosmicKrisp)

`scripts/build-engine.sh`는 DXMT 0.81을 받는다. 지금 쓰는 엔진의 DirectX 8~12 파일은 그보다 새 것이고 여기의 패치로 만든다. 아직 한 스크립트로 묶지 않았다.

| 무엇 | 받을 소스 | 넣을 패치 (순서대로) |
|---|---|---|
| DXMT (DX10~12) | 3Shain/dxmt `feat/d3d12-11`, 커밋 4e7b2c7 | `dxmt-winrunner-2.patch`, `../dxmt-surface-dc.patch`, `../dxmt-d3d12-video.patch`, `../dxmt-sampler-reduction.patch` |
| DXVK (DX8, DX9) | DXVK 3.2.1 | `dxvk-3.2.1-kosmickrisp-2.patch` |
| KosmicKrisp (DXVK가 쓰는 Vulkan) | Mesa 26.3.3 | `mesa-26.3.3-present-wait.patch` |

`dxmt-d3d12-video.patch`는 DX12에서 영상(NV12, P010, P016)이 검게 나오던 것과, 되지 않는 형식까지 된다고 답하던 것과, 빈 깊이 버퍼에서 끝나지 않던 반복을 고친다. Wine 쪽 짝은 `../winegstreamer-2d-samples.patch`이다.

`dxmt-sampler-reduction.patch`는 `dxmt-winrunner-2.patch`가 더한 샘플러 값 하나를 채우지 않아, D3D11 장치를 자주 만드는 게임이 어쩌다 통째로 멈추던 것을 고친다. 빼면 안 된다.

만드는 순서: `build-llvm.sh`, `build-dxmt.sh`, `build-dxvk3.sh`, `build-kk0.sh`, `build-kk.sh`, `pack2.sh`(모으기).
스크립트는 작업하던 맥의 폴더(`~/develop/win-runner/gfx`)를 그대로 쓰므로 다른 곳에서는 경로를 고쳐야 한다.
DX8/9에는 macOS 26 이상이 필요하다.

라이선스: DXMT LGPL-2.1, DXVK zlib, Mesa MIT, Wine LGPL-2.1. DXMT와 DXVK는 AI가 쓴 코드를 받지 않으므로 이 패치를 원래 프로젝트에 올리지 않는다.
