# WinRunner (임시 이름)

맥에서 윈도우용 스팀 게임을 실행하는 개인용 프로그램. 보틀을 만들어 윈도우 프로그램을 실행하고, 맥 화면을 윈도우처럼 바꾸는 윈도우 모드가 있다.

처음이라면 아래의 '처음 만드는 순서'부터 한다.

    scripts/build-app.sh        # dist/WinRunner.app과 바탕화면용 dist/윈도우.app 만들기
    swift test                  # 시험. Wine으로 임시 보틀을 만드는 시험도 있어 약 30초 걸림
    swift run winrunner         # 명령줄 도구 사용법

- `Sources/Core`: 엔진, 보틀, 실행, 로그, 맥 폴더 차단
- `Sources/CLI`: 앱 화면 없이 Core를 쓰는 명령줄 도구
- `Sources/App`: SwiftUI 앱
- `Helper`: 보틀 안에서 도는 작은 윈도우 프로그램 둘(C). 창 목록 도우미와 스팀 화면 고치기. 고치면 `scripts/build-helper.sh`를 실행한다.

작업 폴더는 이 저장소의 바로 위 폴더이고 `WINRUNNER_HOME`으로 바꿀 수 있다.

- `engines/<이름>/manifest.json`: 엔진 위치와 지원 기능. 이 파일이 있는 엔진만 쓴다.
- `bottles/<ID>/bottle.json`, `bottles/<ID>/prefix`: 보틀 설정과 윈도우 파일
- `logs/<ID>/`: 실행할 때마다 하나씩 생기는 로그. 보틀마다 최근 20개만 남기고, 하나가 50MB를 넘으면 시작 1MB와 마지막 10MB만 남긴다(`LogFiles.swift`).
  실행 인자 가운데 주소와 값에는 로그인 정보가 들 수 있어 `…`로 가린다.

## 처음 만드는 순서

앱에는 만든 맥의 작업 폴더 경로가 들어가고 서명도 그 맥에서만 쓰는 임시 서명이다. 그래서 `WinRunner.app`만 다른 사람에게 주면 엔진을 찾지 못한다. 쓰는 맥마다 아래 순서로 만든다.

1. macOS 26 이상인 Apple Silicon 맥에 Rosetta(`softwareupdate --install-rosetta`), Xcode, Metal 도구(`xcodebuild -downloadComponent MetalToolchain`)를 넣는다. Rosetta와 Xcode는 설치하면서 Apple 약관을 묻는다.
2. `brew install bison gettext llvm lld freetype cmake ninja pkgconf python@3.14 libclc spirv-tools spirv-llvm-translator`
3. 빈 작업 폴더를 만들고 그 안에 이 저장소를 받는다. `engines`, `bottles`, `logs`는 저장소가 아니라 작업 폴더에 생긴다.

       mkdir -p ~/develop/win-runner && cd ~/develop/win-runner
       git clone -b windows-mode https://github.com/neul-lov/WinRunner app && cd app

4. `scripts/build-engine.sh`: 기본 엔진을 받아 게임용 엔진을 만든다. 빠진 도구가 있으면 처음에 알리고 멈춘다.
   이 스크립트는 아직 처음부터 끝까지 돌려 본 적이 없다. 멈추면 아래의 기본 엔진만 직접 두어도 앱은 켜진다. 이때 게임은 대부분 되지 않는다.
5. `scripts/build-app.sh`로 앱을 만들고 `dist/WinRunner.app`을 연다. 처음 열면 윈도우를 만드느라 1분쯤 걸린다.

