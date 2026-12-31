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
// 트레이: 작업 표시줄 오른쪽에 숨는 프로그램이 바뀔 때마다
//   T \t 창번호 \t 아이콘 번호 \t 알림 번호 \t 판 \t 실행 파일 경로 \t 이름
//   ...
//   TEND
//   J \t 창번호 \t 아이콘 번호 \t 크기 \t BGRA 픽셀(16진수). 그림이 새로 왔을 때만
// 응답 없음: "watch 1"을 받은 동안 1초마다 H \t 창번호 \t 창번호 ... (5초 넘게 답이 없는 창. 없으면 H만)
//   이 줄이 오지 않으면 Wine 전체가 멈춘 것이다.
// 입력: "activate 창번호" "minimize 창번호" "maximize 창번호" "restore 창번호" "close 창번호"
//       "move 창번호 x y" "place 창번호 x y 너비 높이" "taskbar 높이" "icon 요청번호 순서 파일 경로"
//       "tray 창번호 아이콘번호 단추 횟수 x y" (단추는 0이 왼쪽, 1이 오른쪽)
//       "trayadd 창번호 아이콘번호 알림번호 판 이름" (앞서 돌던 도우미가 알던 아이콘을 이어받는다)
//       "watch 1" "watch 0" (작업 관리자가 열려 있는 동안만 창이 답하는지 살핀다)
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
typedef struct { unsigned style; LPARAM (*proc)(HANDLE, unsigned, unsigned long long, LPARAM); int class_extra, window_extra;
                 HANDLE instance, icon, cursor, brush; const WCHAR *menu, *name; } WNDCLASSW;
typedef struct { HANDLE window; unsigned message; unsigned long long w; LPARAM l; DWORD time; int x, y; DWORD more; } MSG;
typedef struct { unsigned long long kind; DWORD size; const void *data; } COPYDATASTRUCT;
API unsigned short RegisterClassW(const WNDCLASSW *);
API HANDLE CreateWindowExW(DWORD, const WCHAR *, const WCHAR *, DWORD, int, int, int, int, HANDLE, HANDLE, HANDLE, void *);
API LPARAM DefWindowProcW(HANDLE, unsigned, unsigned long long, LPARAM);
API BOOL GetMessageW(MSG *, HANDLE, unsigned, unsigned);
API LPARAM DispatchMessageW(const MSG *);
API LPARAM SendMessageW(HANDLE, unsigned, unsigned long long, LPARAM);
API BOOL SendNotifyMessageW(HANDLE, unsigned, unsigned long long, LPARAM);
API BOOL SendMessageCallbackW(HANDLE, unsigned, unsigned long long, LPARAM, void (*)(HANDLE, unsigned, unsigned long long, LPARAM), unsigned long long);
API BOOL PeekMessageW(MSG *, HANDLE, unsigned, unsigned, unsigned);
API DWORD MsgWaitForMultipleObjects(DWORD, const HANDLE *, BOOL, DWORD, DWORD);
API DWORD GetTickCount(void);
API unsigned RegisterWindowMessageW(const WCHAR *);
API HANDLE FindWindowExW(HANDLE, HANDLE, const WCHAR *, const WCHAR *);
API HANDLE CreateIcon(HANDLE, int, int, unsigned char, unsigned char, const unsigned char *, const unsigned char *);
API HANDLE CopyImage(HANDLE, unsigned, int, int, unsigned);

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
    if (!IsWindowVisible(window)) return 1; // 대부분이 보이지 않는 창이다. 나머지는 물어볼 때마다 wineserver가 일한다.
    int style = GetWindowLongW(window, -16 /* GWL_STYLE */);
    int caption = (style & 0xC00000) == 0xC00000 /* WS_CAPTION */;
    int extra = GetWindowLongW(window, -20 /* GWL_EXSTYLE */);
    HANDLE owner = GetWindow(window, 4 /* GW_OWNER */);
    // 설치 프로그램은 보이지 않거나 크기가 없는 창에 딸린 창을 쓰는 일이 많다. 사용자에게는 그것이 본 창이다.
    if (owner && (!IsWindowVisible(owner) || !GetWindowRect(owner, &r) || r.right <= r.left || r.bottom <= r.top)) owner = 0;
    // 보이고, 도구 창이 아니고, 제목이 있는 창만. 딸린 창은 제목 줄이 있는 것(대화 상자)만
    if (owner && !caption) return 1;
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

