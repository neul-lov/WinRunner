#define _WIN32_WINNT 0x0600
#include <windows.h>
#include <stdio.h>
static HANDLE s;static LARGE_INTEGER f;static LONG64 now(void){LARGE_INTEGER x;QueryPerformanceCounter(&x);return x.QuadPart*1000000/f.QuadPart;}static volatile LONG64 at;
static void CALLBACK cb(PTP_CALLBACK_INSTANCE i,void*p,PTP_TIMER t){at=now();ReleaseSemaphore(s,1,0);}
int main(){int i;QueryPerformanceFrequency(&f);s=CreateSemaphoreA(0,0,9,0);PTP_TIMER t=CreateThreadpoolTimer(cb,0,0);
 for(i=0;i<40;i++){LARGE_INTEGER w;FILETIME x;LONG64 a,b;DWORD r;int rel=i&1;if(rel)w.QuadPart=-2000000;else{GetSystemTimeAsFileTime(&x);w.LowPart=x.dwLowDateTime;w.HighPart=x.dwHighDateTime;w.QuadPart+=2000000;}x.dwLowDateTime=w.LowPart;x.dwHighDateTime=w.HighPart;at=0;a=now();SetThreadpoolTimer(t,&x,0,0);r=WaitForSingleObject(s,100);b=now();if(r==WAIT_TIMEOUT)WaitForSingleObject(s,1000);
 if(r||1)printf("%s wait100 -> %lu after %.1f ms, timer at %.1f ms\n",rel?"rel":"abs",r,(b-a)/1e3,(at-a)/1e3);}return 0;}
