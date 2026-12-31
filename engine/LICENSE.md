# engine 폴더의 라이선스

저장소 맨 위의 `LICENSE`(MIT)는 앱 코드에만 적용된다. 이 폴더에는 다른 프로젝트를 고치는 패치가 있어 고친 프로젝트의 라이선스를 따른다.

| 파일 | 라이선스 |
|---|---|
| Wine 패치: 아래에 적지 않은 `*.patch` | LGPL-2.1 이상 (`COPYING.LGPL-2.1`) |
| DXMT 패치: `dxmt-*.patch`, `graphics/dxmt-winrunner-2.patch` | LGPL-2.1 이상 (`COPYING.LGPL-2.1`) |
| DXVK 패치: `graphics/dxvk-3.2.1-kosmickrisp-2.patch` | zlib |
| Mesa 패치: `graphics/mesa-26.3.3-present-wait.patch` | MIT |
| `mono-assembly-load.py`가 고치는 Wine Mono의 클래스 라이브러리 | MIT |
| `fonts/TwemojiMozilla.ttf` | 글꼴 Apache-2.0, 그림 CC BY 4.0 (`fonts/LICENSE.md`) |
| 이 프로젝트가 직접 쓴 스크립트(`*.py`, `graphics/build.sh`)와 시험(`tests/`) | MIT |

다른 사람이 쓴 패치의 원작자와 출처는 각 파일의 머리와 저장소 README의 표에 있다. 패치로 만든 엔진을 배포하면 고친 소스도 함께 공개해야 한다.
