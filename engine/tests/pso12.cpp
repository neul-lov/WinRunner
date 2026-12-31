// ps12.exe <씨앗> <개수> <스레드> [dxil]: DX12 파이프라인을 만드는 데 걸리는 시간. 같은 씨앗으로 다시 켜면 두 번째 실행의 시간을 볼 수 있다.
#include <windows.h>
#include <d3d12.h>
#include <d3dcompiler.h>
#include <dxcapi.h>
#include <stdio.h>
#include <vector>
#include <string>
#include <thread>
#include <atomic>
#include <algorithm>
#define CK(x) do{HRESULT h_=(x);if(FAILED(h_)){printf("FAIL %s %08lx line %d\n",#x,h_,__LINE__);return 1;}}while(0)
typedef std::vector<char> B;
static B comp(const std::string&s,bool ps,bool dxil){B r;if(!dxil){ID3DBlob*b=0,*e=0;HRESULT h=D3DCompile(s.data(),s.size(),0,0,0,"main",ps?"ps_5_1":"vs_5_1",0,0,&b,&e);if(FAILED(h)){printf("compile %08lx %s\n",h,e?(char*)e->GetBufferPointer():"");exit(1);}r.assign((char*)b->GetBufferPointer(),(char*)b->GetBufferPointer()+b->GetBufferSize());b->Release();return r;}
 static IDxcCompiler3*c;if(!c){auto f=(DxcCreateInstanceProc)GetProcAddress(LoadLibraryA("C:\\t\\hlsl\\dxcompiler.dll"),"DxcCreateInstance");if(!f||FAILED(f(CLSID_DxcCompiler,IID_PPV_ARGS(&c)))){printf("no dxc\n");exit(1);}}
 DxcBuffer b={s.data(),s.size(),65001};const wchar_t*a[]={L"-T",ps?L"ps_6_0":L"vs_6_0",L"-E",L"main"};IDxcResult*o;c->Compile(&b,a,4,0,IID_PPV_ARGS(&o));IDxcBlob*d=0;o->GetOutput(DXC_OUT_OBJECT,IID_PPV_ARGS(&d),0);if(!d||!d->GetBufferSize()){printf("dxc fail\n");exit(1);}r.assign((char*)d->GetBufferPointer(),(char*)d->GetBufferPointer()+d->GetBufferSize());d->Release();o->Release();return r;}
int main(int c,char**v){setvbuf(stdout,0,_IONBF,0);unsigned seed=c>1?atoi(v[1]):1;int n=c>2?atoi(v[2]):100,th=c>3?atoi(v[3]):1;bool dxil=c>4;
 ID3D12Device*d;CK(D3D12CreateDevice(0,D3D_FEATURE_LEVEL_11_0,IID_PPV_ARGS(&d)));
 D3D12_DESCRIPTOR_RANGE rg={D3D12_DESCRIPTOR_RANGE_TYPE_SRV,4,0,0,0};D3D12_ROOT_PARAMETER rp[2]={};rp[0].ParameterType=D3D12_ROOT_PARAMETER_TYPE_CBV;rp[1].ParameterType=D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE;rp[1].DescriptorTable={1,&rg};D3D12_STATIC_SAMPLER_DESC ss={};ss.Filter=D3D12_FILTER_MIN_MAG_MIP_LINEAR;ss.MaxLOD=99;
 D3D12_ROOT_SIGNATURE_DESC rd={2,rp,1,&ss,D3D12_ROOT_SIGNATURE_FLAG_NONE};ID3DBlob*b;CK(D3D12SerializeRootSignature(&rd,D3D_ROOT_SIGNATURE_VERSION_1,&b,0));ID3D12RootSignature*rs;CK(d->CreateRootSignature(0,b->GetBufferPointer(),b->GetBufferSize(),IID_PPV_ARGS(&rs)));
 B vs=comp("struct O{float4 p:SV_Position;float2 u:T;float3 n:N;};O main(uint i:SV_VertexID){O o;float2 q=float2((i&1)?1:0,(i&2)?1:0);o.u=q;o.n=q.xyx;o.p=float4(q*2-1,0.5,1);return o;}",false,dxil);
 std::vector<B>ps(n);for(int i=0;i<n;i++){char s[4000];unsigned k=seed*1000+i;snprintf(s,sizeof s,"Texture2D<float4> t0:register(t0),t1:register(t1),t2:register(t2),t3:register(t3);SamplerState S:register(s0);cbuffer C:register(b0){float4 L[16];float4x4 M;float4 K;};\n"
  "float4 main(float4 p:SV_Position,float2 u:T,float3 n0:N):SV_Target{float3 n=normalize(n0+t1.Sample(S,u*%u.5).xyz*2-1);float4 a=t0.Sample(S,u);float r=t2.Sample(S,u).x;float3 c=a.xyz*%u.25;[unroll]for(int i=0;i<8;i++){float3 l=L[i].xyz-p.xyz;float D=dot(l,l);l*=rsqrt(D);float nl=saturate(dot(n,l));float3 h=normalize(l+n);float g=pow(saturate(dot(n,h)),r*%u.0+1);if(D<L[i].w)c+=a.xyz*nl/(1+D)+g*L[i+8].xyz;}float s=0;[loop]for(int j=0;j<16;j++)s+=t3.SampleLevel(S,u+K.xy*j,0).x>K.z?1:0;c*=s/16;c=mul(M,float4(c,1)).xyz;return float4(pow(max(c,0),1/2.2)+%u*0.0001,a.w);}",k%97,k%31,k%53+2,k);ps[i]=comp(s,true,dxil);}
 LARGE_INTEGER f,t0,t1;QueryPerformanceFrequency(&f);std::vector<double>ms(n);std::atomic_int next=0,bad=0;QueryPerformanceCounter(&t0);std::vector<std::thread>T;
 for(int t=0;t<th;t++)T.emplace_back([&]{for(int i;(i=next++)<n;){D3D12_GRAPHICS_PIPELINE_STATE_DESC D={};D.pRootSignature=rs;D.VS={vs.data(),vs.size()};D.PS={ps[i].data(),ps[i].size()};D.SampleMask=~0u;D.RasterizerState.FillMode=D3D12_FILL_MODE_SOLID;D.RasterizerState.CullMode=D3D12_CULL_MODE_NONE;for(auto&x:D.BlendState.RenderTarget)x.RenderTargetWriteMask=15;D.PrimitiveTopologyType=D3D12_PRIMITIVE_TOPOLOGY_TYPE_TRIANGLE;D.NumRenderTargets=1;D.RTVFormats[0]=DXGI_FORMAT_R8G8B8A8_UNORM;D.SampleDesc.Count=1;LARGE_INTEGER a,b;QueryPerformanceCounter(&a);ID3D12PipelineState*p;if(FAILED(d->CreateGraphicsPipelineState(&D,IID_PPV_ARGS(&p))))bad++;QueryPerformanceCounter(&b);ms[i]=(b.QuadPart-a.QuadPart)*1e3/f.QuadPart;}});
 for(auto&t:T)t.join();QueryPerformanceCounter(&t1);std::sort(ms.begin(),ms.end());printf("%s %d pipelines %d threads: total %.0f ms, median %.2f, p95 %.2f, max %.2f ms, failed %d\n",dxil?"dxil":"dxbc",n,th,(t1.QuadPart-t0.QuadPart)*1e3/f.QuadPart,ms[n/2],ms[n*95/100],ms[n-1],bad.load());fflush(stdout);TerminateProcess(GetCurrentProcess(),0);}
