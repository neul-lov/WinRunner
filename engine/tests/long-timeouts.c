/* waits with extremely long timeouts must not end at once */
#include <windows.h>
#include <winternl.h>
#include <stdio.h>
NTSTATUS NTAPI NtDelayExecution(BOOLEAN,LARGE_INTEGER*);NTSTATUS NTAPI NtWaitForMultipleObjects(ULONG,HANDLE*,ULONG,BOOLEAN,LARGE_INTEGER*);
static LONG64 T[]={(LONG64)0x8000000000000000,(LONG64)0x8000000000000001,-0x7fffffffffffffff+1000000,-0x4000000000000000,-0x0100000000000000};static HANDLE ev[2];static int k,kind;
static DWORD WINAPI th(void*p){LARGE_INTEGER t;t.QuadPart=T[k];if(kind==0)NtDelayExecution(0,&t);if(kind==1)NtWaitForSingleObject(ev[0],0,&t);if(kind==2)NtWaitForMultipleObjects(2,ev,1,0,&t);if(kind==3){HANDLE x=CreateWaitableTimerA(0,0,0);SetWaitableTimer(x,&t,0,0,0,0);WaitForSingleObject(x,INFINITE);}return 0;}
int main(){const char*n[]={"delay","wait","wait 2","timer"};int bad=0;ev[0]=CreateEventA(0,0,0,0);ev[1]=CreateEventA(0,0,0,0);for(kind=0;kind<4;kind++)for(k=0;k<5;k++){HANDLE h=CreateThread(0,0,th,0,0,0);if(!WaitForSingleObject(h,200)){bad++;printf("%s %llx ended at once\n",n[kind],T[k]);}else TerminateThread(h,0);Sleep(20);}printf("%d wrong\n",bad);return 0;}
