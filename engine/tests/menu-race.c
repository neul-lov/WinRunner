/* menurace.exe <seconds>: asks for item rectangles of a menu bar while another thread destroys and replaces the menu */
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
static HWND w;static volatile HMENU cur;static volatile LONG stop;static volatile LONG n,ok;
static DWORD WINAPI ask(void*p){while(!stop){RECT r;POINT q={150,150};HMENU m=cur;if(GetMenuItemRect(w,m,0,&r))InterlockedIncrement(&ok);MenuItemFromPoint(w,m,q);InterlockedIncrement(&n);}return 0;}
int main(int c,char**v){int s=c>1?atoi(v[1]):10,i,k=0;DWORD t=GetTickCount();w=CreateWindowA("static","menurace",WS_OVERLAPPEDWINDOW,100,100,400,300,0,0,0,0);
 cur=CreateMenu();for(i=0;i<3;i++)CreateThread(0,0,ask,0,0,0);
 while(GetTickCount()-t<s*1000){HMENU o=cur,m=CreateMenu();MSG g;AppendMenuA(m,0,1,"one");AppendMenuA(m,0,2,"two");SetMenu(w,m);cur=m;DestroyMenu(o);while(PeekMessageA(&g,0,0,0,1))DispatchMessageA(&g);k++;}
 stop=1;Sleep(200);printf("ok: %d menus, %ld questions, %ld answered\n",k,n,ok);return 0;}
