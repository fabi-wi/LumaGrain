// Included by the CPU renderer and compiled as a Metal library at runtime.
// The small shared ABI lives in Sources/Engine.h. Keep the field order identical.
#ifdef __METAL_VERSION__
#include <metal_stdlib>
using namespace metal;
typedef uint U;
typedef float3 RGB;
typedef float4 Pixel;
typedef ushort4 Print;
struct LGSettings {
    uint width, rows, yOffset, stock, seed, negative;
    float exposure, warmth, contrast, saturation, scatter, grain, pitch, fade, vignette, height;
};
#define V(a,b,c) float3(a,b,c)
#define COLOR(v) float3(v)
#define COUNT(x) popcount(x)
#define OUT(a,b,c) ushort4(a,b,c,65535)
#else
#include <simd/simd.h>
#include <cmath>
#include "Engine.h"
typedef uint32_t U;
typedef simd_float3 RGB;
typedef simd_float4 Pixel;
typedef simd_ushort4 Print;
#define V(a,b,c) simd_make_float3(a,b,c)
#define COLOR(v) ((RGB)(v))
#define COUNT(x) __builtin_popcount(x)
#define OUT(a,b,c) simd_make_ushort4(a,b,c,65535)
using std::sqrt;
using std::floor;
using std::abs;
using std::fmin;
using std::fmax;
#endif

static inline float sat(float x) { return fmin(1.f, fmax(0.f,x)); }
static inline float luma(RGB t) { return t.x*.2126f+t.y*.7152f+t.z*.0722f; }
static inline U mixBits(U v) {
    v ^= v >> 16; v *= 0x7feb352du;
    v ^= v >> 15; v *= 0x846ca68bu;
    return v ^ (v >> 16);
}
// Each bit represents one independent development trial. Comparing five
// bit planes in parallel gives 32 Bernoulli samples per cell and layer.
static inline U trials(U seed, U n) {
    if(n>=32u) return 0xffffffffu;
    U mask=0;
    for (U k=0; k<5; ++k) {
        U plane = mixBits(seed + k * 0x9e3779b9u);
        mask = ((n>>k)&1u) ? (mask | plane) : (mask & plane);
    }
    return mask;
}
static inline U cellSeed(U x, U y, U layer, U seed) {
    return mixBits(0xa341316cu*x ^ 0xc8013ea4u*y ^ 0xad90777du*layer ^ seed);
}
static inline float residual(U x, U y, U layer, U n, U seed) {
    return (float(COUNT(trials(cellSeed(x,y,layer,seed),n))) - float(n)) * (1.f/32.f);
}
static inline U quantize(float p) { return U(sat(p)*32.f+0.5f); }
static inline float field(float x, float y, U layer, float p, U seed) {
    U i=U(x), j=U(y), n=quantize(p);
    float a=x-float(i), b=y-float(j);
    float top=residual(i,j,layer,n,seed)*(1-a)+residual(i+1,j,layer,n,seed)*a;
    float bottom=residual(i,j+1,layer,n,seed)*(1-a)+residual(i+1,j+1,layer,n,seed)*a;
    return top*(1-b)+bottom*b;
}
// The layer response has a toe and a finite shoulder. Positive light
// creates more latent image sites, and thus more dye in the negative.
static inline float response(float light) {
    float s=sqrt(fmax(0.f,light));
    return s/(s+.62f);
}
static inline RGB expose(Pixel inputColor, float scattered, U x, U y, LGSettings s) {
    float u=2.f*(float(x)+.5f)/float(s.width)-1.f;
    float v=2.f*(float(y)+.5f)/s.height-1.f;
    float d=(u*u+v*v)*.5f;
    float ev=s.exposure*(1.f-.82f*s.vignette*d*d);
    RGB light=V(inputColor.x,inputColor.y,inputColor.z);
    RGB back=s.stock==0 ? V(1.f,.112f,.025f) : V(.022f,.29f,1.f);
    if(s.stock==2) back=COLOR(.54f);
    light=(light + back*(scattered*s.scatter))*ev;
    light *= V(1.f+.36f*s.warmth,1.f,1.f-.33f*s.warmth);
    if(s.stock==0) light *= V(1.09f,1.f,.91f);
    if(s.stock==1) light *= V(.91f,1.f,1.13f);
    if(s.stock==2) light=COLOR(light.x*.306f+light.y*.61f+light.z*.084f);
    return V(response(light.x),response(light.y),response(light.z));
}
static inline float scan(float density) {
    return 1.42f*density/(1.5f-.90f*density);
}
static inline Print develop(Pixel inputColor, float scattered, U x, U y, LGSettings s) {
    RGB p=expose(inputColor,scattered,x,y,s);
    if(s.grain>0.f) {
        float u=float(x)/s.pitch, v=float(y)/s.pitch;
        float a=field(u,v,0,p.x,s.seed);
        float b=s.stock==2?a:field(u,v,1,p.y,s.seed);
        float c=s.stock==2?a:field(u,v,2,p.z,s.seed);
        RGB noise=V(a,b,c);
        // Part of the dye-cloud fluctuation is shared through the scan.
        p += (noise*.38f+COLOR((a+b+c)*(.62f/3.f))) * s.grain;
    }
    RGB t=V(scan(sat(p.x)),scan(sat(p.y)),scan(sat(p.z)));
    t=(t-COLOR(.40f))*s.contrast+COLOR(.40f);
    float luminance=luma(t);
    t=COLOR(luminance)+(t-COLOR(luminance))*s.saturation;
    if(s.stock==0) t+=V(.004f,.015f,.034f)*sat(1.f-luminance*2.f);
    if(s.stock==1) t+=V(.017f,.004f,.029f)*sat(1.f-luminance*2.f);
    t=t*(1.f-.60f*s.fade)+COLOR(.42f*s.fade);
    if(s.negative) {
        RGB base=s.stock==2 ? COLOR(1.f) : V(1.f,.68f,.43f);
        t=base/(COLOR(1.f)+p*4.2f);
    }
    return OUT(sat(t.x)*65535.f+.5f,sat(t.y)*65535.f+.5f,sat(t.z)*65535.f+.5f);
}
#ifdef __METAL_VERSION__
kernel void film(device const Pixel *src [[buffer(0)]],
                 device const float *glow [[buffer(1)]],
                 device Print *dst [[buffer(2)]],
                 constant LGSettings &s [[buffer(3)]],
                 uint2 loc [[thread_position_in_grid]]) {
    if (loc.x>=s.width || loc.y>=s.rows) return;
    uint i=loc.y*s.width+loc.x;
    dst[i]=develop(src[i],glow[i],loc.x,loc.y+s.yOffset,s);
}
#endif
