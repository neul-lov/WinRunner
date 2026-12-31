/* tpl.exe: thread pool. How long other work waits while a flood of one work object keeps all threads busy, how many threads a flood of
 * long callbacks makes, and what that costs a thread outside the pool (a game's main thread). Also callbacks that wait for each other. */
#include <windows.h>
#include <tlhelp32.h>
#include <stdio.h>
static double fr;static double now(void){LARGE_INTEGER a;QueryPerformanceCounter(&a);return a.QuadPart*1e3/fr;}
static volatile LONG run,peak,done,arrived,need,abortf;static int cpu;static double len;static HANDLE ev;static volatile double got;
static double perms;static volatile double sink;static double work(double k){volatile double z=0;long j,e=(long)k;for(j=0;j<e;j++)z+=j;return z;}
static void burn(double ms){sink=work(ms*perms);} /* a fixed amount of work, not of time */
static void CALLBACK flood(PTP_CALLBACK_INSTANCE i,void*p,PTP_WORK w){LONG r;if(abortf){InterlockedIncrement(&done);return;}r=InterlockedIncrement(&run);{LONG q;while(r>(q=peak)&&InterlockedCompareExchange(&peak,r,q)!=q);}if(cpu)burn(len);else Sleep((DWORD)len);InterlockedDecrement(&run);InterlockedIncrement(&done);}
static void CALLBACK x(PTP_CALLBACK_INSTANCE i,void*p){got=now();}
static void CALLBACK mutual(PTP_CALLBACK_INSTANCE i,void*p,PTP_WORK w){if(InterlockedIncrement(&arrived)==need)SetEvent(ev);if(WaitForSingleObject(ev,8000))puts("  STUCK");InterlockedIncrement(&done);}
static int threads(void){THREADENTRY32 t={sizeof t};int n=0;HANDLE h=CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD,0);if(Thread32First(h,&t))do n+=t.th32OwnerProcessID==GetCurrentProcessId();while(Thread32Next(h,&t));CloseHandle(h);return n;}
static void CALLBACK one(PTP_CALLBACK_INSTANCE i,void*p){flood(i,p,0);}
/* work that keeps coming, a bit more than the processors can do, while a main thread draws */
static void drip(int c,double l,int each,int n){double a,f,worst=0,sum=0,next;int i=0,k=0;PTP_WORK w=CreateThreadpoolWork(flood,0,0);run=peak=done=abortf=0;cpu=c;len=l;a=next=now();while(done<n&&now()-a<30000){while(i<n&&now()>=next){if(each)TrySubmitThreadpoolCallback(one,0,0);else SubmitThreadpoolWork(w);i++;next+=.4;}{f=now();sink=work(.3*perms);f=now()-f;if(f>worst)worst=f;sum+=f;k++;}}a=now()-a;
 printf("%d %s %s callbacks of %g ms, one every 0.4 ms: %.0f ms, at once %ld, threads %d; main thread's 0.3 ms: average %.2f, worst %.1f ms\n",n,each?"separate":"same",c?"busy":"waiting",l,a,peak,threads(),sum/k,worst);fflush(stdout);CloseThreadpoolWork(w);Sleep(6500);}
static int cmp(const void*a,const void*b){double d=*(double*)a-*(double*)b;return d<0?-1:d>0;}
static void other(int c,double l,int n){double v[60],a;int i;PTP_WORK w;run=peak=done=abortf=0;cpu=c;len=l;w=CreateThreadpoolWork(flood,0,0);for(i=0;i<n;i++)SubmitThreadpoolWork(w);Sleep(5);
 for(i=0;i<60;i++){a=now();got=0;TrySubmitThreadpoolCallback(x,0,0);while(!got)Sleep(0);v[i]=got-a;Sleep(3);}
 abortf=1;while(done<n)Sleep(1);qsort(v,60,8,cmp);printf("other work during %s callbacks of %g ms: median %.2f, 90%% %.2f, worst %.2f ms (at once %ld, threads %d)\n",c?"busy":"waiting",l,v[30],v[54],v[59],peak,threads());fflush(stdout);CloseThreadpoolWork(w);Sleep(200);}
static void many(double l,int n){double a,f,worst=0,base;int i,k=0;PTP_WORK w;run=peak=done=abortf=0;cpu=1;len=l;w=CreateThreadpoolWork(flood,0,0);
 a=now();for(i=0;i<50;i++){volatile double z=0;int j;for(j=0;j<2000000;j++)z+=j;}base=(now()-a)/50;
 a=now();for(i=0;i<n;i++)SubmitThreadpoolWork(w);while(done<n&&now()-a<20000){volatile double z=0;int j;f=now();for(j=0;j<2000000;j++)z+=j;f=now()-f;if(f>worst)worst=f;k++;Sleep(1);}
 a=now()-a;printf("%d busy callbacks of %g ms: %.0f ms, at once %ld; a main thread's frame of %.1f ms alone: average %.1f, worst %.1f ms\n",n,l,a,peak,base,a/k-1,worst);fflush(stdout);CloseThreadpoolWork(w);Sleep(300);}
static void wait_each(int n){double a=now();int i;PTP_WORK w=CreateThreadpoolWork(mutual,0,0);ev=CreateEventA(0,1,0,0);arrived=done=0;need=n;for(i=0;i<n;i++)SubmitThreadpoolWork(w);while(done<n)Sleep(1);printf("%d callbacks that need each other: %.1f ms\n",n,now()-a);fflush(stdout);Sleep(200);}
int main(int c,char**v){LARGE_INTEGER f;SYSTEM_INFO s;QueryPerformanceFrequency(&f);fr=f.QuadPart;GetSystemInfo(&s);{double a=now();work(6e7);a=now()-a;perms=6e7/a;}printf("%lu processors\n",s.dwNumberOfProcessors);
 if(c>1&&*v[1]=='d'){drip(1,5,0,2000);drip(1,5,1,2000);drip(0,5,0,2000);drip(0,5,1,2000);return 0;}
 if(c>1){many(20,1000);Sleep(6500);many(200,150);Sleep(6500);many(1000,60);return 0;} /* threads left from the test before end after 5 s */
 wait_each(8);wait_each(20);wait_each(40);other(0,50,400);other(1,50,400);other(1,5,2000);return 0;}
