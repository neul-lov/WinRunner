/* wait-signal.exe: a signal must not get lost when a wait for the same object was cancelled or changed just before.
   gcc -O2 -o wait-signal.exe wait-signal.c */
#define _WIN32_WINNT 0x0600
#include <windows.h>
#include <stdio.h>
static HANDLE done;
static void CALLBACK cb(void*p,BOOLEAN t){ReleaseSemaphore(done,1,0);}
static void CALLBACK tcb(PTP_CALLBACK_INSTANCE i,void*p,PTP_WAIT w,TP_WAIT_RESULT r){ReleaseSemaphore(done,1,0);}
static DWORD next_handle(void){HANDLE h=CreateEventA(0,0,0,0);CloseHandle(h);return (DWORD)(DWORD_PTR)h;}
int main(void)
{
    const char *names[]={"event","semaphore"}; int k,m,i,bad=0; DWORD h0,h1;
    done=CreateSemaphoreA(0,0,99,0);
    for(k=0;k<2;k++) for(m=0;m<2;m++)
    {
        HANDLE o=k?CreateSemaphoreA(0,0,99,0):CreateEventA(0,0,0,0),other=CreateEventA(0,0,0,0),w; int lost=0; TP_WAIT*tw=CreateThreadpoolWait(tcb,0,0);
        h0=next_handle();
        for(i=0;i<3000&&lost<5;i++)
        {
            if(m) { SetThreadpoolWait(tw,o,0); if(i&1)SwitchToThread(); SetThreadpoolWait(tw,other,0); SetThreadpoolWait(tw,o,0); }
            else { RegisterWaitForSingleObject(&w,o,cb,0,INFINITE,WT_EXECUTEONLYONCE); if(i&1)SwitchToThread(); UnregisterWait(w); RegisterWaitForSingleObject(&w,o,cb,0,INFINITE,WT_EXECUTEONLYONCE); }
            if(k)ReleaseSemaphore(o,1,0);else SetEvent(o);
            if(WaitForSingleObject(done,500)){lost++; if(k)ReleaseSemaphore(o,1,0);else SetEvent(o); WaitForSingleObject(done,2000);}
            if(!m)UnregisterWaitEx(w,INVALID_HANDLE_VALUE);
        }
        Sleep(50); h1=next_handle();
        printf("%-9s %s: %d lost of %d, next handle %lu -> %lu\n",names[k],m?"changed  ":"cancelled",lost,i,h0,h1); fflush(stdout); bad+=lost;
    }
    printf(bad?"FAILED\n":"OK\n"); return bad!=0;
}
