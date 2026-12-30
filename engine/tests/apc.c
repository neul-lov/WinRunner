#include <windows.h>
#include <stdio.h>
static int n; static void CALLBACK A(ULONG_PTR p){n++;}
static DWORD WINAPI S(void*h){Sleep(150);SetEvent(h);return 0;}
static HANDLE th; static DWORD WINAPI Q(void*h){Sleep(150);QueueUserAPC(A,th,0);return 0;}
#define C(x,want) do{DWORD r=(x);printf("%s %-60s %lx n=%d\n",r==(want)?"OK ":"BAD",#x,r,n);}while(0)
int main(void){HANDLE m=CreateMutexW(0,0,0),e=CreateEventW(0,1,1,0),u=CreateEventW(0,1,0,0),s=CreateSemaphoreW(0,1,9,0),h[2]={u,e},g[2]={m,e};
DuplicateHandle(GetCurrentProcess(),GetCurrentThread(),GetCurrentProcess(),&th,0,0,DUPLICATE_SAME_ACCESS);DWORD t[]={0,100,INFINITE};
for(int i=0;i<3;i++){QueueUserAPC(A,th,0);C(WaitForSingleObjectEx(m,t[i],TRUE),0);C(WaitForSingleObjectEx(e,t[i],TRUE),0);C(WaitForMultipleObjectsEx(2,h,FALSE,t[i],TRUE),1);C(WaitForMultipleObjectsEx(2,g,TRUE,t[i],TRUE),0);C(WaitForSingleObjectEx(u,t[i],TRUE),0xc0);}
C(WaitForSingleObjectEx(s,0,TRUE),0);C(WaitForSingleObjectEx(u,0,TRUE),WAIT_TIMEOUT);C(SleepEx(0,TRUE),0);QueueUserAPC(A,th,0);C(SleepEx(0,TRUE),0xc0);C(SleepEx(50,TRUE),0);
CreateThread(0,0,Q,0,0,0);C(WaitForSingleObjectEx(u,3000,TRUE),0xc0);CreateThread(0,0,S,u,0,0);C(WaitForSingleObjectEx(u,3000,TRUE),0);CreateThread(0,0,Q,0,0,0);C(SleepEx(INFINITE,TRUE),0xc0);return 0;}
