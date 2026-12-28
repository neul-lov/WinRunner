// 보틀 도우미. 보틀 안에서 돌면서 열린 창 목록을 표준 출력으로 알리고,
// 표준 입력으로 받은 명령(창 전환, 최소화, 닫기)을 실행한다. 입력이 닫히면 끝난다.
//
// 출력: 목록이 바뀔 때마다
//   W \t 창번호 \t 상태(f=앞, m=최소화, x=최대화, 없으면 -) \t 왼쪽 \t 위 \t 너비 \t 높이 \t 실행 파일 경로 \t 제목
//   ...
//   END
// 입력: "activate 창번호" "minimize 창번호" "close 창번호" "taskbar 높이"
//
// 윈도우용 헤더 없이 빌드하도록 필요한 선언만 직접 적었다.

typedef void *HANDLE;
typedef unsigned short WCHAR;
typedef unsigned int DWORD;
typedef int BOOL;
typedef long long LPARAM;
typedef struct { int left, top, right, bottom; } RECT;

#define API __declspec(dllimport)
API HANDLE GetStdHandle(DWORD);
API BOOL ReadFile(HANDLE, void *, DWORD, DWORD *, void *);
API BOOL WriteFile(HANDLE, const void *, DWORD, DWORD *, void *);
API HANDLE CreateThread(void *, unsigned long long, DWORD (*)(void *), void *, DWORD, DWORD *);
API void Sleep(DWORD);
API void ExitProcess(unsigned);
API HANDLE OpenProcess(DWORD, BOOL, DWORD);
API BOOL CloseHandle(HANDLE);
API BOOL QueryFullProcessImageNameW(HANDLE, DWORD, WCHAR *, DWORD *);
API int WideCharToMultiByte(unsigned, DWORD, const WCHAR *, int, char *, int, const char *, BOOL *);
API BOOL EnumWindows(BOOL (*)(HANDLE, LPARAM), LPARAM);
API BOOL IsWindow(HANDLE);
API BOOL IsWindowVisible(HANDLE);
API BOOL IsIconic(HANDLE);
API BOOL IsZoomed(HANDLE);
API HANDLE GetWindow(HANDLE, unsigned);
API int GetWindowLongW(HANDLE, int);
API int InternalGetWindowText(HANDLE, WCHAR *, int);
API BOOL GetWindowRect(HANDLE, RECT *);
API DWORD GetWindowThreadProcessId(HANDLE, DWORD *);
API HANDLE GetForegroundWindow(void);
API BOOL SetForegroundWindow(HANDLE);
API BOOL ShowWindowAsync(HANDLE, int);
API BOOL PostMessageW(HANDLE, unsigned, unsigned long long, LPARAM);
API BOOL SetWindowPos(HANDLE, HANDLE, int, int, int, int, unsigned);
API int GetSystemMetrics(int);

static char now[65536], before[65536];
static int used, before_used = -1;
static volatile int taskbar;

static void put(char c) { if (used < (int)sizeof now) now[used++] = c; }
static void puts_(const char *s) { while (*s) put(*s++); }

static void put_number(long long n) {
    char digits[24];
    int i = 0;
    if (n < 0) { put('-'); n = -n; }
    do digits[i++] = '0' + n % 10; while (n /= 10);
    while (i) put(digits[--i]);
}

static void put_wide(const WCHAR *s, int length) {
    static char utf8[4096];
    int n = WideCharToMultiByte(65001, 0, s, length, utf8, sizeof utf8, 0, 0);
    for (int i = 0; i < n; i++) put((unsigned char)utf8[i] < ' ' ? ' ' : utf8[i]);
}

