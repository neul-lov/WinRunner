// 윈도우 쪽 클립보드 시험. cb get <파일> | text | image [keep초] | files <경로>... | paste
#include <windows.h>
#include <shlobj.h>
#include <stdio.h>
static FILE *o;
static void open_it(HWND w){ for(int i=0;i<100;i++){ if(OpenClipboard(w)) return; Sleep(50);} fprintf(o,"open failed\n"); exit(1);}
static void hex(const WCHAR*s){ for(;*s;s++) fprintf(o,"%04x ",*s); }
static HGLOBAL g(const void*p,size_t n){ HGLOBAL h=GlobalAlloc(GMEM_MOVEABLE,n); memcpy(GlobalLock(h),p,n); GlobalUnlock(h); return h; }
static void pump(int sec){ DWORD t=GetTickCount(); MSG m; while(GetTickCount()-t<sec*1000u){ while(PeekMessageW(&m,0,0,0,PM_REMOVE)) DispatchMessageW(&m); Sleep(10);} }
int wmain(int c, WCHAR**v){
  o=_wfopen(v[1],L"wb"); HWND w=CreateWindowW(L"static",L"cb",0,0,0,10,10,HWND_MESSAGE,0,0,0);
  if(!wcscmp(v[2],L"get")){
    LARGE_INTEGER a,b,f; QueryPerformanceFrequency(&f); QueryPerformanceCounter(&a);
    open_it(w); UINT id=0; while((id=EnumClipboardFormats(id))){ char n[99]=""; GetClipboardFormatNameA(id,n,99); fprintf(o,"format %u %s\n",id,n);}
    HANDLE h=GetClipboardData(CF_UNICODETEXT); if(h){ fprintf(o,"text "); hex(GlobalLock(h)); fprintf(o,"\n"); }
    h=GetClipboardData(CF_DIB); if(h){ BITMAPINFOHEADER*i=GlobalLock(h); fprintf(o,"dib %ld x %ld %d bits, %lu bytes\n",i->biWidth,i->biHeight,i->biBitCount,(unsigned long)GlobalSize(h)); }
    HBITMAP bm=GetClipboardData(CF_BITMAP); if(bm){ HDC d=CreateCompatibleDC(0); SelectObject(d,bm); fprintf(o,"pixel %06lx %06lx\n",GetPixel(d,1,1),GetPixel(d,1,30)); }
    HDROP d=GetClipboardData(CF_HDROP); if(d){ int n=DragQueryFileW(d,-1,0,0); fprintf(o,"files %d\n",n); for(int i=0;i<n;i++){ WCHAR p[999]; DragQueryFileW(d,i,p,999); char u[3000]; WideCharToMultiByte(CP_UTF8,0,p,-1,u,3000,0,0);
        FILE*x=_wfopen(p,L"rb"); char q[64]={0}; int r=x?fread(q,1,20,x):-1; fprintf(o,"  %s attr %lx read %d %s| ",u,GetFileAttributesW(p),r,q); hex(wcsrchr(p,'\\')); fprintf(o,"\n"); } }
    CloseClipboard(); QueryPerformanceCounter(&b); fprintf(o,"ms %.1f\n",(b.QuadPart-a.QuadPart)*1000.0/f.QuadPart);
  } else {
    open_it(w); EmptyClipboard();
    if(!wcscmp(v[2],L"text")){ WCHAR s[]=L"윈도우 한글 ABC 😀\r\n둘째 줄"; SetClipboardData(CF_UNICODETEXT,g(s,sizeof s)); }
    if(!wcscmp(v[2],L"image")){ HDC s=GetDC(0),d=CreateCompatibleDC(s); HBITMAP b=CreateCompatibleBitmap(s,60,40); SelectObject(d,b); RECT r={0,0,60,20}; HBRUSH x=CreateSolidBrush(RGB(255,0,0)); FillRect(d,&r,x); r.top=20;r.bottom=40; FillRect(d,&r,CreateSolidBrush(RGB(0,0,255))); DeleteDC(d); SetClipboardData(CF_BITMAP,b); }
    if(!wcscmp(v[2],L"files")){ WCHAR p[4000]={0}; int n=0; for(int i=3;i<c;i++){ wcscpy(p+n,v[i]); n+=wcslen(v[i])+1; } n++; char*m=calloc(1,sizeof(DROPFILES)+n*2); ((DROPFILES*)m)->pFiles=sizeof(DROPFILES); ((DROPFILES*)m)->fWide=1; memcpy(m+sizeof(DROPFILES),p,n*2); SetClipboardData(CF_HDROP,g(m,sizeof(DROPFILES)+n*2)); }
    CloseClipboard(); fprintf(o,"set\n"); fflush(o); pump(1);
  }
  fclose(o); return 0; }
