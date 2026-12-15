// Common CPU / Metal equations. Distances in the emulsion are in micrometres.
// The plain-data settings layout is shared with Sources/Engine.h.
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
    uint samples;
    float time, diffusion, scanEV;
};
#define V(a,b,c) float3(a,b,c)
#define COLOR(v) float3(v)
#define OUT(a,b,c) ushort4(a,b,c,65535)
#define FIELD device const Pixel *
#define PACK(v) float4(v,0.f)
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
#define OUT(a,b,c) simd_make_ushort4(a,b,c,65535)
#define FIELD const Pixel *
#define PACK(v) simd_make_float4(v,0.f)
using std::fmin;
using std::fmax;
using std::sqrt;
using std::exp;
using std::exp2;
using std::log2;
#endif

static inline float sat(float x) { return fmin(1.f,fmax(0.f,x)); }
static inline float luminance(RGB p) { return p.x*.2126f+p.y*.7152f+p.z*.0722f; }
static inline RGB unpackRGB(Pixel a) { return V(a.x,a.y,a.z); }
static inline U mixBits(U v) {
    v ^= v >> 16; v *= 0x7feb352du;
    v ^= v >> 15; v *= 0x846ca68bu;
    return v ^ (v >> 16);
}
static inline U cellSeed(U x,U y,U l,U seed) {
    return mixBits(0xa341316cu*x ^ 0xc8013ea4u*y ^ 0xad90777du*l ^ seed);
}
static inline float unitFloat(U v) { return float(v>>8)*(1.f/16777216.f); }

// A diffuse return from the base traverses the red layer first for Ember.
// Cobalt reverses the preferential absorption of the back-reflected rays.
static inline RGB incident(Pixel source,float halo,U x,U y,LGSettings s) {
    float u=2.f*(float(x)+.5f)/float(s.width)-1.f;
    float v=2.f*(float(y)+.5f)/s.height-1.f;
    float r=(u*u+v*v)*.5f;
    RGB direct=unpackRGB(source);
    RGB back=s.stock==0 ? V(1.f,.155f,.095f) : V(.085f,.23f,1.f);
    if(s.stock==2) back=COLOR(.6f);
    // Limit the backscatter contribution inside the source itself.
    float bounce=halo*s.scatter*1.40f/(1.f+4.f*fmax(0.f,luminance(direct)));
    RGB e=(direct+back*bounce)*(s.exposure*(1.f-.76f*s.vignette*r*r));
    e*=V(1.f+.40f*s.warmth,1.f,1.f-.36f*s.warmth);
    if(s.stock==2) return COLOR(.32f*e.x+.59f*e.y+.09f*e.z);
    // Spectral overlap between sensitized layers.
    RGB c=V(.90f*e.x+.085f*e.y+.015f*e.z,
            .05f*e.x+.91f*e.y+.04f*e.z,
            .025f*e.x+.085f*e.y+.89f*e.z);
    return s.stock==0 ? c*V(1.037f,.961f,1.006f) : c*V(.91f,.987f,1.11f);
}

