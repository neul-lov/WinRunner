/* ms.exe <test> <seconds> : checks of waiting on several objects. No window, no sound. */
#include <windows.h>
#include <winternl.h>
#include <stdio.h>
#include <stdlib.h>
typedef LONG (WINAPI *QM)(HANDLE,int,void*,ULONG,ULONG*);
static QM qmut, qev; static volatile LONG stop, ca, cb, cs, phase;
static HANDLE A, C, M, E; static double fr;
static double now(void){LARGE_INTEGER a;QueryPerformanceCounter(&a);return a.QuadPart/fr;}
static int st(HANDLE h){struct{int type,state;}i={0};qev(h,0,&i,sizeof i,NULL);return i.state;}
static DWORD WINAPI wall(void*p){HANDLE h[64];int i;h[0]=A;for(i=1;i<63;i++)h[i]=CreateEventA(0,1,1,0);h[63]=C;while(!stop)if(WaitForMultipleObjects(64,h,TRUE,INFINITE)==0)InterlockedIncrement(&ca);return 0;}
static DWORD WINAPI wone(void*p){while(!stop)if(WaitForSingleObject(A,INFINITE)==0)InterlockedIncrement(&cb);return 0;}
static DWORD WINAPI steal(void*p){while(!stop)if(WaitForSingleObject((HANDLE)p,0)==0)InterlockedIncrement(&cs);return 0;}
static void t(LPTHREAD_START_ROUTINE f,void*p){CloseHandle(CreateThread(NULL,0,f,p,0,NULL));}
/* 1: an auto event that is set must always wake somebody who waits for it alone */
static int lost(int s){double t0=now();long n=0;A=CreateEventA(0,0,0,0);C=CreateEventA(0,0,0,0);
 t(wall,0);t(wall,0);t(wone,0);t(steal,C);Sleep(200);
 while(now()-t0<s){LONG was=ca+cb;double t1;SetEvent(C);SetEvent(A);n++;t1=now();
  while(ca+cb==was){ if(now()-t1>3){printf("LOST WAKEUP after %ld rounds: event is %s, yet the thread waiting for it sleeps (all %ld, one %ld)\n",n,st(A)?"set":"not set",ca,cb);fflush(stdout);ExitProcess(2);} if(now()-t1>.001)Sleep(0);} }
 printf("ok %ld rounds (all %ld, one %ld, stolen %ld)\n",n,ca,cb,cs);fflush(stdout);ExitProcess(0);}
/* 2: wait-all on a mutex whose owner died must return WAIT_ABANDONED */
static DWORD WINAPI die(void*p){WaitForSingleObject(M,INFINITE);return 0;}
static volatile DWORD res=0xdead;
static DWORD WINAPI ab(void*p){HANDLE h[2]={M,E};res=WaitForMultipleObjects(2,h,TRUE,1000);phase=1;return 0;}
static int aband(void){HANDLE th;double t1;FILETIME a,b,k,u;M=CreateMutexA(0,0,0);E=CreateEventA(0,1,1,0);th=CreateThread(0,0,die,0,0,0);WaitForSingleObject(th,INFINITE);Sleep(100);
 th=CreateThread(0,0,ab,0,0,0);t1=now();while(!phase&&now()-t1<5)Sleep(10);GetThreadTimes(th,&a,&b,&k,&u);
 if(!phase)printf("STUCK: wait-all on an abandoned mutex with a 1 s limit still runs after 5 s, thread CPU %.1f s\n",(k.dwLowDateTime+(double)u.dwLowDateTime)/1e7);
 else printf("%s: returned %#lx after %.2f s (expected 0x80)\n",(res&~1)==0x80?"ok":"WRONG",res,now()-t1);
 fflush(stdout);ExitProcess(!phase);}
/* 3: a failed wait-all must not take away a mutex we already own */
static DWORD WINAPI blink(void*p){while(!stop){SetEvent(E);YieldProcessor();ResetEvent(E);}return 0;}
static int own(int s){double t0=now();long n=0,got=0;M=CreateMutexA(0,1,0);E=CreateEventA(0,0,0,0);t(blink,0);t(steal,E);
 while(now()-t0<s){HANDLE h[2]={M,E};struct{LONG c;BYTE o,a;}i;DWORD r=WaitForMultipleObjects(2,h,TRUE,0);n++;if(r==0){got++;ReleaseMutex(M);}
  qmut(M,0,&i,sizeof i,NULL);if(!i.o){printf("MUTEX LOST after %ld waits (%ld succeeded): we never released it\n",n,got);fflush(stdout);ExitProcess(2);}}
 printf("ok %ld waits, %ld succeeded\n",n,got);fflush(stdout);ExitProcess(0);}