기본 엔진은 [Gcenx의 Wine 11.23](https://github.com/Gcenx/macOS_Wine_builds/releases/tag/11.23)이다. 직접 두려면
[wine-devel-11.23-macos-x64.tar.xz](https://github.com/Gcenx/macOS_Wine_builds/releases/download/11.23/wine-devel-11.23-macos-x64.tar.xz)를 받아
SHA-256이 `65b8b5c9a3efce2c9048e3f1210d2e16800266fd641b4ed608a74332fad23a40`인지 `shasum -a 256`으로 확인하고, 풀어서 나온 `Wine Devel.app`을
`engines/wine-devel-11.23/`에 넣는다. 그 옆에 아래 내용으로 `manifest.json`을 만든다.

```json
{
  "formatVersion": 1,
  "id": "wine-devel-11.23",
  "name": "Wine Devel",
  "version": "11.23",
  "cpuMode": "rosetta",
  "supports32Bit": true,
  "directXVersions": [],
  "winePath": "Wine Devel.app/Contents/Resources/wine/bin/wine",
  "wineserverPath": "Wine Devel.app/Contents/Resources/wine/bin/wineserver"
}
```

엔진을 다시 만들면 쓰던 엔진은 `engines-old/<이름>-<날짜>`에 남는다. 되돌리려면 윈도우 프로그램을 모두 끄고 그 폴더를 `engines/<이름>`으로 옮긴다.

## 맥 폴더 차단

새 보틀은 맥 폴더로 가는 링크를 끊고, `sandbox-exec`로 홈 폴더와 외장 디스크를 막은 채 실행한다.
링크만 지우면 연결된 USB 디스크가 실행할 때마다 다시 붙는다. 홈 밖의 시스템 파일은 읽을 수 있고
인터넷도 막지 않으므로 완전한 격리는 아니다. `sandbox-exec`는 Apple이 사용을 권장하지 않는(deprecated)
도구라, macOS를 올리면 시험을 다시 돌려 확인한다.

## 맥과 파일, 복사 붙여넣기 함께 쓰기

위의 차단에서 공유 폴더 하나만 열고, 사용자가 복사했거나 공유 폴더에 둔 것만 오간다(`MacShare.swift`, `MacClipboard.swift`).

- 글자와 그림은 Wine이 맥 클립보드와 직접 주고받는다. Finder 이름처럼 자모가 풀린 한글과 위아래가 거꾸로 적힌 그림은 `engine/winemac-clipboard.patch`가 고친다.
- 맥에서 복사한 파일은 윈도우로 넘어올 때 앱이 `C:\winrunner\clipboard\<클립보드 번호>`에 복사하고, 같은 패치가 윈도우 프로그램에 그 경로를 준다.
  같은 디스크에서는 APFS 복제라 바로 끝난다. 다른 디스크의 500MB 이상, 숨은 폴더와 `~/Library` 안의 것은 미리 복사하지 않고, 앱의 탐색기에서 직접 붙여 넣을 때만 가져온다.
- 윈도우 프로그램이 클립보드에 맥 파일의 경로를 적어 앱에게 대신 가져오게 하는 것은 거절한다. Wine이 적은 클립보드인지는 `org.winehq.`로 시작하는 종류로 안다.
  맥 함수를 직접 부르는 프로그램은 이 표시를 뺄 수 있어 완전히 막지는 못한다.
- 공유 폴더는 맥 홈 폴더의 `윈도우와 공유`이고, 윈도우 바탕화면의 `맥과 공유`는 그리로 가는 링크다. 보틀을 지워도 파일은 맥에 남는다.
  격리에서 이 폴더 하나만 읽고 쓰게 연다. 폴더 자체를 지우거나 링크로 바꾸는 것은 막고, 그 자리에 링크가 있으면 아예 열지 않는다. 폴더 안에 다른 맥 폴더로 가는 링크를 만들어도 따라가지 못한다.
- 공유 폴더의 파일과, 맥으로 나갈 때나 맥에 있는 동안 윈도우 프로그램이 복사한 파일에는 인터넷에서 받은 파일과 같은 표시(`com.apple.quarantine`)를 한다.
  윈도우 프로그램은 이 표시를 달거나 바꾸거나 떼지 못한다.
- 클립보드는 맥과 윈도우를 오갈 때와 붙여 넣을 때만 읽고, 맥에 있는 동안에는 5초마다 바뀌었는지만 본다. 공유 폴더는 macOS가 바뀐 것을 알려 줄 때만 본다. 게임 화면에 있을 때 클립보드를 살피는 일은 없다.
- 끌어다 놓기는 만들지 않았다. 윈도우 모드가 화면을 모두 덮어 Finder와 함께 보이는 때가 없다.

## 윈도우 모드

앱을 열면 늘 같은 윈도우(보틀 하나)의 화면으로 바로 간다. 다른 보틀은 '윈도우 관리'의 고급에서만 고른다. Control+Option+M으로 맥과 오간다. 잠금화면, 바탕화면, 시작 메뉴, 작업 표시줄은 앱이 직접
그리고, 프로그램 창은 Wine이 띄운다. 2026-12-28에 macOS 27.3과 Wine 11.23으로 확인한 것:

- macOS 전체 화면 공간을 쓰면 Wine 창이 다른 공간에 떠서 보이지 않는다. 화면을 채우는 테두리 없는 창을 쓴다.
- Dock과 메뉴 막대는 숨기지 않고 더 높은 창으로 덮는다. 앱이 강제로 꺼져도 바로 맥 화면으로 돌아온다.
- 앱은 활성 상태를 양보해야만(`yieldActivation`) Wine 창을 앞으로 보낼 수 있다.
- Wine 창은 윈도우 모드에서만 보인다. 앱이 Darwin 알림 `local.winrunner.app.mode`로 켜짐을 알리고(`ModeSignal.swift`), 엔진이 스스로 창을
  숨기거나 보인다(`engine/winemac-windows-mode.patch`). 앱이 꺼지거나 강제로 끝나도 숨는다. 환경 변수 `WINRUNNER_MODE`가 없으면 보통 Wine처럼 움직인다.
- 최소화한 Wine 창은 맥 Dock에 넣지 않고 화면에서 빼기만 한다. Dock에 넣으면, 맥에 있을 때 스팀이 스스로 창을 펼치면서 맥 화면 맨 위에 떴다.
- 맥의 창은 처음 만들어질 때 앞에 있던 데스크탑(Space)에 묶인다. 맥에 있는 동안 생긴 스팀 창은 그 데스크탑에 남아, 윈도우로 돌아와도 보이지 않거나 맥 쪽에
  나왔다. 그래서 Wine 창과 우리 창에 `moveToActiveSpace`를 주어, 숨김이 풀릴 때 우리 바탕화면이 있는 데스크탑으로 따라오게 한다. `orderOut` 뒤 `orderFront`만으로는 옮겨지지 않는다.
- 세 손가락으로 다른 데스크탑에 가면 Wine 창은 숨기고 바탕화면만 그 데스크탑에 남긴다(`park`). 다시 넘어오면 이어진다. 권한은 필요 없다.
  '맥으로 돌아가기'나 Control+Option+M으로 나가면 바탕화면도 치우므로 그 데스크탑은 다시 맥이 된다.
- 창 높이: 바탕화면 29, 윈도우 창 30, 작업 표시줄 34, 메뉴와 대화 상자 35, 게임 38, 잠금화면 39. Dock 20, 맥 알림 23, 메뉴 막대 24보다 모두 높아
  맥 것은 가려진다. 창 전환 화면은 게임 위에 보여야 해서 40이다. 알림 소리는 막지 못하므로 집중 모드를 쓴다.
- 맥 앱이 저절로 앞에 나오면 키보드를 되찾는다. 10초에 세 번까지만 한다. 맥으로는 단축키, 잠금화면, 메뉴로 돌아간다.
- 주 모니터 하나만 바꾼다.
- Wine 창의 맥 제목 줄은 끌 수 없다. 그 위에 윈도우 모양 제목 줄(`TitleBars.swift`)을 얹는다. 끄는 동안의 위치는 `ModeSignal.drag`로 엔진에 알려 창이 바로 따라온다.
- Wine이 활성일 때 `NSApp.activate()`는 거절될 수 있다. 탐색기와 설정 창은 활성화 없이 키보드를 받는 패널로 만든다.
- 전체 화면 창이 앞에 오면 게임으로 보고 작업 표시줄과 제목 줄을 치우고, Control+Option+M, Command+Tab, Command+Shift+Esc만 남기고 단축키를 끈다. 게임에서 다른 창으로 가면 게임을 최소화한다.
  게임이 연 인터넷 주소(계정 연결의 로그인 페이지)는 게임을 최소화하지 않고 그 위(39)에 바로 띄운다. 미루면 게임이 기다리다 실패로 끝낸다. 창을 닫거나 내리면 게임으로 돌아간다.
  넥슨은 연결 결과를 https 페이지 안의 숨은 틀로 `http://127.0.0.1:포트`에 보낸다. WebKit은 이것을 막으므로 `BrowserModel.answerProgram`이 같은 요청을 대신 보낸다.
  아무 웹페이지나 맥에서 도는 다른 서버를 부르지 못하게, 윈도우 프로그램이 연 창에서 이 보틀의 프로그램이 기다리는 포트로만 보낸다(`WineRunner.isListening`).

- 바탕화면의 빈 곳을 누르면 열린 창을 모두 최소화한다. 작업 표시줄 오른쪽 끝(바탕화면 보기)을 누르면 되돌아온다. 메뉴를 닫으려고 누른 것이면 메뉴만 닫힌다.

| 단축키 | 동작 |
|---|---|
| Control+Option+M | 맥과 윈도우 전환 |
| Control+Esc | 시작 메뉴 |
| Command+Shift+Esc | 작업 관리자. 게임이 전체 화면이거나 멈춰 있어도 열린다. 전체 화면 게임이 골라진 채 열리므로 Delete만 누르면 끝난다 |
| Command+Tab, Option+Tab | 창 그림을 보며 윈도우 창끼리 전환. Esc나 빈 곳을 누르면 취소, 목록의 창을 누르면 그 창으로. 카드의 X는 그 창을, Delete는 고른 창을 닫는다(전환 화면은 남는다) |
| Control+Option+D, E, R, L | 바탕화면 보기, 탐색기, 실행, 잠금 |
| Control+Option+방향키 | 창을 왼쪽, 오른쪽에 붙이기, 최대화, 최소화 |
| Command+C, V, X, A, Z | 윈도우 프로그램에서 Ctrl로 듣는다. 전체 화면 게임에는 누른 대로(Alt) 간다 |

매일 쓰는 일:

- 압축 파일(zip, 7z, rar, tar, iso, cab)을 열면 이름이 같은 새 폴더에 풀고 탐색기로 보여 준다. 맥에 든 `bsdtar`를 쓰고, 옛 한글 이름(CP949)도 읽는다(`Core/Archive.swift`).
  `bsdtar`도 격리해 그 파일만 읽고 푸는 폴더에만 쓴다. 맥의 저장 공간이 5GB 아래로 줄면 멈추고, 압축 파일을 오른쪽 클릭해 멈출 수도 있다. 암호가 걸린 것은 zip만 푼다.
- 그림, PDF, 동영상, 소리는 우리 창(`Viewer.swift`)으로 연다. 전에는 그림이 Wine Internet Explorer로 열렸다. 오른쪽 메뉴의 '윈도우 프로그램으로 열기'로 예전처럼 연다.
- 지운 파일은 Control+Z나 오른쪽 메뉴의 '지우기 취소'로 되돌린다. 맥 휴지통에서 제자리로 옮긴다.
- 작업 표시줄의 단추에 마우스를 올리면 그 프로그램의 창 그림이 나온다(`showPeek`). 창 전환 화면과 같은 그림을 쓴다.
- 시작 메뉴의 검색은 앱, 파일(사용자 폴더의 이름, AppData는 뺀다), 인터넷 순서로 찾는다. 방향키로 고르고 Return으로 연다.
- 창을 화면 끝으로 끌면 놓기 전에 붙을 자리를 비춘다(`hint`).
- Command 단축키는 엔진이 한다(`engine/winemac-command-shortcuts.patch`). Command는 원래 Alt라서, 글자를 누를 때만 Alt를 떼고 Ctrl을 누른다. Alt만 눌렀다 떼면 메뉴가 열리므로
  그 사이에 쓰지 않는 키(0xE8)를 넣는다. 끄려면 `HKCU\Software\Wine\Mac Driver`에 `CommandShortcuts`=`n`을 넣는다. 한글 입력기가 Ctrl+C를 가로채 프로그램에 가지 않던 것도 여기서 고쳤다.

맥과 오가는 다른 방법:

- 맥 메뉴 막대의 '윈도우', Dock의 WinRunner, Command+Tab: 하던 화면으로 돌아간다. 프로그램과 창은 켜진 채 숨어 있었던 것이다.
  겹친 순서, 작업 표시줄의 순서, 쓰던 창도 그대로다. macOS는 숨겼던 프로그램을 제멋대로의 순서로 다시 보이므로, 켜져 있는 동안 순서를 적어 두었다가(`rememberOrder`) 뒤에 있어야 할 창부터 차례로 부른다(`raiseWine`, `WindowOrder`).
- '윈도우 관리' 창은 메뉴 막대의 '윈도우'를 오른쪽 버튼으로 누르거나, Dock 아이콘이나 시작 단추의 오른쪽 버튼 메뉴에서 연다.
- 시작 메뉴 전원의 '시스템 종료', 맥 메뉴 막대나 Dock의 '종료'는 윈도우에서 도는 것(게임, 스팀, 뒤에서 도는 프로그램, Wine)을 모두 끄고 앱도 끝낸다(`WindowsMode.shutDownWindows`, `Core/Shutdown.swift`).
  창마다 닫으라고 하고, 저장할지 묻는 앱은 답할 때까지 기다린다(취소, 그냥 종료 가능). 답 없는 스팀 게임은 15초 뒤 끈다. 그다음 `steam.exe -shutdown`, `wineserver -k`, 남은 프로세스 순서로 끝낸다. 맥에서 종료해도 묻는 창이 보이도록 윈도우 화면으로 들어가서 한다.
- '맥으로 돌아가기', 앱이 새 버전으로 바뀔 때, 앱이 갑자기 꺼졌을 때는 윈도우 프로그램이 숨어서 계속 돌고, 다시 열면 이어진다. 인터넷, 탐색기, 설정 창도 있던 자리에 다시 열린다(1초마다 적어 둔다). 맥을 끄거나 로그아웃할 때는 종료를 막지 않는다.
- 맥으로 돌아가면 앱을 숨긴다(`NSApp.hide`). 숨긴 앱은 macOS가 저절로 앞으로 부르지 않으므로, 숨김이 풀리면 사용자가 고른 것으로 본다.
- 새 엔진 파일은 Rosetta가 처음 열 때 번역하느라 스팀 첫 실행이 1분 가까이 걸린다. 엔진을 만들거나 복사한 뒤 `scripts/warm-engine.sh <엔진 폴더>`로 미리 연다(`build-engine.sh`는 스스로 한다).
- 스팀 화면(`Helper/steamwebhelper.c`)은 `--disable-stack-profiler`로 켠다. 크로미움의 속도 재기가 Wine에서 가끔 죽어 스팀이 화면을 다시 켰다.
- 앱을 새로 만들면, 켜져 있던 옛 앱은 맥에서 윈도우로 들어갈 때 스스로 새 앱으로 바뀐다(`AppUpdate.swift`). 파일을 받거나 복사하는 중, 스팀을 설치하는 중에는 바꾸지 않는다. 엔진은 윈도우 프로그램을 다시 켜야 바뀌며, 옛 엔진을 쓰는 프로그램이 있으면 알려 준다.
- `윈도우.app`: 맥 바탕화면에 두는 아이콘. `winrunner://windows`를 열어 바로 들어간다. `WinRunner.app`을 옮기면 다시 만들어야 한다.
- 맥 바탕화면의 빈 곳에서 두 손가락으로 오른쪽으로 쓸면 윈도우로, 윈도우 잠금화면에서 왼쪽으로 쓸면 맥으로 간다. WinRunner가 켜져 있어야 한다.
- 진짜 맥 잠금화면에서는 macOS가 다른 앱의 화면과 입력을 막아 넘어갈 수 없다.

디스코드에 하는 게임 표시(`GamePresence.swift`, `DiscordLink.swift`, `RunningGame.swift`): 5초마다 켜진 스팀 게임을 찾아 맥의 디스코드에 로컬 소켓(`$TMPDIR/discord-ipc-0`, 공식 Rich Presence의 `SET_ACTIVITY`)으로 이름, 시작 시각, 스팀에 공개된 표지의 주소(스팀의 `librarycache`에 있는 파일 이름으로 만든다)만 알린다. 끄면 연결을 끊어 지운다. 설정의 '앱'에서 전체나 게임마다 끌 수 있다. 새로 설치한 게임도 저절로 알리며, 끈 게임만 뺀다(`shell.discordHidden`).

- 사용자가 만든 애플리케이션 ID(`shell.discordApp`)가 있어야 보낸다. 디스코드의 공개 게임 목록에 있는 다른 회사의 ID도 받아들여지지만, 약관(ID는 자기 앱에만, 다른 앱 사칭 금지)에 어긋날 수 있어 쓰지 않는다.
- 스팀 게임이 아니면 게임인지 알 수 없어 알리지 않는다. 계정 토큰은 쓰지 않는다.

디스코드에 유튜브 노래 표시(`MusicPresence.swift`, `PlayingSong.swift`, `browser/youtube-music.user.js`): 사파리의 Userscripts 확장이 유튜브에서만 돌리는 스크립트가 제목, 채널, 썸네일 주소, 재생 위치를 `http://127.0.0.1:41733`으로 보내고, 앱이 4초마다 보고 바뀐 것만 '듣는 중'으로 알린다. 게임과는 따로 연결하므로 함께 뜬다.

- `scripts/youtube-script.sh install`이 비밀값을 만들어 스크립트(`~/Documents/Userscripts`)와 앱 설정(`shell.musicKey`)에 넣는다. 비밀값이 틀린 소식은 버린다. `remove`는 둘 다 지운다. 스크립트를 고치면 다시 `install`한다.
- 일시정지, 음소거, 광고, 탭 닫기에서는 지운다. 말없이 닫힌 탭은 40초 뒤에 지운다. 여러 탭에서 들으면 나중에 튼 것이다.
- 유튜브에 '음악'으로 올라온 영상만 알린다(설정에서 모든 영상으로 바꿀 수 있다). 종류는 영상마다 한 번, 로그인 정보 없이 받은 영상 페이지에서 읽는다. 일부 공개와 비공개 영상은 알리지 않는다.
- https 페이지에서 맥 안의 http 주소로 바로 보내는 것은 WebKit이 막아서 확장의 `GM.xmlHttpRequest`를 쓴다.
- WinRunner가 켜져 있는 동안에만 된다.

작업 관리자(`TaskManager.swift`, `Core/TaskMonitor.swift`): Wine의 `taskmgr.exe`가 아니라 이 앱이 그린다. 목록, 사용량, 끝내기(SIGKILL)를 모두 맥에서 직접 하므로 Wine이 멈춰도 된다.
이 엔진과 보틀에 속한 프로세스만 보이고, 끝내기 직전에 번호와 시작한 때를 다시 확인한다. '응답 없음'은 도우미가 창마다 빈 메시지를 보내 5초 넘게 답이 없을 때이고,
도우미도 6초 넘게 조용하면 윈도우 전체가 멈춘 것으로 보고 '윈도우 모두 끝내기'를 권한다. 화면 위쪽 합계와 '성능'은 맥 전체의 값이다. 잴 수 없는 값(프로세스마다의 네트워크, GHz)은 보이지 않는다.

단축키를 화면에서 받을 때: SwiftUI는 글칸이 쓰는 키도 바깥 화면의 `onKeyPress`에 먼저 준다. `ShellWindow.isTyping`이면 넘겨야 검색칸에서 누른 키가 프로그램을 끄거나 파일을 지우지 않는다. 지우기 키는 `.delete`가 아니라 `KeyPress.isDelete`로 본다.
프로그램 경로: 런처가 `Game.exe`처럼 이름만으로 켠 프로세스는 메모리에 올라온 실행 파일에서 전체 경로를 찾는다(`Leftovers.windowsPath`).

작업 관리자 지킴이(`TaskKeeper.swift`): 윈도우 모드에 처음 들어갈 때 `Contents/Helpers/TaskManager.app`(같은 실행 파일, 다른 ID)을 띄운다. Command+Shift+Esc는 이 지킴이가 받는다.
WinRunner가 1초 안에 답하면 WinRunner의 작업 관리자가 열리고, 답이 없으면 지킴이가 같은 창을 직접 연다(높이 41). 거기서 멈춘 WinRunner도 다시 시작할 수 있다.
윈도우 바탕화면이 지금 화면에 있을 때만 뜨고, WinRunner가 끝나면 함께 끝난다. 평소에는 하는 일이 없어 CPU를 쓰지 않는다(메모리 약 29MB). 맥 전체가 멈추면 열 수 없다.

Command+Tab(`CommandTab.swift`): 윈도우 모드 동안 맥 것을 비공개 함수 `CGSSetSymbolicHotKeyEnabled`로 끄고 우리 것을 등록한다. 권한은 필요 없다.
창 전환 화면이 떠 있는 동안에는 맥의 Option+Esc와 Command+Esc(게임 오버레이)도 같은 방법으로 끄고 취소 키로 쓴다.
앱이 강제로 꺼져도 함께 띄운 프로세스가 되돌린다. 끄기 전에 켜져 있던 것만 다시 켠다. 다른 창 전환 앱이 꺼 둔 것은 건드리지 않는다. Wine 프로그램이 맥의 Command+Tab과 Dock에 나오지 않는 것은
`engine/winemac-mac-apps.patch` 덕분이며, `scripts/build-engine.sh`가 두 엔진에 모두 넣는다.

창 전환 화면의 그림(`Previews.swift`): 맥은 화면 기록 권한이 없는 앱에 다른 앱의 창 그림을 주지 않지만 자기 창은 찍게 해 준다. 그래서 앱이 알림
`local.winrunner.app.mode.preview`를 보내면 Wine 프로그램이 저마다 자기 창을 찍어 보틀의 `winrunner-previews`에 넣고(`engine/winemac-previews.patch`),
앱이 읽는 대로 지운다. 권한은 필요 없다. 최소화하면 윈도우가 창을 아주 작게 다시 그리므로 최소화하기 직전에 찍어 둔다. 전환 화면을 열 때 한 번만 찍으며
움직이지 않는다. 그림이 오기 전(0.1초쯤)이나 이 패치가 없는 엔진에서는 아이콘이 나온다.

파일 탐색기는 보틀의 C: 드라이브 안에서만 움직이고(`BottleFiles.swift`), 지운 파일은 맥 휴지통으로 간다.
위젯, 알림 센터, 가상 데스크톱, Microsoft 계정과 스토어, 윈도우 업데이트, 화면 밝기는 만들지 않았다.

`scripts/build-app.sh debug`로 만든 앱은 `Sources/App/SelfTest.swift`의 명령으로 화면을 자동 조작할 수 있다.
`WINRUNNER_INVISIBLE=1`이면 앱의 창이 투명해져 맥을 쓰는 동안에도 시험할 수 있다. Wine 창은 투명하게 고친 시험용 엔진이 따로 필요하다.

## 인터넷, 스팀, 그래픽

2026-12-28에 Wine 11.23, M5에서 확인한 것:

- 프록시 자동 찾기(WPAD): Wine이 `wpad.local`을 찾는데, 없는 이름에도 주소를 돌려주는 통신사에서는 스팀 첫 업데이트가 멈춘다.
  보틀을 켤 때마다 도메인을 비워 막는다(`WineRunner.prepare`). 레지스트리의 프록시 설정만으로는 막히지 않는다.
- 인터넷 창: 맥의 WebKit으로 그린다(`Browser.swift`). 받은 파일은 보틀의 다운로드 폴더로 간다. 윈도우용 Firefox 162는 켜고 18초쯤 뒤 꺼져 쓰지 않는다.
- 스팀 설치: 공식 설치 파일을 받아 `/S`로 설치한다(`SteamInstall.swift`). 막 설치한 스팀에 `-noverifyfiles`를 주면 나머지 파일을 받지 않고 멈춘다.
- 스팀 화면: 화면을 다른 프로세스에서 그려 까맣게 나온다. `steamwebhelper.exe`를 바꿔 고친다(`SteamScreen.swift`).
  이 방식에서는 `Validating command decoder is not supported`로 죽는 일이 있어 WebGL과 가속 캔버스를 끈다. 상점의 3D 화면은 나오지 않는다.
- `wineserver -k`로도 멈춘 프로그램은 남을 수 있어, 보틀을 끌 때 남은 것을 찾아 끝낸다(`Leftovers.swift`).
- 그래픽: 엔진이 둘이고 보틀마다 고른다. 새 보틀은 게임용을 쓴다.

  | 엔진 | DirectX 9 | 10, 11 | 12 |
  |---|---|---|---|
  | `wine-devel-11.23-dxmt-fast` (빠른 게임용) | 됨(8도) | 됨(기능 수준 11_1까지) | 됨 |
  | `wine-devel-11.23-dxmt` (게임용) | 됨 | 됨(기능 수준 11_1까지) | 안 됨 |
  | `wine-devel-11.23` (기본) | 됨 | 9_3까지만 | 11_0까지만 |

- 게임용 엔진은 `scripts/build-engine.sh`로 만든다. [DXMT](https://github.com/3Shain/dxmt) 4e7b2c7이 DirectX 10~12를 Metal로 그리고,
  [DXVK](https://github.com/doitsujin/dxvk) 3.2.1과 Mesa 26.3.3의 KosmicKrisp가 DirectX 8, 9를 그린다. 만드는 법은 `engine/graphics/README.md`에 있다. 공식 Wine의
  `winemac.so`에는 DXMT가 찾는 함수가 없어 `engine/winemac-dxmt.patch`로 더했다. 프레임마다 Wine에 알리지 않으면 Wine이 게임 화면을 숨긴다.
- 예전 게임용 엔진(`wine-devel-11.23-dxmt`)은 DXMT 0.81이라 DirectX 12가 없다. DXMT의 `dxgi.dll`이 Wine 것을 대신하므로 Wine의 DirectX 12도 만들어지지 않는다.
- Wine 메모장은 원래 BOM 없는 UTF-8 파일을 CP949로 읽는다. `engine/notepad-utf8.patch`로 고쳤고, 저장할 때도 BOM을 붙이지 않는다.
- 윈도우 프로그램이 연 http 주소는 맥 브라우저 대신 인터넷 창이 받는다(`WebLinks.swift`).
- 설치 프로그램은 보이지 않는 창에 딸린 창을 쓰는 일이 많다. 주인 창이 보이지 않으면 대화 상자가 아니라 본 창으로 본다(`helper.c`).
- 앱이 숨겨지면(Command+H, 다른 앱의 '나머지 숨기기') 바탕화면만 사라지므로 맥으로 돌아간다.
- 주 화면이 아닌 모니터는 배경으로 덮는다. 모니터를 연결해 시험한 적은 없다.
- .reg 파일은 UTF-16으로 넣어야 한다. 아니면 regedit이 hex(7) 값을 망가뜨린다.

- 빠른 게임용 엔진은 `engine/ntdll-sync.patch`(msync와 짧은 대기)를 넣어 이벤트, 뮤텍스, 세마포어를 wineserver 없이 처리한다. 시험 프로그램에서
  이벤트 30 → 2.2µs, 4ms 대기의 늦음 1.0 → 0.02ms, 무거운 D3D11 장면 76~83 → 120fps(화면 한계). 실제 게임에서는 아직 재지 않았다.
- `ntdll.so`와 `wineserver`는 짝이라 함께 바꾼다. 켜져 있는 보틀의 엔진 파일은 바꾸지 않는다. 되돌리려면 앱이나 `winrunner engine <보틀> wine-devel-11.23-dxmt`로 바꾼다.
- 공식 빌드의 `ntdll.so`에는 공개된 소스에 없는 코드(`VK_DRIVER_FILES` 설정)가 있다. 없으면 스팀 로그인 창이 뜨지 않아 `engine/ntdll-vulkan.patch`로 넣었다.
- 빠른 엔진에서 스팀을 140번쯤 켰을 때 1~2%가 로그인 창 전에 멈췄다(크로미움 IO 스레드가 `%gs` 명령에서 되풀이해 오류). 예전 엔진은 60번쯤 켜서 없었다.
  원인과 엔진 차이인지는 모른다. 스팀을 다시 켜면 된다.
- msync의 알려진 차이: 핸들을 닫은 뒤 버려진 뮤텍스를 다른 핸들로 기다리면 시간 초과가 난다(Wine 시험 kernel32 sync.c:416, 420).
- 레티나 화면에서 Wine은 게임을 반쪽 해상도로 그리고 그대로 늘려 거칠게 보인다. 빠른 엔진은 `manifest.json`의 `DXMT_METALFX_SPATIAL_SWAPCHAIN`으로
  Apple MetalFX가 2배로 키우게 한다. 스팀 창은 제외했다. 시험 장면에서 속도 차이는 없었다.
- 블루 아카이브(스팀 3557620)가 켜지지 않던 원인: 스팀이 게임보다 먼저 돌리는 32비트 `NGService.exe -install`이 `wow64cpu.dll`에서 끝없이 오류를 냈다.
  32비트에서 64비트로 넘어간 뒤 `mov edx, [rip+0x2ec5]`가 32비트 명령으로 읽혀 주소 0x2ec5를 읽는다(Rosetta 오류). 예전 엔진과 빠른 엔진이 같았다.
  `engine/wow64cpu-rosetta.patch`를 넣으면 설치가 11~14초에 정상으로 끝난다. 보안 프로그램과 게임 파일은 고치지 않았다.
- 유니티 게임의 영상(블루 아카이브의 로고와 첫 화면): `engine/mfreadwrite-shared.patch`가 없으면 DXMT에서 까맣다. `engine/msvproc-chroma.patch`가 없으면
  너비가 8의 배수가 아닌 영상(2340x1080)의 색이 비스듬히 번진다. 원본과의 차이(PSNR)가 18 → 37dB로 줄었다. 64비트 게임에만 넣었다.
- 유니티 게임의 글자(블루 아카이브의 약관 창): 유니티는 `C:\Windows\Fonts`의 파일을 직접 찾는데 Wine은 그 폴더를 비워 두어 글자가 아예 나오지 않는다.
  실행하기 전에 맥에 있는 Arial과 Arial Unicode MS를 그 폴더에 연결한다(`KoreanFonts.linkFiles`). 글꼴 파일은 복사하지 않는다.
- DXMT의 셰이더 캐시는 맥의 사용자 캐시 폴더(`getconf DARWIN_USER_CACHE_DIR`)의 `dxmt/<exe>`에 저장된다. 격리(sandbox) 안에서도 된다.

## 라이선스

앱 코드(`Sources`, `Helper`, `scripts`, `Tests`)는 MIT(`LICENSE`)이다. `engine` 폴더의 Wine과 DXMT 패치는 원래 프로젝트와 같은 LGPL-2.1 이상이고, 나머지는 `engine/LICENSE.md`에 있다.

GPL 코드(Whisky, Explorer++, ReactOS, alt-tab-macos 등)는 복사하지 않는다. Apple D3DMetal은 저장소에 넣지 않는다.
Microsoft의 로고, 배경 사진, 아이콘, 글꼴 파일도 넣지 않는다. 배경과 아이콘은 직접 그리거나 macOS의 SF Symbols를 쓴다.

| 쓴 것 | 라이선스 | 쓰임 |
|---|---|---|
| [Wine](https://www.winehq.org) | LGPL-2.1 이상 | 윈도우 프로그램 실행. 별도 프로그램으로 부르며 저장소에는 없다. |
| [DXMT](https://github.com/3Shain/dxmt) 4e7b2c7 | LGPL-2.1 이상 | 게임용 엔진의 DirectX 10~12. 저장소에는 고친 부분(패치)만 있다. 엔진을 배포하면 고친 Wine 소스(`engine/`)도 공개한다. |
| [anvilmac-runtime](https://github.com/Mhd-tz/anvilmac-runtime) cc8cb5a의 Wine 패치 | LGPL-2.1 이상 | `engine/ntdll-sync.patch`(빠른 동기화 msync와 짧은 대기), `wow64cpu-rosetta.patch`, `winemac-start-race.patch`(원본은 아래의 athei/wine). 원작자는 각 파일 머리에 있다. 모두 빠른 게임용 엔진에 넣었다. |
| [athei/wine](https://github.com/athei/wine) df416a6 | LGPL-2.1 이상 | `engine/winemac-start-race.patch`. 원작자는 Alexander Theissen이다. |
| [DXVK](https://github.com/doitsujin/dxvk) 3.2.1 | zlib | 게임용 엔진의 DirectX 8, 9. 저장소에는 고친 부분만 있다. |
| [Mesa](https://gitlab.freedesktop.org/mesa/mesa) 26.3.3 (KosmicKrisp) | MIT | DXVK가 쓰는 Vulkan. 저장소에는 고친 부분만 있다. |
| [Twemoji Mozilla](https://github.com/mozilla/twemoji-colr) 0.7.0 | 글꼴 Apache-2.0, 그림 CC BY 4.0 | 이모지 글꼴 `engine/fonts/TwemojiMozilla.ttf`. 저작권 표시는 `engine/fonts/LICENSE.md`에 있다. |
| [Proton의 Wine](https://github.com/ValveSoftware/wine) 164af86d | LGPL-2.1 이상 | `engine/mfreadwrite-shared.patch`(유니티 영상). 원작자는 Rémi Bernon이다. |
| [libinotify-kqueue](https://github.com/libinotify-kqueue/libinotify-kqueue) 20240724 | MIT | wineserver를 만들 때 머리 파일만 받는다. 라이브러리는 받은 Wine에 들어 있다. |
| [win11React](https://github.com/blueedgetechno/win11React) | CC0-1.0 | 작업 표시줄과 메뉴의 크기, 색을 참고했다. 코드는 복사하지 않았다. |

Explorer++(GPL-3.0)를 탐색기로 쓰려 했으나 1.4.0 x64가 Wine 11.23에서 시작하자마자 죽어 직접 만들었다.
