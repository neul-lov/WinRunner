#!/bin/sh
# Helper의 C 파일들을 윈도우 프로그램으로 빌드해 Sources/Core/HelperBinary.swift에 넣는다.
# C 파일을 고쳤을 때만 실행한다. Homebrew의 llvm과 lld가 필요하다.
set -eu
cd "$(dirname "$0")/.."
llvm=$(brew --prefix llvm)/bin
out=.build/helper
mkdir -p "$out"
imports() { # DLL 이름, 함수들
  dll=$1; shift
  { echo "LIBRARY $dll.dll"; echo EXPORTS; printf '%s\n' "$@"; } > "$out/$dll.def"
  "$llvm/llvm-dlltool" -m i386:x86-64 -d "$out/$dll.def" -l "$out/$dll.lib"
}
imports kernel32 GetStdHandle ReadFile WriteFile CreateThread Sleep ExitProcess OpenProcess CloseHandle \
  QueryFullProcessImageNameW WideCharToMultiByte MultiByteToWideChar GetCommandLineW GetModuleFileNameW \
  GetStartupInfoW CreateProcessW WaitForSingleObject GetExitCodeProcess GetLastError GetTickCount
imports user32 EnumWindows IsWindow IsWindowVisible IsIconic IsZoomed GetWindow GetWindowLongW \
  InternalGetWindowText GetWindowRect GetWindowThreadProcessId GetForegroundWindow SetForegroundWindow \
  ShowWindowAsync PostMessageW SetWindowPos GetSystemMetrics \
  PrivateExtractIconsW GetIconInfo DestroyIcon CreateIcon CopyImage \
  RegisterClassW CreateWindowExW DefWindowProcW GetMessageW DispatchMessageW SendMessageW SendNotifyMessageW \
  RegisterWindowMessageW FindWindowExW SendMessageCallbackW PeekMessageW MsgWaitForMultipleObjects
imports gdi32 CreateCompatibleDC GetDIBits DeleteObject DeleteDC
build() { # C 파일, 만들 exe
  "$llvm/clang" -target x86_64-pc-windows-gnu -Os -Wall -ffreestanding -fno-builtin -mno-stack-arg-probe \
    -fno-asynchronous-unwind-tables -c "Helper/$1.c" -o "$out/$1.o"
  lld-link /nologo /entry:start /subsystem:windows /nodefaultlib /Brepro \
    "/out:$out/$2.exe" "$out/$1.o" "$out/kernel32.lib" "$out/user32.lib" "$out/gdi32.lib"
}
build helper winrunner-helper
build steamwebhelper steamwebhelper
{
  echo "// scripts/build-helper.sh가 Helper의 C 파일로 만든 파일. 직접 고치지 않는다."
  echo "enum HelperBinary {"
  echo "    static let base64 = \"$(base64 -i "$out/winrunner-helper.exe")\""
  echo "    static let steamWebHelper = \"$(base64 -i "$out/steamwebhelper.exe")\""
  echo "}"
} > Sources/Core/HelperBinary.swift
ls -l "$out"/*.exe
