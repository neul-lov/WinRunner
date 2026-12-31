/* npt.exe: opens small files in notepad.exe, saves them unchanged and compares; also the encoding it chose (window text is read back) */
#include <windows.h>
#include <stdio.h>
static HWND found;static DWORD want;
static BOOL CALLBACK en(HWND h,LPARAM l){DWORD p;char c[64];GetWindowThreadProcessId(h,&p);GetClassNameA(h,c,64);if(p==want&&!stricmp(c,"Notepad")){found=h;return FALSE;}return TRUE;}
static HWND edit;static BOOL CALLBACK ec(HWND h,LPARAM l){char c[64];GetClassNameA(h,c,64);if(!stricmp(c,"Edit")||strstr(c,"RICHEDIT")||strstr(c,"RichEdit")){edit=h;return FALSE;}return TRUE;}
struct t{const char*name;const char*b;int n;const WCHAR*w;}T[]={
#define S(name,b,w) {name,b,sizeof(b)-1,w}
S("cp949 100won","100\xbf\xf8",L"100\xc6d0"),S("cp949 3,000won","3,000\xbf\xf8",L"3,000\xc6d0"),S("cp949 hello ga","hello \xb0\xa1",L"hello \xac00"),
S("cp949 one letter","\xb0\xa1",L"\xac00"),S("cp949 with newline","100\xbf\xf8\r\n",L"100\xc6d0\r\n"),S("cp949 words","\xb0\xa1\xb3\xaa abc \xb4\xd9",L"\xac00\xb098 abc \xb2e4"),
S("utf8 100won","100\xec\x9b\x90",L"100\xc6d0"),S("utf8 one letter","\xea\xb0\x80",L"\xac00"),S("utf8 with newline","a\xea\xb0\x80\r\n",L"a\xac00\r\n"),
S("utf8 emoji","x\xf0\x9f\x98\x80",L"x\xd83d\xde00"),S("utf8 bom","\xef\xbb\xbf\xea\xb0\x80",L"\xac00"),S("ascii","abc",L"abc"),S("empty","",L"")};
int main(void){int i,bad=0;printf("ansi code page %u\n",GetACP());
 for(i=0;i<sizeof T/sizeof*T;i++){char fn[64],cmd[128];HANDLE f;DWORD k;STARTUPINFOA si={sizeof si};PROCESS_INFORMATION pi;WCHAR w[256]={0};BYTE b[256];int j;
  sprintf(fn,"C:\\np%d.txt",i);f=CreateFileA(fn,GENERIC_WRITE,0,0,CREATE_ALWAYS,0,0);WriteFile(f,T[i].b,T[i].n,&k,0);CloseHandle(f);
  sprintf(cmd,"notepad.exe %s",fn);if(!CreateProcessA(0,cmd,0,0,0,0,0,0,&si,&pi)){puts("no notepad");return 1;}
  found=edit=0;want=pi.dwProcessId;for(j=0;j<600&&!found;j++){Sleep(100);EnumWindows(en,0);}WaitForInputIdle(pi.hProcess,20000);Sleep(300);
  if(found)EnumChildWindows(found,ec,0);if(!edit){printf("no window for %s\n",T[i].name);bad++;TerminateProcess(pi.hProcess,0);continue;}
  SendMessageW(edit,WM_GETTEXT,256,(LPARAM)w);SendMessageW(edit,EM_SETMODIFY,1,0);SendMessageW(found,WM_COMMAND,0x102,0);Sleep(200);
  f=CreateFileA(fn,GENERIC_READ,FILE_SHARE_READ|FILE_SHARE_WRITE,0,OPEN_EXISTING,0,0);k=0;ReadFile(f,b,256,&k,0);CloseHandle(f);
  {int tx=!wcscmp(w,T[i].w),by=k==T[i].n&&!memcmp(b,T[i].b,k);if(!tx||!by)bad++;printf("%-20s text %s, file after saving %s",T[i].name,tx?"ok":"WRONG",by?"same":"CHANGED:");if(!by)for(j=0;j<k&&j<20;j++)printf(" %02x",b[j]);puts("");fflush(stdout);}
  TerminateProcess(pi.hProcess,0);WaitForSingleObject(pi.hProcess,5000);DeleteFileA(fn);}
 printf("%d wrong\n",bad);return bad!=0;}
