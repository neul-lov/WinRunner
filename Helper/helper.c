// 보틀 도우미. 보틀 안에서 돌면서 열린 창 목록을 표준 출력으로 알리고,
// 표준 입력으로 받은 명령(창 전환, 최소화, 닫기)을 실행한다. 입력이 닫히면 끝난다.
//
// 출력: 목록이 바뀔 때마다
//   W \t 창번호 \t 상태 \t 왼쪽 \t 위 \t 너비 \t 높이 \t 실행 파일 경로 \t 제목
//   ...
//   END
//   목록은 앞에 있는 창부터 나온다. 상태 글자는 f=앞, m=최소화, x=최대화, c=제목 줄 있음, n=최소화 버튼,
//   z=최대화 버튼, s=크기 조절 가능, o=다른 창에 딸린 창(대화 상자), q=알림처럼 조용히 뜨는 창, 아무것도 아니면 -
// 아이콘 답: I \t 요청 번호 \t 크기 \t BGRA 픽셀(16진수). 아이콘이 없으면 크기가 0
// 입력: "activate 창번호" "minimize 창번호" "maximize 창번호" "restore 창번호" "close 창번호"
//       "move 창번호 x y" "place 창번호 x y 너비 높이" "taskbar 높이" "icon 요청번호 순서 파일 경로"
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
API int MultiByteToWideChar(unsigned, DWORD, const char *, int, WCHAR *, int);
API unsigned PrivateExtractIconsW(const WCHAR *, int, int, int, HANDLE *, unsigned *, unsigned, unsigned);
typedef struct { BOOL icon; DWORD x, y; HANDLE mask, color; } ICONINFO;
typedef struct { DWORD size; int width, height; unsigned short planes, bits; DWORD rest[6]; } BITMAPINFOHEADER;
API BOOL GetIconInfo(HANDLE, ICONINFO *);
API BOOL DestroyIcon(HANDLE);
API HANDLE CreateCompatibleDC(HANDLE);
API int GetDIBits(HANDLE, HANDLE, unsigned, unsigned, void *, BITMAPINFOHEADER *, unsigned);
API BOOL DeleteObject(HANDLE);
API BOOL DeleteDC(HANDLE);

static char now[65536], before[65536];
static int used, before_used = -1;
static volatile int taskbar;

static HANDLE output;
static volatile int writing;

// 창 목록과 아이콘을 서로 다른 스레드가 쓰므로 한 덩어리씩 순서를 지킨다.
static BOOL send(const char *data, int length) {
    DWORD wrote;
    while (__atomic_exchange_n(&writing, 1, __ATOMIC_ACQUIRE)) Sleep(1);
    BOOL ok = WriteFile(output, data, length, &wrote, 0);
    __atomic_store_n(&writing, 0, __ATOMIC_RELEASE);
    return ok;
}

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

// 창을 띄운 실행 파일. 창이 살아 있는 동안 바뀌지 않으므로 창마다 한 번만 알아본다.
static void put_path(HANDLE window) {
    static struct { HANDLE window; DWORD pid, length; WCHAR path[1024]; } known[32];
    static int next;
    DWORD pid = 0;
    int i;
    GetWindowThreadProcessId(window, &pid);
    for (i = 0; i < 32; i++) if (known[i].window == window && known[i].pid == pid) break;
    if (i == 32) {
        i = next;
        known[i].window = 0;
        known[i].length = 1024;
        HANDLE process = OpenProcess(0x1000 /* QUERY_LIMITED_INFORMATION */, 0, pid);
        if (!process) return;
        BOOL ok = QueryFullProcessImageNameW(process, 0, known[i].path, &known[i].length);
        CloseHandle(process);
        if (!ok) return;
        known[i].window = window;
        known[i].pid = pid;
        next = (next + 1) % 32;
    }
    put_wide(known[i].path, known[i].length);
}

