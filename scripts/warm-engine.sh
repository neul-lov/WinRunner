#!/bin/sh
# 엔진 파일을 미리 한 번씩 연다. 새 파일은 Rosetta가 처음 열 때 번역하는데, 큰 파일은 30초가 넘게 걸려 스팀이 그만큼 멈춰 있었다.
# 번역한 결과는 macOS가 보관하므로 엔진을 새로 만들거나 복사한 뒤 한 번만 하면 된다.
set -eu
lib="$1/Wine Devel.app/Contents/Resources/wine/lib"
tool=$(mktemp -d)
trap 'rm -rf "$tool"' EXIT
cat > "$tool/open.c" <<'C'
#include <dlfcn.h>
#include <stdio.h>
#include <unistd.h>
/* 파일마다 새로 실행한다. 정리 코드가 돌지 않게 바로 끝낸다. */
int main(int argc, char **argv) { if (argc > 1) if (!dlopen(argv[1], RTLD_LAZY | RTLD_LOCAL)) fprintf(stderr, "%.200s\n", dlerror()); _exit(0); }
C
/usr/bin/clang -arch x86_64 "$tool/open.c" -o "$tool/open"
find "$lib" -type f \( -name '*.so' -o -name '*.dylib' \) -print0 |
  # xargs는 시스템 프로그램이라 DYLD_ 값을 넘겨주지 않는다. env가 다시 넣는다.
  xargs -0 -n 1 -P 4 env DYLD_FALLBACK_LIBRARY_PATH="$lib:$lib/wine/x86_64-unix:/usr/lib" "$tool/open" || true
