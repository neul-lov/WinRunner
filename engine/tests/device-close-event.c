/* dl.exe <mode> <seconds>: create a device, ask for a completion event, drop the device at once. mode 0: no event, 1: Flush1 event, 2: same but wait for the event first */
#define COBJMACROS
#include <windows.h>
#include <d3d11_4.h>
#include <stdio.h>
static volatile LONG n,stage;static int mode;
static DWORD WINAPI r(void*p){for(;;){ID3D11Device*d=0;ID3D11DeviceContext*c=0;ID3D11DeviceContext3*c3=0;HANDLE e=CreateEventA(0,0,0,0);stage=1;HRESULT h=D3D11CreateDevice(0,D3D_DRIVER_TYPE_HARDWARE,0,0,0,0,D3D11_SDK_VERSION,&d,0,&c);if(h){printf("create %lx\n",h);ExitProcess(3);}
if(mode){stage=2;h=ID3D11DeviceContext_QueryInterface(c,&IID_ID3D11DeviceContext3,(void**)&c3);if(h){printf("ctx3 %lx\n",h);ExitProcess(3);}ID3D11DeviceContext3_Flush1(c3,D3D11_CONTEXT_TYPE_ALL,e);if(mode==2)WaitForSingleObject(e,5000);ID3D11DeviceContext3_Release(c3);}
stage=3;ID3D11DeviceContext_Release(c);ID3D11Device_Release(d);if(mode==2)CloseHandle(e);n++;}}
int main(int c,char**v){mode=atoi(v[1]);int s=atoi(v[2]),i,still=0;LONG p=-1;CreateThread(0,0,r,0,0,0);for(i=0;i<s;i++){Sleep(1000);if(n==p){if(++still==8){printf("mode %d STUCK after %ld devices, stage %ld\n",mode,n,stage);fflush(stdout);TerminateProcess(GetCurrentProcess(),1);}}else still=0;p=n;}printf("mode %d ok: %ld devices\n",mode,n);fflush(stdout);TerminateProcess(GetCurrentProcess(),0);}