static BOOL each(HANDLE window, LPARAM unused) {
    static WCHAR title[512];
    RECT r;
    int style = GetWindowLongW(window, -16 /* GWL_STYLE */);
    int caption = (style & 0xC00000) == 0xC00000 /* WS_CAPTION */;
    int extra = GetWindowLongW(window, -20 /* GWL_EXSTYLE */);
    HANDLE owner = GetWindow(window, 4 /* GW_OWNER */);
    // 설치 프로그램은 보이지 않거나 크기가 없는 창에 딸린 창을 쓰는 일이 많다. 사용자에게는 그것이 본 창이다.
    if (owner && (!IsWindowVisible(owner) || !GetWindowRect(owner, &r) || r.right <= r.left || r.bottom <= r.top)) owner = 0;
    // 보이고, 도구 창이 아니고, 제목이 있는 창만. 딸린 창은 제목 줄이 있는 것(대화 상자)만
    if (!IsWindowVisible(window) || (owner && !caption)) return 1;
    if (extra & 0x80 /* WS_EX_TOOLWINDOW */) return 1;
    int title_length = InternalGetWindowText(window, title, 512);
    if ((!title_length && !owner) || !GetWindowRect(window, &r)) return 1;
    if (!IsIconic(window) && (r.right <= r.left || r.bottom <= r.top)) return 1;
    // 초점을 받지 않는 창, 또는 제목 줄 없이 항상 위에 있으면서 화면을 채우지 않는 창
    int quiet = (extra & 0x8000000 /* WS_EX_NOACTIVATE */) || ((extra & 8 /* WS_EX_TOPMOST */) && !caption &&
        (r.right - r.left < GetSystemMetrics(0) || r.bottom - r.top < GetSystemMetrics(1)));
    if (used > (int)sizeof now - 8192) return 0;

    // 최대화한 창이 작업 표시줄 밑으로 들어가지 않게 줄인다. 제목 표시줄이 없는 전체 화면 게임은 건드리지 않는다.
    int limit = GetSystemMetrics(1 /* SM_CYSCREEN */) - taskbar;
    if (taskbar && IsZoomed(window) && !IsIconic(window) && r.bottom > limit && caption)
        SetWindowPos(window, 0, r.left, r.top, r.right - r.left, limit - r.top,
                     0x4214 /* NOZORDER | NOACTIVATE | NOOWNERZORDER | ASYNCWINDOWPOS */);

    puts_("W\t");
    put_number((long long)window);
    put('\t');
    int flags = used;
    if (window == GetForegroundWindow()) put('f');
    if (IsIconic(window)) put('m');
    if (IsZoomed(window)) put('x');
    if (caption) put('c');
    if (style & 0x20000 /* WS_MINIMIZEBOX */) put('n');
    if (style & 0x10000 /* WS_MAXIMIZEBOX */) put('z');
    if (style & 0x40000 /* WS_THICKFRAME */) put('s');
    if (owner) put('o');
    if (quiet) put('q');
    if (flags == used) put('-');
    int box[4] = { r.left, r.top, r.right - r.left, r.bottom - r.top };
    for (int i = 0; i < 4; i++) { put('\t'); put_number(box[i]); }
    put('\t');
    put_path(window);
    put('\t');
    put_wide(title, title_length);
    put('\n');
    return 1;
}

// 아이콘 하나를 읽어 바로 보낸다.
static void send_icon(int token, int index, const char *file) {
    enum { SIDE = 64 };
    static WCHAR path[1024];
    static unsigned char pixels[SIDE * SIDE * 4], mask[SIDE * SIDE * 4];
    static char reply[64 + SIDE * SIDE * 8];
    const char *hex = "0123456789abcdef";
    int length = 0, found = 0;
    HANDLE icon = 0;
    unsigned id;
    ICONINFO info;
    if (MultiByteToWideChar(65001, 0, file, -1, path, 1024) &&
        PrivateExtractIconsW(path, index, SIDE, SIDE, &icon, &id, 1, 0) == 1 && icon && GetIconInfo(icon, &info)) {
        BITMAPINFOHEADER header = { sizeof header, SIDE, -SIDE, 1, 32, { 0 } };
        HANDLE dc = CreateCompatibleDC(0);
        if (info.color && GetDIBits(dc, info.color, 0, SIDE, pixels, &header, 0) == SIDE) {
            int alpha = 0;
            for (int i = 3; i < (int)sizeof pixels; i += 4) alpha |= pixels[i];
            // 옛날 아이콘은 투명도가 따로 있는 마스크에 들어 있다.
            if (!alpha && GetDIBits(dc, info.mask, 0, SIDE, mask, &header, 0) == SIDE)
                for (int i = 0; i < (int)sizeof pixels; i += 4) pixels[i + 3] = mask[i] ? 0 : 255;
            found = 1;
        }
        DeleteDC(dc);
        if (info.color) DeleteObject(info.color);
        if (info.mask) DeleteObject(info.mask);
    }
    if (icon) DestroyIcon(icon);

    char digits[12];
    int n = 0;
    reply[length++] = 'I';
    reply[length++] = '\t';
    do digits[n++] = '0' + token % 10; while (token /= 10);
    while (n) reply[length++] = digits[--n];
    reply[length++] = '\t';
    if (found) { reply[length++] = '6'; reply[length++] = '4'; } else reply[length++] = '0';
    reply[length++] = '\t';
    if (found) for (int i = 0; i < (int)sizeof pixels; i++) {
        reply[length++] = hex[pixels[i] >> 4];
        reply[length++] = hex[pixels[i] & 15];
    }
    reply[length++] = '\n';
    send(reply, length);
}

