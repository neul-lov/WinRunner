// tim.c <threads> <us> <s> <mode 0=relative one shot, 1=periodic 1ms>: accuracy of waitable timers
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
static double now(void){LARGE_INTEGER a;QueryPerformanceCounter(&a);return a.QuadPart/10.;}
static float *r;static volatile LONG n;static int us,mode,early;
static int cmp(const void*a,const void*b){float x=*(float*)a-*(float*)b;return x>0?1:x<0?-1:0;}
static DWORD WINAPI w(void*p){HANDLE t=CreateWaitableTimerExA(0,0,2,TIMER_ALL_ACCESS);LARGE_INTEGER d;d.QuadPart=-10LL*us;if(!t)t=CreateWaitableTimerA(0,0,0);double b=now();if(mode)SetWaitableTimer(t,&d,us/1000,0,0,0);for(;;){double a=mode?b:now();if(!mode)SetWaitableTimer(t,&d,0,0,0,0);WaitForSingleObject(t,INFINITE);b=now();float x=b-a-us;if(x<-1&&!mode)early++;LONG i=InterlockedIncrement(&n);if(i<2000000)r[i]=x;}}
int main(int c,char**v){int k=atoi(v[1]);us=atoi(v[2]);mode=c>4?atoi(v[4]):0;r=malloc(8000000);for(int i=0;i<k;i++)CreateThread(0,0,w,0,0,0);Sleep(atoi(v[3])*1000);int N=n;float*q=malloc(N*4);memcpy(q,r+1,(N-1)*4);qsort(q,N-1,4,cmp);printf("%d thr %d us: %d waits, late median %.0f p90 %.0f p99 %.0f us, early %d",k,us,N,q[N/2],q[N*9/10],q[N*99/100],early);fflush(stdout);ExitProcess(0);}