// 아이콘의 픽셀을 읽는다. side는 아이콘의 실제 크기와 같아야 한다.
static int read_icon(HANDLE icon, int side, unsigned char *pixels, unsigned char *mask) {
    ICONINFO info;
    int found = 0, size = side * side * 4;
    if (!icon || !GetIconInfo(icon, &info)) return 0;
    BITMAPINFOHEADER header = { sizeof header, side, -side, 1, 32, { 0 } };
    HANDLE dc = CreateCompatibleDC(0);
    if (info.color && GetDIBits(dc, info.color, 0, side, pixels, &header, 0) == side) {
        int alpha = 0;
        for (int i = 3; i < size; i += 4) alpha |= pixels[i];
        // 옛날 아이콘은 투명도가 따로 있는 마스크에 들어 있다.
        if (!alpha && GetDIBits(dc, info.mask, 0, side, mask, &header, 0) == side)
            for (int i = 0; i < size; i += 4) pixels[i + 3] = mask[i] ? 0 : 255;
        found = 1;
    }
    DeleteDC(dc);
    if (info.color) DeleteObject(info.color);
    if (info.mask) DeleteObject(info.mask);
    return found;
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
    if (MultiByteToWideChar(65001, 0, file, -1, path, 1024) &&
        PrivateExtractIconsW(path, index, SIDE, SIDE, &icon, &id, 1, 0) == 1) found = read_icon(icon, SIDE, pixels, mask);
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

// MARK: 트레이
//
// 프로그램은 트레이 아이콘을 Shell_TrayWnd라는 창에 보낸다. Wine에서 그 창을 가진 explorer.exe는 아이콘을 맥의 메뉴 막대에 두는데,
// 윈도우 모드에서는 메뉴 막대가 덮여 있어 숨은 프로그램을 꺼낼 수 없다. 그래서 같은 이름의 창을 더 앞에 두고 먼저 받는다.
// 받은 것은 explorer.exe에도 그대로 넘겨서, 이 도우미가 없는 동안에도 프로그램이 보내는 것이 이어지게 한다.

enum { TRAY_MAX = 32, TRAY_SIDE = 32 };
static struct {
    HANDLE owner;
    unsigned id, message, version;
    int used, adopted, hidden, has_icon, fresh;
    WCHAR tip[128];
    unsigned char pixels[TRAY_SIDE * TRAY_SIDE * 4];
} tray[TRAY_MAX];
static volatile int tray_changed, tray_lock;
static HANDLE tray_window;
static const WCHAR tray_class[] = L"Shell_TrayWnd";

static void lock(void) { while (__atomic_exchange_n(&tray_lock, 1, __ATOMIC_ACQUIRE)) Sleep(1); }
static void unlock(void) { __atomic_store_n(&tray_lock, 0, __ATOMIC_RELEASE); }

// Wine의 shell32가 보내는 모양(dlls/shell32/systray.c의 notify_data)
struct notify {
    int window;
    unsigned id, flags, message;
    struct { unsigned width, height, planes, bits; } icon;
    WCHAR tip[128];
    DWORD state, state_mask;
    WCHAR info[256];
    unsigned version;
    WCHAR info_title[64];
    DWORD info_flags;
    unsigned char guid[16];
    unsigned balloon[4];
    unsigned char bits[];
};

static HANDLE tray_icon(const struct notify *n, DWORD size) {
    unsigned long long w = n->icon.width, h = n->icon.height;
    if (!w || !h || w > 256 || h > 256 || n->icon.planes > 4 || n->icon.bits > 32) return 0;
    unsigned long long mask = (w * h + 15) / 16 * 2, color = (n->icon.planes * w * h * n->icon.bits + 15) / 16 * 2;
    if (size < sizeof *n + mask + color) return 0;
    HANDLE icon = CreateIcon(0, (int)w, (int)h, n->icon.planes, n->icon.bits, n->bits, n->bits + mask);
    if (!icon || (w == TRAY_SIDE && h == TRAY_SIDE)) return icon;
    HANDLE scaled = CopyImage(icon, 1 /* IMAGE_ICON */, TRAY_SIDE, TRAY_SIDE, 0);
    DestroyIcon(icon);
    return scaled;
}

// 아는 아이콘이 아니어도 고치라고 하면 새로 만든다. 도우미가 켜지기 전부터 있던 아이콘일 수 있다.
static BOOL tray_message(unsigned kind, const struct notify *n, DWORD size, BOOL forwarded) {
    static unsigned char pixels[TRAY_SIDE * TRAY_SIDE * 4], mask[TRAY_SIDE * TRAY_SIDE * 4];
    HANDLE owner = (HANDLE)(LPARAM)n->window;
    int i, has_icon = 0;
    BOOL ok = 1;
    if (kind > 2 && kind != 4) return forwarded;
    if (kind < 2 && (n->flags & 2 /* NIF_ICON */)) {
        HANDLE icon = tray_icon(n, size);
        has_icon = read_icon(icon, TRAY_SIDE, pixels, mask);
        if (icon) DestroyIcon(icon);
    }
    lock();
    for (i = 0; i < TRAY_MAX; i++) if (tray[i].used && tray[i].owner == owner && tray[i].id == n->id) break;
    int known = i < TRAY_MAX;
    if (kind == 2 /* NIM_DELETE */ || kind == 4 /* NIM_SETVERSION */) {
        if (!known) ok = 0;
        else if (kind == 2) { tray[i].used = 0; tray_changed = 1; }
        else tray[i].version = n->version;
        unlock();
        return ok || forwarded;
    }
    if (kind == 0 /* NIM_ADD */ && known) {
        // 이어받은 아이콘은 그 프로그램에게는 처음 넣는 것이다.
        if (tray[i].adopted) tray[i].adopted = 0; else ok = 0;
    }
    if (!known && (kind == 0 || forwarded) && IsWindow(owner)) {
        for (i = 0; i < TRAY_MAX && tray[i].used; i++);
        if (i < TRAY_MAX) {
            tray[i].owner = owner;
            tray[i].id = n->id;
            tray[i].message = tray[i].version = 0;
            tray[i].hidden = tray[i].has_icon = tray[i].fresh = tray[i].adopted = 0;
            tray[i].tip[0] = 0;
            tray[i].used = 1;
            known = 1;
        }
    }
    if (!known) { unlock(); return forwarded; }
    if (n->flags & 1 /* NIF_MESSAGE */) tray[i].message = n->message;
    if (n->flags & 4 /* NIF_TIP */) {
        int c = 0;
        for (; c < 127 && n->tip[c]; c++) tray[i].tip[c] = n->tip[c];
        tray[i].tip[c] = 0;
    }
    if (n->flags & 8 /* NIF_STATE */ && n->state_mask & 1 /* NIS_HIDDEN */) tray[i].hidden = n->state & 1;
    if (has_icon) {
        for (int c = 0; c < (int)sizeof pixels; c++) tray[i].pixels[c] = pixels[c];
        tray[i].has_icon = tray[i].fresh = 1;
    }
    tray_changed = 1;
    unlock();
    return ok || forwarded;
}

// 맥에 다녀오면 도우미가 새로 켜진다. TaskbarCreated를 듣지 않는 옛 프로그램의 아이콘도 남아 있게 앱이 알던 것을 돌려준다.
static void adopt_tray(HANDLE owner, unsigned id, unsigned message, unsigned version, const char *name) {
    int i, slot = -1;
    if (!IsWindow(owner)) return;
    lock();
    for (i = TRAY_MAX - 1; i >= 0; i--) {
        if (!tray[i].used) slot = i;
        else if (tray[i].owner == owner && tray[i].id == id) break;
    }
    if (i < 0 && slot >= 0) {
        tray[slot].owner = owner;
        tray[slot].id = id;
        tray[slot].message = message;
        tray[slot].version = version;
        tray[slot].hidden = tray[slot].has_icon = tray[slot].fresh = 0;
        if (!MultiByteToWideChar(65001, 0, name, -1, tray[slot].tip, 128)) tray[slot].tip[0] = 0;
        tray[slot].tip[127] = 0;
        tray[slot].used = tray[slot].adopted = 1;
        tray_changed = 1;
    }
    unlock();
}

static LPARAM tray_proc(HANDLE window, unsigned message, unsigned long long w, LPARAM l) {
    if (message == 0x10 /* WM_CLOSE */) return 0;
    HANDLE next = 0;
    // 트레이 말고 이 이름의 창이 받는 것(모두 최소화 등)은 원래 주인에게 넘긴다.
    if (message == 0x4A /* WM_COPYDATA */ || message == 0x111 /* WM_COMMAND */ || (message >= 0x400 /* WM_USER */ && message < 0x8000)) {
        while ((next = FindWindowExW(0, next, tray_class, 0)) && next == window);
        LPARAM result = next ? SendMessageW(next, message, w, l) : 0;
        const COPYDATASTRUCT *copy = (const COPYDATASTRUCT *)l;
        if (message != 0x4A || !copy || copy->size < sizeof(struct notify)) return result;
        return tray_message((unsigned)copy->kind, copy->data, copy->size, result != 0);
    }
    return DefWindowProcW(window, message, w, l);
}

static DWORD host_tray(void *unused) {
    WNDCLASSW c = { 0, tray_proc, 0, 0, 0, 0, 0, 0, 0, tray_class };
    MSG m;
    if (!RegisterClassW(&c)) return 0;
    // 보이지 않지만 항상 위에 있는 창이라 이름으로 찾으면 explorer.exe의 창보다 먼저 나온다.
    tray_window = CreateWindowExW(0x8000088 /* NOACTIVATE | TOOLWINDOW | TOPMOST */, tray_class, 0, 0x80000000 /* WS_POPUP */, 0, 0, 0, 0, 0, 0, 0, 0);
    if (!tray_window) return 0;
    // 진짜 윈도우에서 explorer.exe가 다시 켜졌을 때처럼, 이미 켜져 있는 프로그램에 아이콘을 다시 보내 달라고 한다.
    PostMessageW((HANDLE)0xFFFF /* HWND_BROADCAST */, RegisterWindowMessageW(L"TaskbarCreated"), 0, 0);
    while (GetMessageW(&m, 0, 0, 0) > 0) DispatchMessageW(&m);
    return 0;
}

// 바뀐 것이 있으면 목록과 새 그림을 보낸다. 1/7초에 한 번만 부르므로 아이콘을 계속 움직이는 프로그램이 있어도 많이 보내지 않는다.
static void send_tray(void) {
    static WCHAR tip[128];
    static unsigned char pixels[sizeof tray[0].pixels];
    const char *hex = "0123456789abcdef";
    for (int i = 0; i < TRAY_MAX; i++)
        if (tray[i].used && !IsWindow(tray[i].owner)) { lock(); tray[i].used = 0; tray_changed = 1; unlock(); }
    if (!__atomic_exchange_n(&tray_changed, 0, __ATOMIC_ACQ_REL)) return;
    for (int pass = 0; pass < 2; pass++) {
        for (int i = 0; i < TRAY_MAX; i++) {
            lock();
            int shown = tray[i].used && !tray[i].hidden && tray[i].message, fresh = shown && tray[i].fresh, length = 0;
            HANDLE owner = tray[i].owner;
            unsigned id = tray[i].id, message = tray[i].message, version = tray[i].version;
            for (; tray[i].tip[length]; length++) tip[length] = tray[i].tip[length];
            if (pass && fresh) {
                for (int c = 0; c < (int)sizeof pixels; c++) pixels[c] = tray[i].pixels[c];
                tray[i].fresh = 0;
            }
            unlock();
            if (!shown || (pass && !fresh)) continue;
            used = 0;
            puts_(pass ? "J\t" : "T\t");
            put_number((long long)owner);
            put('\t');
            put_number(id);
            put('\t');
            if (pass) {
                put_number(TRAY_SIDE);
                put('\t');
                for (int c = 0; c < (int)sizeof pixels; c++) { put(hex[pixels[c] >> 4]); put(hex[pixels[c] & 15]); }
            } else {
                put_number(message);
                put('\t');
                put_number(version);
                put('\t');
                put_path(owner);
                put('\t');
                if (length) put_wide(tip, length);
            }
            put('\n');
            send(now, used);
        }
        if (!pass) send("TEND\n", 5);
    }
}

// 숨은 프로그램의 아이콘을 누른 것처럼 알린다. 창을 다시 띄우거나 메뉴를 여는 것은 그 프로그램이 한다.
static void click_tray(HANDLE owner, unsigned id, int right, int count, int x, int y) {
    unsigned message = 0, version = 0;
    lock();
    for (int i = 0; i < TRAY_MAX; i++)
        if (tray[i].used && tray[i].owner == owner && tray[i].id == id) { message = tray[i].message; version = tray[i].version; }
    unlock();
    if (!message) return;
    unsigned down = right ? 0x204 /* WM_RBUTTONDOWN */ : 0x201 /* WM_LBUTTONDOWN */;
    unsigned events[4] = { 0x200 /* WM_MOUSEMOVE */, count > 1 ? down + 2 /* DBLCLK */ : down, down + 1 /* UP */, 0 };
    if (version) events[3] = right ? 0x7B /* WM_CONTEXTMENU */ : 0x400 /* NIN_SELECT */;
    for (int i = 0; i < 4; i++) {
        if (!events[i]) continue;
        if (version >= 4) SendNotifyMessageW(owner, message, (x & 0xFFFF) | (unsigned long long)(y & 0xFFFF) << 16, (LPARAM)(events[i] | (id & 0xFFFF) << 16));
        else SendNotifyMessageW(owner, message, id, events[i]);
    }
}

// MARK: 응답 없음
//
// 아무 일도 하지 않는 메시지(WM_NULL)를 보내 두고 답을 기다린다. 진짜 윈도우처럼 5초 넘게 답이 없으면 응답 없음이다.
// Wine의 IsHungAppWindow는 창이 가만히 기다리기만 해도 멈춘 것으로 볼 수 있어 쓰지 않는다.

enum { PROBE_MAX = 64, HUNG_AFTER = 5000 };
static struct { HANDLE window; DWORD asked; unsigned turn; int waiting, seen; } probes[PROBE_MAX];
static volatile int watching;

static void answered(HANDLE window, unsigned message, unsigned long long key, LPARAM result) {
    unsigned i = key & 0xFF;
    if (i < PROBE_MAX && probes[i].turn == (unsigned)(key >> 8)) probes[i].waiting = 0;
}

static BOOL probe_window(HANDLE window, LPARAM unused) {
    static unsigned turn;
    int i, slot = -1;
    if (!IsWindowVisible(window)) return 1;
    for (i = PROBE_MAX - 1; i >= 0; i--) {
        if (probes[i].window == window) break;
        if (!probes[i].window) slot = i;
    }
    if (i < 0) {
        if (slot < 0) return 1;
        i = slot;
        probes[i].window = window;
        probes[i].waiting = 0;
    }
    probes[i].seen = 1;
    if (probes[i].waiting) return 1;
    turn = (turn + 1) & 0xFFFFFF;
    probes[i].turn = turn;
    probes[i].asked = GetTickCount();
    probes[i].waiting = 1;
    if (!SendMessageCallbackW(window, 0 /* WM_NULL */, 0, 0, answered, (unsigned long long)turn << 8 | i)) probes[i].waiting = 0;
    return 1;
}

static DWORD probe(void *unused) {
    static char line[PROBE_MAX * 24 + 8];
    MSG m;
    for (;;) {
        if (!watching) {
            for (int i = 0; i < PROBE_MAX; i++) probes[i].window = 0, probes[i].waiting = 0;
            Sleep(500);
            continue;
        }
        for (int i = 0; i < PROBE_MAX; i++) probes[i].seen = 0;
        EnumWindows(probe_window, 0);
        int length = 0;
        DWORD now_ = GetTickCount();
        line[length++] = 'H';
        for (int i = 0; i < PROBE_MAX; i++) {
            if (!probes[i].seen) { probes[i].window = 0; probes[i].waiting = 0; probes[i].turn = 0; continue; }
            if (!probes[i].waiting || now_ - probes[i].asked < HUNG_AFTER) continue;
            char digits[24];
            int n = 0;
            unsigned long long id = (unsigned long long)probes[i].window;
            do digits[n++] = '0' + id % 10; while (id /= 10);
            line[length++] = '\t';
            while (n) line[length++] = digits[--n];
        }
        line[length++] = '\n';
        send(line, length);
        // 답은 이 스레드가 메시지를 꺼낼 때 온다.
        for (DWORD start = GetTickCount(), gone; (gone = GetTickCount() - start) < 1000;) {
            MsgWaitForMultipleObjects(0, 0, 0, 1000 - gone, 0x4FF /* QS_ALLINPUT */);
            while (PeekMessageW(&m, 0, 0, 0, 1 /* PM_REMOVE */)) DispatchMessageW(&m);
        }
    }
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
    long long n[6];
    const char *rest;
    if (match(line, "taskbar", n, 1)) { taskbar = (int)n[0]; return; }
    if (match(line, "watch", n, 1)) { watching = (int)n[0]; return; }
    if ((rest = match(line, "icon", n, 2))) { if (*rest == ' ') send_icon((int)n[0], (int)n[1], rest + 1); return; }
    if (match(line, "tray", n, 6)) { click_tray((HANDLE)n[0], (unsigned)n[1], (int)n[2], (int)n[3], (int)n[4], (int)n[5]); return; }
    if ((rest = match(line, "trayadd", n, 4))) { adopt_tray((HANDLE)n[0], (unsigned)n[1], (unsigned)n[2], (unsigned)n[3], *rest == ' ' ? rest + 1 : ""); return; }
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
    CreateThread(0, 0, host_tray, 0, 0, 0);
    CreateThread(0, 0, probe, 0, 0, 0);
    for (;;) {
        send_tray();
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
