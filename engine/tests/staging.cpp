// stg.exe: 읽고 쓰는 용도(STAGING) 버퍼와 텍스처 사이의 복사, 깊이 버퍼 읽기, 샘플러를 묶지 않은 그리기 준비를 검사한다
#include <windows.h>
#include <d3d11.h>
#include <d3d10_1.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <initializer_list>
#define CK(x) do{HRESULT h_=(x);if(FAILED(h_)){printf("FAIL %s %08lx line %d\n",#x,h_,__LINE__);bad++;}}while(0)
static int bad;static ID3D11Device*d;static ID3D11DeviceContext*x;
static ID3D11Texture2D*tex(DXGI_FORMAT f,int w,int h,bool st,const void*data=0,UINT pitch=0,UINT bind=D3D11_BIND_SHADER_RESOURCE){D3D11_TEXTURE2D_DESC t={(UINT)w,(UINT)h,1,1,f,{1,0},st?D3D11_USAGE_STAGING:D3D11_USAGE_DEFAULT,st?0u:bind,st?(D3D11_CPU_ACCESS_READ|D3D11_CPU_ACCESS_WRITE):0u,0};D3D11_SUBRESOURCE_DATA s={data,pitch,0};ID3D11Texture2D*o=0;CK(d->CreateTexture2D(&t,data?&s:0,&o));return o;}
// rows줄, 줄마다 len바이트가 want와 같은지
static void chk(const char*n,ID3D11Resource*r,const unsigned char*want,int len,int rows,int wp,int x0=0,int y0=0){D3D11_MAPPED_SUBRESOURCE m;HRESULT h=x->Map(r,0,D3D11_MAP_READ,0,&m);if(FAILED(h)){printf("BAD  %s map %08lx\n",n,h);bad++;return;}int e=0;for(int i=0;i<rows;i++)for(int k=0;k<len;k++)e+=((unsigned char*)m.pData)[(i+y0)*m.RowPitch+x0+k]!=want[i*wp+k];x->Unmap(r,0);printf("%s %s (%d wrong)\n",e?"BAD ":"ok  ",n,e);bad+=!!e;}
static void put(ID3D11Resource*r,const unsigned char*s,int len,int rows){D3D11_MAPPED_SUBRESOURCE m;CK(x->Map(r,0,D3D11_MAP_WRITE,0,&m));for(int i=0;i<rows;i++)memcpy((char*)m.pData+i*m.RowPitch,s+i*len,len);x->Unmap(r,0);}
int main(){setvbuf(stdout,0,_IONBF,0);CK(D3D11CreateDevice(0,D3D_DRIVER_TYPE_HARDWARE,0,0,0,0,D3D11_SDK_VERSION,&d,0,&x));
 unsigned char p[4096];for(int i=0;i<4096;i++)p[i]=i*7+(i>>8);
 D3D11_BUFFER_DESC bd={256,D3D11_USAGE_STAGING,0,D3D11_CPU_ACCESS_READ|D3D11_CPU_ACCESS_WRITE};ID3D11Buffer*b;CK(d->CreateBuffer(&bd,0,&b));
 put(b,p,256,1);x->UpdateSubresource(b,0,0,p+500,0,0);chk("staging buffer keeps its data",b,p,256,1,256);
 // BC3 32x32 = 8 blocks of 16 bytes = 128 bytes a row, RGBA32 8x8 has the same bytes
 const DXGI_FORMAT BC=DXGI_FORMAT_BC3_UNORM,U=DXGI_FORMAT_R32G32B32A32_UINT;
 auto sb=tex(BC,32,32,true),sb2=tex(BC,32,32,true),su=tex(U,8,8,true);auto tb=tex(BC,32,32,false),tu=tex(U,8,8,false);
 put(sb,p,128,8);x->UpdateSubresource(sb,0,0,p+500,128,0);chk("staging BC3",sb,p,128,8,128);
 x->CopyResource(sb2,sb);chk("staging BC3 to staging BC3",sb2,p,128,8,128);
 {D3D11_BOX q={8,4,0,24,12,1};x->CopySubresourceRegion(sb2,0,4,16,0,sb,0,&q);chk("part of staging BC3",sb2,p+128+32,64,2,128,16,4);}
 x->CopyResource(tb,sb);x->CopyResource(sb2,tb);chk("BC3 round trip",sb2,p,128,8,128);
 {D3D11_BOX q={8,4,0,24,12,1};x->CopySubresourceRegion(sb2,0,4,16,0,tb,0,&q);chk("part of BC3 to staging",sb2,p+128+32,64,2,128,16,4);}
 x->CopySubresourceRegion(su,0,0,0,0,tb,0,0);chk("BC3 to staging RGBA32",su,p,128,8,128);
 put(su,p+1024,128,8);chk("staging RGBA32",su,p+1024,128,8,128);
 x->CopySubresourceRegion(tb,0,0,0,0,su,0,0);x->CopyResource(sb2,tb);chk("staging RGBA32 to BC3",sb2,p+1024,128,8,128);
 x->CopySubresourceRegion(tu,0,0,0,0,sb,0,0);x->CopyResource(su,tu);chk("staging BC3 to RGBA32",su,p,128,8,128);
 x->UpdateSubresource(tu,0,0,p+2048,128,0);x->CopySubresourceRegion(sb2,0,0,0,0,tu,0,0);chk("RGBA32 to staging BC3",sb2,p+2048,128,8,128);
 x->CopySubresourceRegion(su,0,0,0,0,sb,0,0);chk("staging BC3 to staging RGBA32",su,p,128,8,128);
 for(auto f:{DXGI_FORMAT_D24_UNORM_S8_UINT,DXGI_FORMAT_D32_FLOAT_S8X24_UINT}){auto t=tex(f,8,8,false,0,0,D3D11_BIND_DEPTH_STENCIL);auto s=tex(f,8,8,true);if(!s)continue;ID3D11DepthStencilView*v;CK(d->CreateDepthStencilView(t,0,&v));x->ClearDepthStencilView(v,3,0.5f,0x5a);x->CopyResource(s,t);D3D11_MAPPED_SUBRESOURCE m={};CK(x->Map(s,0,D3D11_MAP_READ,0,&m));if(m.pData){unsigned*q=(unsigned*)((char*)m.pData+3*m.RowPitch);bool ok=f==DXGI_FORMAT_D24_UNORM_S8_UINT?((q[2]>>24)==0x5a&&abs((int)(q[2]&0xffffff)-0x800000)<2):(q[4]==0x3f000000&&(q[5]&255)==0x5a);printf("%s depth format %d %08x %08x\n",ok?"ok  ":"BAD ",f,q[f==DXGI_FORMAT_D24_UNORM_S8_UINT?2:4],q[5]);bad+=!ok;}x->Unmap(s,0);}
 ID3D10Device1*t=0;{auto fn=(decltype(&D3D10CreateDevice1))GetProcAddress(LoadLibraryA("d3d10_1.dll"),"D3D10CreateDevice1");CK(fn(0,D3D10_DRIVER_TYPE_HARDWARE,0,0,D3D10_FEATURE_LEVEL_10_0,D3D10_1_SDK_VERSION,&t));}if(t){D3D10_TEXTURE2D_DESC z={64,64,1,1,DXGI_FORMAT_R8G8B8A8_UNORM,{1,0},D3D10_USAGE_DEFAULT,D3D10_BIND_RENDER_TARGET};ID3D10Texture2D*r;CK(t->CreateTexture2D(&z,0,&r));ID3D10RenderTargetView*v;CK(t->CreateRenderTargetView(r,0,&v));ULONG n=v->Release();printf("%s D3D10 render target view released, %lu left\n",n?"BAD ":"ok  ",n);bad+=!!n;}
 printf("%s, %d bad\n",bad?"FAILED":"PASSED",bad);fflush(stdout);TerminateProcess(GetCurrentProcess(),bad);}