static BOOL each(HANDLE window, LPARAM unused) {
    static WCHAR title[512], path[1024];
    RECT r;
    DWORD pid = 0, length = 1024;
    // 작업 표시줄에 나올 창만: 보이고, 주인 창이 없고, 도구 창이 아니고, 제목이 있는 것
    if (!IsWindowVisible(window) || GetWindow(window, 4 /* GW_OWNER */)) return 1;
    if (GetWindowLongW(window, -20 /* GWL_EXSTYLE */) & 0x80 /* WS_EX_TOOLWINDOW */) return 1;
    int title_length = InternalGetWindowText(window, title, 512);
    if (!title_length || !GetWindowRect(window, &r)) return 1;
    if (used > (int)sizeof now - 8192) return 0;

    // 최대화한 창이 작업 표시줄 밑으로 들어가지 않게 줄인다. 제목 표시줄이 없는 전체 화면 게임은 건드리지 않는다.
    int limit = GetSystemMetrics(1 /* SM_CYSCREEN */) - taskbar;
    if (taskbar && IsZoomed(window) && !IsIconic(window) && r.bottom > limit &&
        (GetWindowLongW(window, -16 /* GWL_STYLE */) & 0xC00000) == 0xC00000 /* WS_CAPTION */)
        SetWindowPos(window, 0, r.left, r.top, r.right - r.left, limit - r.top,
                     0x4214 /* NOZORDER | NOACTIVATE | NOOWNERZORDER | ASYNCWINDOWPOS */);

    puts_("W\t");
    put_number((long long)window);
    put('\t');
    int flags = used;
    if (window == GetForegroundWindow()) put('f');
    if (IsIconic(window)) put('m');
    if (IsZoomed(window)) put('x');
    if (flags == used) put('-');
    int box[4] = { r.left, r.top, r.right - r.left, r.bottom - r.top };
    for (int i = 0; i < 4; i++) { put('\t'); put_number(box[i]); }
    put('\t');
    GetWindowThreadProcessId(window, &pid);
    HANDLE process = OpenProcess(0x1000 /* QUERY_LIMITED_INFORMATION */, 0, pid);
    if (process) {
        if (QueryFullProcessImageNameW(process, 0, path, &length)) put_wide(path, length);
        CloseHandle(process);
    }
    put('\t');
    put_wide(title, title_length);
    put('\n');
    return 1;
}

static int starts(const char *line, const char *word, long long *number) {
    while (*word) if (*line++ != *word++) return 0;
    if (*line++ != ' ') return 0;
    long long n = 0;
    while (*line >= '0' && *line <= '9') n = n * 10 + (*line++ - '0');
    *number = n;
    return 1;
}

static void command(const char *line) {
    long long n;
    if (starts(line, "taskbar", &n)) { taskbar = (int)n; return; }
    if (starts(line, "activate", &n) && IsWindow((HANDLE)n)) {
        if (IsIconic((HANDLE)n)) ShowWindowAsync((HANDLE)n, 9 /* SW_RESTORE */);
        SetForegroundWindow((HANDLE)n);
    } else if (starts(line, "minimize", &n) && IsWindow((HANDLE)n)) {
        ShowWindowAsync((HANDLE)n, 6 /* SW_MINIMIZE */);
    } else if (starts(line, "close", &n) && IsWindow((HANDLE)n)) {
        PostMessageW((HANDLE)n, 0x112 /* WM_SYSCOMMAND */, 0xF060 /* SC_CLOSE */, 0);
    }
}

static DWORD listen(void *input) {
    static char line[256];
    int length = 0;
    char c;
    DWORD got;
    while (ReadFile(input, &c, 1, &got, 0) && got == 1) {
        if (c == '\n') { line[length] = 0; command(line); length = 0; }
        else if (length < (int)sizeof line - 1) line[length++] = c;
    }
    ExitProcess(0);
    return 0;
}

static int changed(void) {
    if (used != before_used) return 1;
    for (int i = 0; i < used; i++) if (now[i] != before[i]) return 1;
    return 0;
}

void start(void) {
    HANDLE output = GetStdHandle((DWORD)-11);
    DWORD wrote;
    CreateThread(0, 0, listen, GetStdHandle((DWORD)-10), 0, 0);
    for (;;) {
        used = 0;
        EnumWindows(each, 0);
        puts_("END\n");
        if (changed()) {
            if (!WriteFile(output, now, used, &wrote, 0)) ExitProcess(0);
            for (int i = 0; i < used; i++) before[i] = now[i];
            before_used = used;
        }
        // 화면을 가득 채운 창(게임)이 앞에 있으면 성능을 위해 천천히 확인한다.
        RECT r;
        HANDLE front = GetForegroundWindow();
        int full = front && GetWindowRect(front, &r) && r.left <= 0 && r.top <= 0 &&
                   r.right >= GetSystemMetrics(0) && r.bottom >= GetSystemMetrics(1);
        Sleep(full ? 2000 : 400);
    }
}
