// D3D11 최솟값/최댓값 필터: 된다고 알리는지와, 0과 1인 두 점의 가운데를 읽은 값
#include <windows.h>
#include <d3d11_1.h>
#include <d3dcompiler.h>
#include <stdio.h>
int main(){ID3D11Device*d;ID3D11DeviceContext*c;D3D_FEATURE_LEVEL fl;HRESULT h=D3D11CreateDevice(0,D3D_DRIVER_TYPE_HARDWARE,0,0,0,0,7,&d,&fl,&c);if(h){printf("device %lx\n",h);return 1;}
D3D11_FEATURE_DATA_D3D11_OPTIONS1 o={};h=d->CheckFeatureSupport(D3D11_FEATURE_D3D11_OPTIONS1,&o,sizeof o);printf("level %x MinMaxFiltering %d\n",fl,o.MinMaxFiltering);
float px[2]={0,1};D3D11_TEXTURE2D_DESC t={2,1,1,1,DXGI_FORMAT_R32_FLOAT,{1,0},D3D11_USAGE_DEFAULT,D3D11_BIND_SHADER_RESOURCE};D3D11_SUBRESOURCE_DATA sd={px,8};ID3D11Texture2D*tx;d->CreateTexture2D(&t,&sd,&tx);ID3D11ShaderResourceView*v;d->CreateShaderResourceView(tx,0,&v);
D3D11_BUFFER_DESC b={16,D3D11_USAGE_DEFAULT,D3D11_BIND_UNORDERED_ACCESS,0,D3D11_RESOURCE_MISC_BUFFER_STRUCTURED,4};ID3D11Buffer*u,*r;d->CreateBuffer(&b,0,&u);ID3D11UnorderedAccessView*uv;d->CreateUnorderedAccessView(u,0,&uv);b.BindFlags=0;b.Usage=D3D11_USAGE_STAGING;b.CPUAccessFlags=D3D11_CPU_ACCESS_READ;d->CreateBuffer(&b,0,&r);
const char*s="Texture2D<float> t:register(t0);SamplerState s:register(s0);RWStructuredBuffer<float> o:register(u0);[numthreads(1,1,1)]void main(){o[0]=t.SampleLevel(s,float2(0.5,0.5),0);}";
ID3DBlob*bl=0,*er=0;h=D3DCompile(s,strlen(s),0,0,0,"main","cs_5_0",0,0,&bl,&er);if(h){printf("compile %lx %s\n",h,er?(char*)er->GetBufferPointer():"");return 1;}ID3D11ComputeShader*cs;d->CreateComputeShader(bl->GetBufferPointer(),bl->GetBufferSize(),0,&cs);
struct{const char*n;D3D11_FILTER f;}F[]={{"average",D3D11_FILTER_MIN_MAG_MIP_LINEAR},{"minimum",D3D11_FILTER_MINIMUM_MIN_MAG_MIP_LINEAR},{"maximum",D3D11_FILTER_MAXIMUM_MIN_MAG_MIP_LINEAR},{"point",D3D11_FILTER_MIN_MAG_MIP_POINT}};
for(auto&f:F){D3D11_SAMPLER_DESC q={};q.Filter=f.f;q.AddressU=q.AddressV=q.AddressW=D3D11_TEXTURE_ADDRESS_CLAMP;q.MaxAnisotropy=1;q.MaxLOD=1000;ID3D11SamplerState*ss=0;h=d->CreateSamplerState(&q,&ss);
c->CSSetShader(cs,0,0);c->CSSetSamplers(0,1,&ss);c->CSSetShaderResources(0,1,&v);c->CSSetUnorderedAccessViews(0,1,&uv,0);c->Dispatch(1,1,1);c->CopyResource(r,u);D3D11_MAPPED_SUBRESOURCE m;c->Map(r,0,D3D11_MAP_READ,0,&m);printf("%s hr %lx value %.3f\n",f.n,h,*(float*)m.pData);c->Unmap(r,0);}
return 0;}
