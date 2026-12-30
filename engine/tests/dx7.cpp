// dx7.exe [n]: DirectDraw 7 + Direct3D 7 (wined3d on OpenGL): makes the device n times, draws a coloured triangle and a blit, reads the pixels back
#define INITGUID
#include <windows.h>
#include <stdio.h>
#include <ddraw.h>
#include <d3d.h>
#define C(x) do{HRESULT h_=(x);if(FAILED(h_)){bad++;printf("BAD %s: %08lx\n",#x,(long)h_);}}while(0)
static int bad;
int main(int c,char**v){int n=c>1?atoi(v[1]):5;for(int k=0;k<n;k++){HWND w=CreateWindowW(L"static",L"dx7",WS_OVERLAPPEDWINDOW|WS_VISIBLE,50,50,640,480,0,0,0,0);
 IDirectDraw7*d;IDirectDrawSurface7*p,*b;IDirect3D7*g;IDirect3DDevice7*x;C(DirectDrawCreateEx(0,(void**)&d,IID_IDirectDraw7,0));C(d->SetCooperativeLevel(w,DDSCL_NORMAL));
 DDSURFACEDESC2 s={};s.dwSize=sizeof s;s.dwFlags=DDSD_CAPS;s.ddsCaps.dwCaps=DDSCAPS_PRIMARYSURFACE;C(d->CreateSurface(&s,&p,0));s.dwFlags=DDSD_CAPS|DDSD_WIDTH|DDSD_HEIGHT;s.dwWidth=320;s.dwHeight=240;s.ddsCaps.dwCaps=DDSCAPS_OFFSCREENPLAIN|DDSCAPS_3DDEVICE|DDSCAPS_VIDEOMEMORY;C(d->CreateSurface(&s,&b,0));
 C(d->QueryInterface(IID_IDirect3D7,(void**)&g));C(g->CreateDevice(IID_IDirect3DHALDevice,b,&x));if(bad)return 1;D3DVIEWPORT7 vp={0,0,320,240,0,1};C(x->SetViewport(&vp));C(x->Clear(0,0,D3DCLEAR_TARGET,0x000000ff,1,0));
 C(x->SetRenderState(D3DRENDERSTATE_LIGHTING,FALSE));C(x->SetRenderState(D3DRENDERSTATE_ZENABLE,FALSE));C(x->SetRenderState(D3DRENDERSTATE_CULLMODE,D3DCULL_NONE));
 struct{float x,y,z,w;DWORD c;}t[3]={{160,10,.5f,1,0xffff0000},{310,230,.5f,1,0xffff0000},{10,230,.5f,1,0xffff0000}};C(x->BeginScene());C(x->DrawPrimitive(D3DPT_TRIANGLELIST,D3DFVF_XYZRHW|D3DFVF_DIFFUSE,t,3,0));C(x->EndScene());
 HDC h;C(b->GetDC(&h));COLORREF in=GetPixel(h,160,150),out=GetPixel(h,5,5);b->ReleaseDC(h);if(in!=0xff||out!=0xff0000){bad++;printf("BAD pixels %06lx %06lx\n",in,out);}
 RECT r;GetClientRect(w,&r);MapWindowPoints(w,0,(POINT*)&r,2);C(p->Blt(&r,b,0,DDBLT_WAIT,0));x->Release();g->Release();b->Release();p->Release();d->Release();DestroyWindow(w);}
 printf("dx7 %d times, %d BAD\n",n,bad);return bad;}
