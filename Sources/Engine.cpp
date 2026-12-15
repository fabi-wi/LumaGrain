#include "../Resources/Emulsion.h"
#include <dispatch/dispatch.h>
#include <cstring>
static_assert(sizeof(LGSettings)==64, "Unexpected settings alignment");

static void rows(void *data, size_t y);
struct RenderJob { const float *input, *halo; uint16_t *output; LGSettings settings; };
static void rows(void *data, size_t y) {
    auto &job=*static_cast<RenderJob *>(data);
    auto s=job.settings;
    for (U x=0;x<s.width;x++) {
        size_t i=y*s.width+x;
        Pixel pix;
        std::memcpy(&pix,job.input+i*4,sizeof(Pixel));
        Print result=develop(pix,job.halo[i],x,U(y)+s.yOffset,s);
        std::memcpy(job.output+i*4,&result,sizeof(Print));
    }
}
void lgRender(const float *pixels, const float *halo, uint16_t *result, LGSettings s) {
    RenderJob job={pixels,halo,result,s};
    dispatch_apply_f(s.rows,DISPATCH_APPLY_AUTO,&job,rows);
}
LGSample lgInspect(const float *pixel, float halo, uint32_t x, uint32_t y, LGSettings s) {
    Pixel pix;
    std::memcpy(&pix,pixel,sizeof(Pixel));
    auto p=expose(pix,halo,x,y,s);
    U i=U(float(x)/s.pitch),j=U(float(y)/s.pitch);
    U r=trials(cellSeed(i,j,0,s.seed),quantize(p.x));
    U g=trials(cellSeed(i,j,1,s.seed),quantize(p.y));
    U b=trials(cellSeed(i,j,2,s.seed),quantize(p.z));
    return {p.x,p.y,p.z,r,s.stock==2?r:g,s.stock==2?r:b};
}

#include <algorithm>
#include <vector>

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
    diffuse(broad.data(),tmp.data(),w,h,radius*4.5f);
    for(int i=0;i<w*h;i++) light[i]=std::max(0.f,.69f*light[i]+.31f*broad[i]);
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
