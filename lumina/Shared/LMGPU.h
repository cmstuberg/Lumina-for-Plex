/* LMGPU: what this Mac's graphics chip can do, found once at launch with a throwaway OpenGL
 * context (no window). It decides how video is drawn and how heavy a picture to ask for:
 *
 *   tier A  fragment programs (ARB_fragment_program) and big rectangle textures: the GPU turns the
 *           decoder's planar YUV into colour itself. GeForce FX / 6 / 7, Radeon 9500 and later.
 *   tier B  no fragment programs: the processor converts the picture to RGB (AltiVec, LMYUV) in small bands and the
 *           GPU gets ordinary RGBA textures. Radeon 7500-9200, GeForce 2 MX / 4.
 *   tier C  limited: small textures or very little video memory (Rage 128); pictures are kept small.
 *
 * "Software" is the Apple Software Renderer (no usable GPU, or no display attached: the build machines). */
#import <Foundation/Foundation.h>

typedef enum { LMGPUTierA = 0, LMGPUTierB = 1, LMGPUTierC = 2 } LMGPUTier;

typedef struct {
    char      renderer[96], vendor[48], version[48];
    int       vramMB;                 /* 0 when unknown */
    int       maxRect;                /* GL_MAX_RECTANGLE_TEXTURE_SIZE_EXT */
    int       accelerated;            /* a hardware renderer */
    int       fragmentProgram, ycbcr, rectangle, multitexture;
    LMGPUTier tier;
    int       maxVideoHeight;         /* 0: no limit from the GPU */
    char      why[160];               /* a line on how the tier was decided */
} LMGPUInfo;

const LMGPUInfo *LMGPUProbe(void);    /* the first call probes; safe from the main thread at launch */
NSString *LMGPUSummary(void);         /* "GeForce 6200 (256 MB): tier A, fragment programs" */
