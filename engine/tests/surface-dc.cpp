#include <windows.h>
#include <d3d11.h>
#include <dxgi1_2.h>
#include <stdio.h>
#define P(c) printf("%s %08lx\n",#c,(long)(hr=(c)))
int main(){HRESULT hr;ID3D11Device*d;ID3D11DeviceContext*x;P(D3D11CreateDevice(0,D3D_DRIVER_TYPE_HARDWARE,0,D3D11_CREATE_DEVICE_BGRA_SUPPORT,0,0,7,&d,0,&x));
D3D11_TEXTURE2D_DESC t={64,48,1,1,DXGI_FORMAT_B8G8R8A8_UNORM,{1,0},D3D11_USAGE_DEFAULT,D3D11_BIND_RENDER_TARGET,0,D3D11_RESOURCE_MISC_GDI_COMPATIBLE};ID3D11Texture2D*a;P(d->CreateTexture2D(&t,0,&a));
ID3D11RenderTargetView*v;P(d->CreateRenderTargetView(a,0,&v));float col[4]={1,0,0,.5};x->ClearRenderTargetView(v,col);
IDXGISurface1*s;P(a->QueryInterface(IID_PPV_ARGS(&s)));HDC dc=0,d2;P(s->GetDC(FALSE,&dc));printf("pixel %06lx (want 0000ff)\n",GetPixel(dc,5,5));P(s->GetDC(FALSE,&d2));RECT r={10,10,20,20};FillRect(dc,&r,(HBRUSH)GetStockObject(WHITE_BRUSH));P(s->ReleaseDC(0));P(s->ReleaseDC(0));
P(s->GetDC(FALSE,&dc));printf("pixel %06lx %06lx (want ffffff 0000ff)\n",GetPixel(dc,15,15),GetPixel(dc,25,15));RECT all={0,0,64,48};FillRect(dc,&all,(HBRUSH)GetStockObject(BLACK_BRUSH));RECT e={0,0,0,0};P(s->ReleaseDC(&e));RECT part={0,0,8,8};
P(s->GetDC(FALSE,&dc));printf("pixel %06lx (want 0000ff)\n",GetPixel(dc,5,5));FillRect(dc,&all,(HBRUSH)GetStockObject(BLACK_BRUSH));P(s->ReleaseDC(&part));P(s->GetDC(FALSE,&dc));printf("pixel %06lx %06lx (want 000000 0000ff)\n",GetPixel(dc,5,5),GetPixel(dc,30,30));s->ReleaseDC(&e);
s->Release();
t.Format=DXGI_FORMAT_R16G16B16A16_FLOAT;t.MiscFlags=0;P(d->CreateTexture2D(&t,0,&a));a->QueryInterface(IID_PPV_ARGS(&s));P(s->GetDC(FALSE,&dc));return 0;}
