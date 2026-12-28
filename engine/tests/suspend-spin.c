#include <winsock2.h>
#include <windows.h>
#include <stdio.h>
/* rep.exe <seconds> [pairs] : A thread makes system calls while another suspends it and reads its registers. Reports a stuck thread. */
typedef LONG (WINAPI *QPC)(LARGE_INTEGER*,LARGE_INTEGER*);
static QPC qpc; static volatile LONG64 n[16]; static volatile LONG stop,rest;static volatile LONG64 pk;static volatile LONG bad;
static DWORD WINAPI work(void*p){int i=(int)(INT_PTR)p;LARGE_INTEGER a,b;char h0[256]={0},h[256];volatile double d0=1.5+i,d1=2.25;gethostname(h0,256);LONGLONG last=0;double x=d0;
 while(!stop){ if(i&1){memset(h,0,256);if(gethostname(h,256)||strcmp(h,h0))bad++;} else {if(qpc(&a,&b)||a.QuadPart<last||b.QuadPart!=10000000)bad++;last=a.QuadPart;} x=x*d1/2.25; if(x!=d0)bad++; n[i]++;}return 0;}
static DWORD WINAPI poke(void*p){HANDLE t=p;CONTEXT*c=_aligned_malloc(sizeof*c,16);while(!stop){if(rest){Sleep(1);continue;}pk++;c->ContextFlags=CONTEXT_FULL;SuspendThread(t);GetThreadContext(t,c);ResumeThread(t);}return 0;}
int main(int c,char**v){int s=c>1?atoi(v[1]):10,k=c>2?atoi(v[2]):2;qpc=(QPC)GetProcAddress(GetModuleHandleA("ntdll.dll"),"NtQueryPerformanceCounter");HANDLE w[16];WSADATA wd;WSAStartup(0x202,&wd);
 for(int i=0;i<k;i++){w[i]=CreateThread(0,0,work,(void*)(INT_PTR)i,0,0);CreateThread(0,0,poke,w[i],0,0);}
 LONG64 o[16]={0};int stuck=0;for(int i=0;i<s;i++){Sleep(1000);for(int j=0;j<k;j++){LONG64 x=n[j];if(x==o[j]){rest=1;Sleep(1000);rest=0;if(n[j]!=x){o[j]=n[j];continue;}printf("%ds: thread %d STUCK at %lld\n",i+1,j,x);stuck=1;for(int q=0;q<3;q++){static CONTEXT k __attribute__((aligned(16)));k.ContextFlags=CONTEXT_FULL;SuspendThread(w[j]);GetThreadContext(w[j],&k);ResumeThread(w[j]);
#ifdef _WIN64
printf("  rip %llx rsp %llx rax %llx rcx %llx rdi %llx rsi %llx r13 %llx\n",k.Rip,k.Rsp,k.Rax,k.Rcx,k.Rdi,k.Rsi,k.R13);
#endif
}fflush(stdout);}o[j]=x;}if(stuck)break;}
 for(int j=0;j<k;j++)printf("thread %d calls %lld\n",j,n[j]);printf("pokes %lld wrong results %ld (odd threads: unix calls)\n",pk,bad);printf("%s\n",stuck?"RESULT stuck":"RESULT ok");fflush(stdout);
 if(stuck&&c>3)Sleep(atoi(v[3])*1000);
 TerminateProcess(GetCurrentProcess(),stuck);}