// Three grain-speed populations. The latent image requires at least two
// arrivals in a Poisson exposure model. Development is finite in time.
static inline float activation(float dose,float time) {
    float d=fmin(32.f,fmax(0.f,dose));
    float latent=1.f-(1.f+d)*exp(-d);
    return latent*(1.f-exp(-time*(2.75f+.28f*d)));
}
struct Bath { float fast,medium,slow,mean; };
static inline Bath chemistry(float e,LGSettings s) {
    float push=1.f+.42f*(s.time-1.f);
    float energy=fmax(0.f,e)*push;
    Bath bath;
    bath.fast=activation(energy*56.f,s.time);
    bath.medium=activation(energy*8.3f,s.time);
    bath.slow=activation(energy*1.88f,s.time);
    bath.mean=.285f*bath.fast+.435f*bath.medium+.28f*bath.slow;
    return bath;
}
struct Site { float x,y,z,weight,threshold; U on; };
static inline Site crystal(Bath bath,U key,U j) {
    U h=mixBits(key+j*0x9e3779b9u);
    U m=mixBits(h^0xadc83b19u);
    float speed=float(m&1023u)*(1.f/1024.f);
    float z=float((m>>10)&1023u)*(1.f/1024.f);
    float u=float((m>>20)&63u)*(1.f/64.f);
    float v=float(m>>26)*(1.f/64.f);
    float p=speed<.285f ? bath.fast : (speed<.72f ? bath.medium : bath.slow);
    // Irradiance changes through the 3 µm layer. Give central sites more
    // weight under the scan spot and let crystal radius vary independently.
    p+=.32f*(z-.5f)*p*(1.f-p);
    float q=unitFloat(h);
    float weight=(.65f+.70f*float(h&255u)/255.f)*(1.16f-.94f*((u-.5f)*(u-.5f)+(v-.5f)*(v-.5f)));
    Site site={u,v,z,weight,q,U(q<p)};
    return site;
}
static inline float formDye(float energy,U key,LGSettings s) {
    Bath bath=chemistry(energy,s);
    if(s.grain<=0.f) return bath.mean;
    float amount=0.f,weight=0.f;
    for(U j=0;j<s.samples;++j) {
        Site a=crystal(bath,key,j);
        amount+=float(a.on)*a.weight;
        weight+=a.weight;
    }
    // A calibrated scan gain acts on the fluctuation of the developed
    // population. No independent output noise source is used.
    float deviation=amount/weight-bath.mean;
    return bath.mean+deviation*s.grain;
}
static inline Pixel emulsion(Pixel pixel,float halo,U x,U y,LGSettings s) {
    RGB light=incident(pixel,halo,x,y,s);
    float a=formDye(light.x,cellSeed(x,y,0,s.seed),s);
    float b=s.stock==2?a:formDye(light.y,cellSeed(x,y,1,s.seed),s);
    float c=s.stock==2?a:formDye(light.z,cellSeed(x,y,2,s.seed),s);
    RGB p=V(a,b,c);
    if(s.stock!=2) {
        RGB expected=V(chemistry(light.x,s).mean,chemistry(light.y,s).mean,chemistry(light.z,s).mean);
        RGB residual=p-expected;
        // Couple only the developed fluctuations across layers.
        p=expected+residual*.315f+COLOR((residual.x+residual.y+residual.z)*(.685f/3.f));
    }
    return PACK(p);
}
static inline RGB dyeCloud(FIELD grains,U x,U y,LGSettings s) {
    U w=s.width;
    U i=y*w+x, l=x>0?i-1:i, r=x+1<w?i+1:i;
    U a=y>0?w:0,b=y+1<s.rows?w:0;
    RGB mid=unpackRGB(grains[i]);
    RGB edges=unpackRGB(grains[l]+grains[r]+grains[i-a]+grains[i+b]);
    RGB diag=unpackRGB(grains[l-a]+grains[l+b]+grains[r-a]+grains[r+b]);
    float t=fmin(.28f,s.diffusion);
    RGB diffuse=mid*((1-2*t)*(1-2*t))+edges*(t*(1-2*t))+diag*(t*t);
    // Mild developer exhaustion at high local density.
    return diffuse*(COLOR(1.04f)-diffuse*.04f);
}
static inline RGB transmittance(RGB p,LGSettings s) {
    // CMY optical density. Cross-absorption and orange base are measured
    // in density units, then the scanner integrates transmitted light.
    RGB dyes=V(1.90f*p.x+.051f*p.y+.019f*p.z,
               .069f*p.x+1.87f*p.y+.031f*p.z,
               .031f*p.x+.063f*p.y+1.876f*p.z);
    RGB base=s.stock==2?COLOR(.09f):V(.12f,.37f,.61f);
    RGB d=base+dyes;
    return V(exp2(-3.321928f*d.x),exp2(-3.321928f*d.y),exp2(-3.321928f*d.z));
}
static inline float scanChannel(float t,float base,float gain) {
    // Base-normalized optical density and scanner flare.
    float density=(-log2(fmax(1e-7f,t+.00010f))*.301030f-base)/1.97f;
    float d=fmax(0.f,density);
    float q=d*gain/fmax(.01f,1.f+d*(gain-1.f));
    return q+.12f*q*(1.f-q);
}
static inline Print scanPrint(FIELD grains,U x,U y,LGSettings s) {
    RGB p=dyeCloud(grains,x,y,s);
    RGB neg=transmittance(p,s);
    RGB t;
    if(s.negative) {
        t=V(sqrt(neg.x),sqrt(neg.y),sqrt(neg.z));
    } else {
        RGB base=s.stock==2?COLOR(.09f):V(.12f,.37f,.61f);
        t=V(scanChannel(neg.x,base.x,s.scanEV),scanChannel(neg.y,base.y,s.scanEV),
            scanChannel(neg.z,base.z,s.scanEV));
        t=(t-COLOR(.43f))*s.contrast+COLOR(.43f);
        // Shape deep shadows without changing middle grey.
        float lower=sat(1.f-luminance(t)*4.35f);
        t-=COLOR(.064f*lower*lower);
        float lum=luminance(t);
        t=COLOR(lum)+(t-COLOR(lum))*s.saturation;
        if(s.stock!=2) {
            float toe=sat(1.f-lum*2.7f);
            float top=sat((lum-.70f)*3.2f);
            t+=V(.000f,.022f,.064f)*(toe*toe);
            t+=s.stock==0 ? V(.047f,-.014f,-.042f)*top : V(-.016f,.010f,.032f)*top;
        }
        t=t*(1.f-.65f*s.fade)+COLOR(.29f*s.fade);
    }
    return OUT(sat(t.x)*65535.f+.5f,sat(t.y)*65535.f+.5f,sat(t.z)*65535.f+.5f);
}
#ifdef __METAL_VERSION__
kernel void film(device const Pixel *src [[buffer(0)]],device const float *glow [[buffer(1)]],
                 device Pixel *dst [[buffer(2)]],constant LGSettings &s [[buffer(3)]],
                 uint2 pos [[thread_position_in_grid]]) {
    if(pos.x>=s.width || pos.y>=s.rows) return;
    uint i=pos.y*s.width+pos.x;
    dst[i]=emulsion(src[i],glow[i],pos.x,pos.y+s.yOffset,s);
}
kernel void scanFilm(device const Pixel *grains [[buffer(0)]],device Print *outPixels [[buffer(1)]],
                     constant LGSettings &s [[buffer(2)]],uint2 pos [[thread_position_in_grid]]) {
    if(pos.x>=s.width || pos.y>=s.rows) return;
    outPixels[pos.y*s.width+pos.x]=scanPrint(grains,pos.x,pos.y,s);
}
#endif
