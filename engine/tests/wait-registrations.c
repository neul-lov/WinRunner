/* regleak.exe <seconds> [n]: waits on several events of which only the last is ever set, at a random moment right around the start
 * of the wait. A wait that gives up early must not stay registered in the server. At the end one of the never set events is set:
 * the server wakes every registration it still has for it, one system call each, so the time of the next hand-off counts them. */
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
static HANDLE h[64],go,X[2],back;static volatile LONG stop,ready,done_;static int n=8;static double fr;
static double now(void){LARGE_INTEGER a;QueryPerformanceCounter(&a);return a.QuadPart/fr;}
static DWORD WINAPI setter(void*p){unsigned r=1;LONG seen=0;while(!stop){while(ready==seen&&!stop)YieldProcessor();seen=ready;r=r*1103515245+12345;{int i,k=(r>>16)%4000;for(i=0;i<k;i++)YieldProcessor();}SetEvent(h[n-1]);}return 0;}
static DWORD WINAPI other(void*p){for(;;){WaitForMultipleObjects(2,X,FALSE,INFINITE);SetEvent(back);}return 0;}
int main(int c,char**v){int i,s=c>1?atoi(v[1]):10;long k=0;double t0,t;LARGE_INTEGER f;QueryPerformanceFrequency(&f);fr=f.QuadPart;if(c>2)n=atoi(v[2]);
 for(i=0;i<n;i++)h[i]=CreateEventA(0,0,0,0);X[0]=CreateEventA(0,0,0,0);X[1]=CreateEventA(0,0,0,0);back=CreateEventA(0,0,0,0);
 CreateThread(0,0,setter,0,0,0);CreateThread(0,0,other,0,0,0);Sleep(200);
 for(i=0;i<3;i++){t=now();SetEvent(X[0]);WaitForSingleObject(back,INFINITE);t=now()-t;}
 printf("hand-off before %.3f ms\n",t*1e3);t0=now();
 while(now()-t0<s){ready++;if(WaitForMultipleObjects(n,h,FALSE,5000)!=n-1){printf("WRONG: wait failed or timed out\n");return 2;}k++;}
 stop=1;ready++;Sleep(300);printf("%ld waits\n",k);fflush(stdout);
 CreateThread(0,0,other,0,0,0);Sleep(100);
 { DWORD r; t=now(); { HANDLE w[2]={h[0],back}; /* someone waits so that the server is asked */
   ready=ready; } }
 { extern DWORD WINAPI w8(void*); CreateThread(0,0,w8,0,0,0);Sleep(200);t=now();SetEvent(h[0]);SetEvent(X[0]);WaitForSingleObject(back,INFINITE);t=now()-t;printf("hand-off right after setting a never set event %.3f ms\n",t*1e3);}
 fflush(stdout);if(c>3)Sleep(atoi(v[3])*1000);return 0;}
DWORD WINAPI w8(void*p){WaitForMultipleObjects(2,h,FALSE,INFINITE);return 0;}
