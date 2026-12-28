// 스팀 화면을 그리는 steamwebhelper.exe를 대신 실행하는 작은 프로그램.
// 스팀은 화면을 다른 프로세스에서 그려 창에 보내는데, 맥용 Wine은 이것을 지원하지 않아 로그인 창이 까맣게 나온다.
// 원래 파일(steamwebhelper_real.exe)에 한 프로세스에서 그리라는 옵션을 붙여 실행하고 끝날 때까지 기다린다.
// --disable-software-rasterizer는 붙이지 않는다. 붙이면 상점의 영상이 재생될 때 'Validating command decoder is not supported' 오류로
// 스팀 화면 전체가 꺼졌다 켜지기를 되풀이한다. WebGL은 CPU로 그려 느리므로 끈다.
// --disable-stack-profiler: 크로미움이 자기 속도를 재려고 다른 스레드의 스택을 읽다가 Wine에서 가끔 죽어(StackCopier), 스팀이 화면을 다시 켜느라 10초 넘게 더 걸렸다.
typedef unsigned short WCHAR;
typedef unsigned int DWORD;
typedef void *HANDLE;
#define API __declspec(dllimport)
API WCHAR *__stdcall GetCommandLineW(void);
API DWORD __stdcall GetModuleFileNameW(HANDLE, WCHAR *, DWORD);
API void __stdcall GetStartupInfoW(void *);
API int __stdcall CreateProcessW(const WCHAR *, WCHAR *, void *, void *, int, DWORD, void *, const WCHAR *, void *, void *);
API DWORD __stdcall WaitForSingleObject(HANDLE, DWORD);
API int __stdcall GetExitCodeProcess(HANDLE, DWORD *);
API DWORD __stdcall GetLastError(void);
API void __stdcall ExitProcess(DWORD);

static WCHAR exe[1024], command[32768];
static const WCHAR suffix[] = u"_real.exe";
static const WCHAR options[] = u" --in-process-gpu --disable-gpu --disable-gpu-compositing"
    u" --disable-3d-apis --disable-accelerated-2d-canvas --disable-accelerated-video-decode --disable-stack-profiler";

void start(void) {
    DWORD n = GetModuleFileNameW(0, exe, 1000), k = 0;
    if (n < 5 || n >= 1000) ExitProcess(1);
    n -= 4; // ".exe"
    for (int i = 0; suffix[i]; i++) exe[n++] = suffix[i];

    // 받은 명령에서 첫 단어(자기 이름)만 바꾼다.
    const WCHAR *rest = GetCommandLineW();
    if (*rest == '"') {
        for (rest++; *rest && *rest != '"'; rest++);
        if (*rest) rest++;
    } else {
        while (*rest && *rest != ' ') rest++;
    }
    command[k++] = '"';
    for (DWORD i = 0; i < n; i++) command[k++] = exe[i];
    command[k++] = '"';
    while (*rest && k < 32600) command[k++] = *rest++;
    for (int i = 0; options[i]; i++) command[k++] = options[i];

    static long long startup[13]; // STARTUPINFOW, 104바이트
    struct { HANDLE process, thread; DWORD processId, threadId; } child;
    GetStartupInfoW(startup);
    if (!CreateProcessW(exe, command, 0, 0, 1, 0, 0, 0, startup, &child)) ExitProcess(GetLastError());
    WaitForSingleObject(child.process, 0xFFFFFFFF);
    DWORD code = 1;
    GetExitCodeProcess(child.process, &code);
    ExitProcess(code);
}
