/* command-focus.exe <a|b>: logs the keys it gets and the keys Windows thinks are held, in C:\keys-<a|b>.txt. Hold Command (and C), go from a to b,
 * let go there and type: Ctrl or Alt must not stay held. */
#include <windows.h>
#include <stdio.h>
static FILE *f; static WNDPROC old;
static void l(const char *s){ fprintf(f,"%s\n",s); fflush(f); }
static LRESULT CALLBACK ep(HWND h,UINT m,WPARAM w,LPARAM p){ char b[99];
 if(m==WM_KEYDOWN||m==WM_KEYUP||m==WM_SYSKEYDOWN||m==WM_SYSKEYUP){ sprintf(b,"  %s %02x",m==WM_KEYDOWN?"down":m==WM_KEYUP?"up":m==WM_SYSKEYDOWN?"sysdown":"sysup",(int)w); l(b);} 
 if(m==WM_CHAR||m==WM_SYSCHAR||m==WM_IME_CHAR||m==WM_IME_COMPOSITION||m==WM_IME_STARTCOMPOSITION||m==WM_IME_ENDCOMPOSITION){sprintf(b,"  msg %x %x %x",m,(int)w,(int)p&0xffff);l(b);} if(m==WM_COPY){l("COPY");return 0;} if(m==WM_PASTE){l("PASTE");return 0;} if(m==WM_CUT){l("CUT");return 0;} if(m==WM_UNDO||m==EM_UNDO) l("UNDO"); return CallWindowProcW(old,h,m,w,p);}
static LRESULT CALLBACK wp(HWND h,UINT m,WPARAM w,LPARAM p){ 
 if(m==WM_ENTERMENULOOP) l("MENU OPENED"); if(m==WM_EXITMENULOOP) l("menu closed"); if(m==WM_TIMER){ char b[300]; GetWindowTextA((HWND)GetWindowLongPtrA(h,GWLP_USERDATA),b,300); static char last[300]; static int ks=-1; int n=(GetAsyncKeyState(VK_CONTROL)<0)|(GetAsyncKeyState(VK_MENU)<0)*2|(GetAsyncKeyState(0x43)<0)*4; if(n!=ks){ks=n; fprintf(f,"HELD%s%s%s\n",n&1?" ctrl":"",n&2?" alt":"",n&4?" C":""); fflush(f);} if(strcmp(b,last)){strcpy(last,b); fprintf(f,"TEXT |%s|\n",b); fflush(f);} }
 if(m==WM_SETFOCUS&&GetWindowLongPtrA(h,GWLP_USERDATA)) SetFocus((HWND)GetWindowLongPtrA(h,GWLP_USERDATA)); if(m==WM_DESTROY) PostQuitMessage(0); return DefWindowProcW(h,m,w,p);}
int main(int c,char**v){ char fn[40]; sprintf(fn,"C:\\keys-%s.txt",v[1]); f=fopen(fn,"a"); WCHAR ti[20]; wsprintfW(ti,L"%hs keys",v[1]); WNDCLASSW k={0}; k.lpfnWndProc=wp; k.lpszClassName=L"k"; RegisterClassW(&k); HMENU m=CreateMenu(),s=CreatePopupMenu(); AppendMenuW(s,0,1,L"&x"); AppendMenuW(m,MF_POPUP,(UINT_PTR)s,L"&File");
 int full=0; HWND h=CreateWindowExW(0,L"k",ti,(full?WS_POPUP:WS_OVERLAPPEDWINDOW)|WS_VISIBLE,full?0:100,full?0:100,full?GetSystemMetrics(0):500,full?GetSystemMetrics(1):300,0,full?0:m,0,0);
 HWND e=CreateWindowExW(0,L"EDIT",L"abc ",WS_CHILD|WS_VISIBLE,0,0,400,100,h,0,0,0); SetWindowLongPtrA(h,GWLP_USERDATA,(LONG_PTR)e); old=(WNDPROC)SetWindowLongPtrW(e,GWLP_WNDPROC,(LONG_PTR)ep); SetForegroundWindow(h); SetFocus(e); SetTimer(h,1,100,0);
 MSG g; while(GetMessageW(&g,0,0,0)>0){TranslateMessage(&g);DispatchMessageW(&g);} return 0;}
