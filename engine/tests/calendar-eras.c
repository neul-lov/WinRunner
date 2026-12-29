/* Delphi programs walk the eras of the optional calendar at startup and crash
   when the name of the only era is empty. Prints "ok" when every name is there. */
#include <windows.h>
#include <stdio.h>
static int n, empty;
static BOOL CALLBACK cb(WCHAR *s, CALID id, LPWSTR r, LPARAM l)
{ n++; if (!s[0]) empty++; printf(" ["); for (; *s; s++) printf("%04x ", *s); printf("]"); return TRUE; }
int main(void)
{
    static const struct { const WCHAR *l; int c; } t[] = {{L"ko-KR",5},{L"ko-KR",1},{L"ja-JP",3},{L"zh-TW",4},{L"th-TH",7},{L"ar-SA",6},{L"he-IL",8},{L"en-US",1}};
    WCHAR b[80]; int bad = 0;
    for (int i = 0; i < 8; i++) {
        static const int types[] = {CAL_SERASTRING, CAL_IYEAROFFSETRANGE, CAL_SABBREVERASTRING, CAL_SSHORTDATE};
        GetLocaleInfoEx(t[i].l, LOCALE_IOPTIONALCALENDAR, b, 80);
        printf("%ls cal %d optional %ls:", t[i].l, t[i].c, b);
        for (int k = 0; k < 4; k++) { empty = 0; EnumCalendarInfoExEx(cb, t[i].l, t[i].c, NULL, types[k], 0); if (!k) bad += empty; printf(" |"); }
        printf("\n");
    }
    puts(bad ? "EMPTY ERA NAME" : "ok"); return bad;
}
