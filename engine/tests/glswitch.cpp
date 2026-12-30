// glswitch.exe [n]: one OpenGL context moves n times from a small helper window to a new window that another thread shows at that moment. Only the last of 20 frames is checked, because the first ones may come before macOS shows the window. Prints HANG when nothing moves for 8 s.
#include <windows.h>
#include <GL/gl.h>
#include <stdio.h>
static volatile int step;static volatile const char*at="";static int bad;
static DWORD WINAPI watch(void*){int o=-1;for(;;){Sleep(8000);if(o==step){printf("HANG at %s, window %d\n",(const char*)at,o);fflush(stdout);TerminateProcess(GetCurrentProcess(),9);}o=step;}}
static void pump(){MSG m;while(PeekMessageW(&m,0,0,0,PM_REMOVE))DispatchMessageW(&m);}
static DWORD WINAPI show(void*p){Sleep(step%8);ShowWindow((HWND)p,SW_SHOWNOACTIVATE);pump();return 0;}
static HWND win(int x){HWND w=CreateWindowW(L"gls",L"gl",WS_OVERLAPPEDWINDOW,x,40,400,300,0,0,0,0);HDC d=GetDC(w);PIXELFORMATDESCRIPTOR p={sizeof p,1,PFD_DRAW_TO_WINDOW|PFD_SUPPORT_OPENGL|PFD_DOUBLEBUFFER,0,32};p.cDepthBits=24;SetPixelFormat(d,ChoosePixelFormat(d,&p),&p);return w;}
static void draw(HDC d){glClearColor(0,1,0,1);glClear(GL_COLOR_BUFFER_BIT);unsigned char q[4]={};glReadPixels(20,20,1,1,GL_RGBA,GL_UNSIGNED_BYTE,q);if(q[1]!=255||q[0])bad++;SwapBuffers(d);}
static HGLRC r;
static DWORD WINAPI make(void*p){HDC d=GetDC((HWND)p);at="current";if(!wglMakeCurrent(d,r))bad++;int was=bad;draw(d);bad=was;wglMakeCurrent(0,0);ReleaseDC((HWND)p,d);return 0;}
int main(int c,char**v){int n=c>1?atoi(v[1]):100;WNDCLASSW k={};k.style=CS_OWNDC;k.lpfnWndProc=DefWindowProcW;k.lpszClassName=L"gls";RegisterClassW(&k);CreateThread(0,0,watch,0,0,0);
 HWND a=win(40);HDC da=GetDC(a);r=wglCreateContext(da);ShowWindow(a,SW_SHOWNOACTIVATE);pump();
 for(int i=0;i<n;i++){step=i;at="helper";if(!wglMakeCurrent(da,r))bad++;draw(da);wglMakeCurrent(0,0);pump();HWND w=win(460);HDC d=GetDC(w);at="show";HANDLE t=CreateThread(0,0,make,w,0,0);show(w);at="wait";while(MsgWaitForMultipleObjects(1,&t,0,INFINITE,QS_ALLINPUT))pump();CloseHandle(t);if(!wglMakeCurrent(d,r))bad++;at="draw";int was=bad;for(int j=0;j<20;j++){if(j==19)bad=was;draw(d);pump();Sleep(5);}at="destroy";wglMakeCurrent(0,0);DestroyWindow(w);pump();}
 printf("glswitch %d windows, %d BAD\n",n,bad);return bad;}
