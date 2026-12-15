#include "../Resources/Emulsion.h"
#include <dispatch/dispatch.h>
#include <cstring>
#include <algorithm>
#include <vector>
static_assert(sizeof(LGSettings)==80, "Unexpected settings alignment");

struct RenderJob {
    const float *input, *halo;
    uint16_t *output;
    LGSettings settings;
    Pixel *grains;
};
static void exposeRow(void *data,size_t y) {
    auto &j=*static_cast<RenderJob *>(data);
    auto s=j.settings;
    for(U x=0;x<s.width;x++) {
        size_t i=y*s.width+x;
        Pixel pix;
        std::memcpy(&pix,j.input+i*4,sizeof(Pixel));
        j.grains[i]=emulsion(pix,j.halo[i],x,U(y)+s.yOffset,s);
    }
}
static void scanRow(void *data,size_t y) {
    auto &j=*static_cast<RenderJob *>(data);
    for(U x=0;x<j.settings.width;x++) {
        Print result=scanPrint(j.grains,x,U(y),j.settings);
        std::memcpy(j.output+(y*j.settings.width+x)*4,&result,sizeof(Print));
    }
}
void lgRender(const float *pixels,const float *halo,uint16_t *result,LGSettings s) {
    std::vector<Pixel> grains(s.rows*s.width);
    RenderJob job={pixels,halo,result,s,grains.data()};
    dispatch_apply_f(s.rows,DISPATCH_APPLY_AUTO,&job,exposeRow);
    dispatch_apply_f(s.rows,DISPATCH_APPLY_AUTO,&job,scanRow);
}
LGSample lgInspect(const float *pixel,float halo,uint32_t x,uint32_t y,LGSettings s,LGCrystal *sites) {
    Pixel pix;
    std::memcpy(&pix,pixel,sizeof(Pixel));
    auto p=incident(pix,halo,x,y,s);
    U counts[3]={},masks[3]={};
    for(U l=0;l<3;l++) {
        auto bath=chemistry(p[l],s);
        auto key=cellSeed(x,y,s.stock==2 ? 0 : l,s.seed);
        for(U j=0;j<s.samples;j++) {
            Site a=crystal(bath,key,j);
            counts[l]+=a.on;
            if(j<32) masks[l]|=(a.on<<j);
            sites[l*s.samples+j]={a.x,a.y,4.f*float(l)+3.f*a.z,sqrt(a.weight),l,a.on};
        }
    }
    return {p.x,p.y,p.z,masks[0],masks[1],masks[2],counts[0],counts[1],counts[2]};
}
namespace {
struct BlurPass { float *a,*b; int length,lines,radius; };
void boxTranspose(void *data, size_t line) {
    auto &args=*static_cast<BlurPass *>(data);
    const float *p=args.a+line*args.length;
    const int r=args.radius;
    const float weight=1.f/float(2*r+1);
    auto read=[&](int i) { return p[std::clamp(i,0,args.length-1)]; };
    float sum=0;
    for(int i=-r;i<=r;i++) sum+=read(i);
    for(int i=0;i<args.length;i++) {
        args.b[i*args.lines+line]=sum*weight;
        sum+=read(i+r+1)-read(i-r);
    }
}
void diffuse(float *plane,float *tmp,int w,int h,float sigma) {
    // Three separable box passes approximate a Gaussian in linear time.
    int r=std::max(1,int(std::round((std::sqrt(4.f*sigma*sigma+1)-1)*.5f)));
    BlurPass a={plane,tmp,w,h,r}, b={tmp,plane,h,w,r};
    for(int i=0;i<3;i++) {
        dispatch_apply_f(h,DISPATCH_APPLY_AUTO,&a,boxTranspose);
        dispatch_apply_f(w,DISPATCH_APPLY_AUTO,&b,boxTranspose);
    }
}
}
void lgBlur(float *light,int w,int h,float radius) {
    std::vector<float> broad(light,light+w*h),tmp(w*h);
    diffuse(light,tmp.data(),w,h,radius);
    diffuse(broad.data(),tmp.data(),w,h,radius*5.2f);
    for(int i=0;i<w*h;i++) light[i]=std::max(0.f,.46f*light[i]+.54f*broad[i]);
}
void lgUpsample(const float *light,int w,int h,float *strip,int width,int height,int yOffset,int rows) {
    for(int row=0;row<rows;row++) {
        float y=std::max(0.f,(float(row+yOffset)+.5f)*float(h)/float(height)-.5f);
        int j=int(y), k=std::min(j+1,h-1);
        float b=y-j;
        for(int col=0;col<width;col++) {
            float x=std::max(0.f,(float(col)+.5f)*float(w)/float(width)-.5f);
            int i=int(x), l=std::min(i+1,w-1);
            float a=x-i;
            strip[row*width+col]=(light[j*w+i]*(1-a)+light[j*w+l]*a)*(1-b)
                               +(light[k*w+i]*(1-a)+light[k*w+l]*a)*b;
        }
    }
}