/* 4: cost of making an event while many exist */
static double cost(int k){double t0=now();int i;for(i=0;i<k;i++){HANDLE h=CreateEventA(0,0,0,0);SetEvent(h);CloseHandle(h);}return (now()-t0)*1e6/k;}
static int many(void){int i,n=0;static HANDLE h[60000];int step[]={0,1000,5000,20000,50000};for(i=0;i<5;i++){while(n<step[i]){h[n]=CreateEventA(0,0,0,0);SetEvent(h[n]);n++;}
  if(n){CloseHandle(h[0]);h[0]=CreateEventA(0,0,0,0);SetEvent(h[0]);}Sleep(50);printf("%6d alive: %.1f us per create+set+close",n,cost(2000));if(n){static HANDLE b[2000];int j;double t;CloseHandle(h[0]);Sleep(50);t=now();for(j=0;j<2000;j++)b[j]=CreateEventA(0,0,0,0);printf(", %.1f us per create when 2000 are made in a row",(now()-t)*1e6/2000);h[0]=b[0];for(j=1;j<2000;j++)CloseHandle(b[j]);Sleep(100);}puts("");fflush(stdout);}return 0;}
/* 5: child that exits (or is killed) with events still open; the parent times a create between rounds */
static int child(int n){int i;for(i=0;i<n;i++)SetEvent(CreateEventA(0,0,0,0));ExitProcess(0);}
static int leak(int rounds,int n){char self[300],c[400];int i;GetModuleFileNameA(0,self,300);cost(500);printf("start: %.1f us\n",cost(2000));
 for(i=1;i<=rounds;i++){STARTUPINFOA si={sizeof si};PROCESS_INFORMATION pi;sprintf(c,"\"%s\" 50 %d",self,n);if(!CreateProcessA(0,c,0,0,0,0,0,0,&si,&pi))return 1;WaitForSingleObject(pi.hProcess,INFINITE);CloseHandle(pi.hProcess);CloseHandle(pi.hThread);
  if(i%10==0){Sleep(200);printf("after %3d programs that ended with %d events each: %.1f us\n",i,n,cost(2000));fflush(stdout);}}return 0;}
/* 6: hand-offs through WaitForMultipleObjects(any), some alertable, with suspends */
static HANDLE q[8][3];static volatile LONG64 hop[8];static DWORD WINAPI ring(void*p){int i=(int)(INT_PTR)p;while(!stop){DWORD r=WaitForMultipleObjectsEx(3,q[i],FALSE,(i&1)?INFINITE:10000,i&2);if(r<3){hop[i]++;SetEvent(q[(i+1)%8][hop[i]%3]);}}return 0;}
static VOID CALLBACK apc(ULONG_PTR x){}
static int hand(int s){int i,j;HANDLE th[8];LONG64 last=0,x;double t0=now(),t1=t0;for(i=0;i<8;i++)for(j=0;j<3;j++)q[i][j]=CreateEventA(0,0,0,0);
 for(i=0;i<8;i++)th[i]=CreateThread(0,0,ring,(void*)(INT_PTR)i,0,0);for(i=0;i<3;i++)SetEvent(q[i*2][0]);
 while(now()-t0<s){i=rand()%8;if(rand()&1){SuspendThread(th[i]);ResumeThread(th[i]);}else QueueUserAPC(apc,th[i],0);if(rand()%50==0)Sleep(1);
  for(x=0,j=0;j<8;j++)x+=hop[j];if(x!=last){last=x;t1=now();}else if(now()-t1>5){printf("STALLED after %lld hand-offs\n",x);for(i=0;i<8;i++)printf(" %d%d%d",st(q[i][0]),st(q[i][1]),st(q[i][2]));puts("");fflush(stdout);ExitProcess(2);}}
 printf("ok %lld hand-offs\n",last);fflush(stdout);ExitProcess(0);}
int main(int c,char**v){int k=atoi(v[1]),s=c>2?atoi(v[2]):10;LARGE_INTEGER f;HMODULE n=GetModuleHandleA("ntdll");QueryPerformanceFrequency(&f);fr=f.QuadPart;qmut=(QM)GetProcAddress(n,"NtQueryMutant");qev=(QM)GetProcAddress(n,"NtQueryEvent");
 if(k==1)lost(s);if(k==2)aband();if(k==3)own(s);if(k==4)return many();if(k==5)return leak(s,atoi(v[3]));if(k==50)child(s);if(k==6)hand(s);return 1;}
