/* rs.exe <threads> <file> : open the same video from several threads at once */
#define COBJMACROS
#include <windows.h>
#include <mfapi.h>
#include <mfidl.h>
#include <stdio.h>
static volatile LONG done; static WCHAR url[260]; static HANDLE go;
static DWORD WINAPI r(void*p){IMFSourceResolver*q;IUnknown*u=0;MF_OBJECT_TYPE t;HRESULT h;CoInitializeEx(0,0);MFCreateSourceResolver(&q);WaitForSingleObject(go,INFINITE);h=IMFSourceResolver_CreateObjectFromURL(q,url,MF_RESOLUTION_MEDIASOURCE,0,&t,&u);if(h)printf("hr %lx\n",h);else{IMFMediaSource*m;IUnknown_QueryInterface(u,&IID_IMFMediaSource,(void**)&m);IMFMediaSource_Shutdown(m);IMFMediaSource_Release(m);IUnknown_Release(u);}InterlockedIncrement(&done);return 0;}
int main(int c,char**v){int n=atoi(v[1]),i;DWORD t;MultiByteToWideChar(0,0,v[2],-1,url,260);MFStartup(MF_VERSION,0);go=CreateEventA(0,1,0,0);for(i=0;i<n;i++)CreateThread(0,0,r,0,0,0);Sleep(500);t=GetTickCount();SetEvent(go);while(done<n&&GetTickCount()-t<15000)Sleep(5);
if(done<n)printf("HANG: %ld of %d opened after 15 s\n",done,n);else printf("ok %d opened in %lu ms\n",n,GetTickCount()-t);fflush(stdout);TerminateProcess(GetCurrentProcess(),done<n);}