/// 명령 이름이 맞으면 뒤따르는 숫자들을 읽는다. 숫자 다음 위치를 돌려준다.
static const char *match(const char *line, const char *word, long long *numbers, int count) {
    while (*word) if (*line++ != *word++) return 0;
    for (int i = 0; i < count; i++) {
        if (*line++ != ' ') return 0;
        int negative = *line == '-';
        if (negative) line++;
        long long n = 0;
        while (*line >= '0' && *line <= '9') n = n * 10 + (*line++ - '0');
        numbers[i] = negative ? -n : n;
    }
    return line;
}

static volatile int hurry; // 닫으라고 한 뒤 빨리 확인할 횟수

static void command(const char *line) {
    long long n[5];
    const char *rest;
    if (match(line, "taskbar", n, 1)) { taskbar = (int)n[0]; return; }
    if ((rest = match(line, "icon", n, 2))) { if (*rest == ' ') send_icon((int)n[0], (int)n[1], rest + 1); return; }
    // 나머지 명령은 모두 첫 숫자가 창 번호다.
    for (rest = line; *rest && *rest != ' '; rest++);
    if (!match(rest, "", n, 1)) return;
    HANDLE window = (HANDLE)n[0];
    if (!IsWindow(window)) return;
    if (match(line, "activate", n, 1)) {
        if (IsIconic(window)) ShowWindowAsync(window, 9 /* SW_RESTORE */);
        SetForegroundWindow(window);
    } else if (match(line, "minimize", n, 1)) {
        ShowWindowAsync(window, 6 /* SW_MINIMIZE */);
    } else if (match(line, "maximize", n, 1)) {
        ShowWindowAsync(window, 3 /* SW_MAXIMIZE */);
    } else if (match(line, "restore", n, 1)) {
        ShowWindowAsync(window, 9 /* SW_RESTORE */);
    } else if (match(line, "close", n, 1)) {
        PostMessageW(window, 0x112 /* WM_SYSCOMMAND */, 0xF060 /* SC_CLOSE */, 0);
        hurry = 20;
    } else if (match(line, "move", n, 3)) {
        SetWindowPos(window, 0, (int)n[1], (int)n[2], 0, 0, 0x4215 /* + NOSIZE */);
    } else if (match(line, "place", n, 5)) {
        if (IsZoomed(window)) ShowWindowAsync(window, 9);
        SetWindowPos(window, 0, (int)n[1], (int)n[2], (int)n[3], (int)n[4], 0x4214);
    }
}

static DWORD listen(void *input) {
    static char line[2048], block[4096];
    int length = 0;
    DWORD got;
    while (ReadFile(input, block, sizeof block, &got, 0) && got) {
        for (DWORD i = 0; i < got; i++) {
            if (block[i] == '\n') { line[length] = 0; command(line); length = 0; }
            else if (length < (int)sizeof line - 1) line[length++] = block[i];
        }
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
    output = GetStdHandle((DWORD)-11);
    CreateThread(0, 0, listen, GetStdHandle((DWORD)-10), 0, 0);
    for (;;) {
        used = 0;
        EnumWindows(each, 0);
        puts_("END\n");
        if (changed()) {
            if (!send(now, used)) ExitProcess(0);
            for (int i = 0; i < used; i++) before[i] = now[i];
            before_used = used;
        }
        // 화면을 가득 채운 창(게임)이 앞에 있으면 성능을 위해 천천히 확인한다.
        RECT r;
        HANDLE front = GetForegroundWindow();
        int full = front && GetWindowRect(front, &r) && r.left <= 0 && r.top <= 0 &&
                   r.right >= GetSystemMetrics(0) && r.bottom >= GetSystemMetrics(1);
        // 게임 위의 전환 화면에서 창을 닫았으면 바로 사라져 보이도록 잠시 빨리 확인한다.
        for (int i = 0; i < (full ? 13 : 1); i++) {
            Sleep(150);
            if (hurry) { hurry--; break; }
        }
    }
}
