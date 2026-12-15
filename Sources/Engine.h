#pragma once
#include <stdint.h>
typedef struct {
    uint32_t width, rows, yOffset, stock, seed, negative;
    float exposure, warmth, contrast, saturation, scatter, grain, pitch, fade, vignette, height;
    uint32_t samples;
    float time, diffusion, scanEV;
} LGSettings;

typedef struct {
    float red, green, blue;
    uint32_t rMask, gMask, bMask;
    uint32_t redCount, greenCount, blueCount;
} LGSample;

typedef struct { float u,v,z,radius; uint32_t layer,active; } LGCrystal;
#ifdef __cplusplus
extern "C" {
#endif
void lgBlur(float *light, int width, int height, float radius);
void lgUpsample(const float *light, int w, int h, float *strip, int width, int height, int yOffset, int rows);
void lgRender(const float *pixels, const float *halo, uint16_t *result, LGSettings settings);
LGSample lgInspect(const float *pixel, float halo, uint32_t x, uint32_t y, LGSettings settings, LGCrystal *sites);
#ifdef __cplusplus
}
#endif
