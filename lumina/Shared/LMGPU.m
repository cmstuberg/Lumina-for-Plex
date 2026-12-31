#import "LMGPU.h"
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <OpenGL/glext.h>
#import <ApplicationServices/ApplicationServices.h>
#include <string.h>

#ifndef kCGLRendererIDMatchingMask
#define kCGLRendererIDMatchingMask 0x00FE7F00      /* not in the 10.5 SDK's headers */
#endif

static LMGPUInfo info;
static int probed;

static void copyStr(char *dst, size_t n, const GLubyte *s)
{
    if (!s) { dst[0] = 0; return; }
    strncpy(dst, (const char *)s, n - 1);
    dst[n - 1] = 0;
}

static int hasExt(const char *ext, const char *name)
{
    const char *p = ext;
    size_t n = strlen(name);
    while (p && (p = strstr(p, name))) {
        if ((p == ext || p[-1] == ' ') && (p[n] == ' ' || p[n] == 0))
            return 1;
        p += n;
    }
    return 0;
}

const LMGPUInfo *LMGPUProbe(void)
{
    CGLPixelFormatObj pf = NULL;
    CGLContextObj ctx = NULL, prev;
    GLint n = 0, v = 0;
    CGOpenGLDisplayMask mask = CGDisplayIDToOpenGLDisplayMask(CGMainDisplayID());
    CGLPixelFormatAttribute hw[] = { kCGLPFAAccelerated, kCGLPFAColorSize, (CGLPixelFormatAttribute)24,
                                     kCGLPFADisplayMask, (CGLPixelFormatAttribute)mask, (CGLPixelFormatAttribute)0 };
    CGLPixelFormatAttribute hwAny[] = { kCGLPFAAccelerated, kCGLPFAColorSize, (CGLPixelFormatAttribute)24, (CGLPixelFormatAttribute)0 };
    CGLPixelFormatAttribute any[] = { kCGLPFAColorSize, (CGLPixelFormatAttribute)24, (CGLPixelFormatAttribute)0 };
    const char *ext;

    if (probed)
        return &info;
    probed = 1;
    memset(&info, 0, sizeof info);
    if (CGLChoosePixelFormat(hw, &pf, &n) == kCGLNoError && pf) {
        CGLCreateContext(pf, NULL, &ctx);
        CGLDestroyPixelFormat(pf);
        info.accelerated = ctx != NULL;
    }
    if (!ctx && CGLChoosePixelFormat(hwAny, &pf, &n) == kCGLNoError && pf) {      /* no usable display (an SSH session) */
        CGLCreateContext(pf, NULL, &ctx);
        CGLDestroyPixelFormat(pf);
        info.accelerated = ctx != NULL;
    }
    if (!ctx && CGLChoosePixelFormat(any, &pf, &n) == kCGLNoError && pf) {
        CGLCreateContext(pf, NULL, &ctx);
        CGLDestroyPixelFormat(pf);
    }
    if (!ctx) {
        strcpy(info.renderer, "no OpenGL");
        info.tier = LMGPUTierC;
        strcpy(info.why, "no OpenGL context could be made");
        return &info;
    }
    prev = CGLGetCurrentContext();
    CGLSetCurrentContext(ctx);
    copyStr(info.renderer, sizeof info.renderer, glGetString(GL_RENDERER));
    copyStr(info.vendor, sizeof info.vendor, glGetString(GL_VENDOR));
    copyStr(info.version, sizeof info.version, glGetString(GL_VERSION));
    ext = (const char *)glGetString(GL_EXTENSIONS);
    if (!ext) ext = "";
    info.fragmentProgram = hasExt(ext, "GL_ARB_fragment_program");
    info.ycbcr = hasExt(ext, "GL_APPLE_ycbcr_422");
    info.rectangle = hasExt(ext, "GL_EXT_texture_rectangle") || hasExt(ext, "GL_ARB_texture_rectangle");
    info.multitexture = hasExt(ext, "GL_ARB_multitexture");
    glGetIntegerv(GL_MAX_RECTANGLE_TEXTURE_SIZE_EXT, &v);
    info.maxRect = v;
    if (strstr(info.renderer, "Software"))
        info.accelerated = 0;
    {   /* video memory: this renderer's entry in the display's renderer list */
        GLint rid = 0;
        CGLRendererInfoObj ri = NULL;
        GLint nr = 0, i;
        CGLGetParameter(ctx, kCGLCPCurrentRendererID, &rid);
        if (CGLQueryRendererInfo(mask ? mask : 0xFFFFFFFF, &ri, &nr) != kCGLNoError || !ri || nr == 0)
            CGLQueryRendererInfo(0xFFFFFFFF, &ri, &nr);                  /* every display's renderers */
        if (ri) {
            for (i = 0; i < nr; i++) {
                GLint id2 = 0, mem = 0;
                CGLDescribeRenderer(ri, i, kCGLRPRendererID, &id2);
                if (id2 == rid || (id2 & kCGLRendererIDMatchingMask) == (rid & kCGLRendererIDMatchingMask)) {
                    CGLDescribeRenderer(ri, i, kCGLRPVideoMemory, &mem);
                    info.vramMB = mem / (1024 * 1024);
                    break;
                }
            }
            CGLDestroyRendererInfo(ri);
        }
    }
    CGLSetCurrentContext(prev);
    CGLDestroyContext(ctx);

    /* the tier */
    if (!info.accelerated) {
        info.tier = LMGPUTierB;                 /* the software renderer takes the compatible path, slowly */
        info.maxVideoHeight = 540;
        strcpy(info.why, "no hardware renderer (software, or no display)");
    } else if (info.fragmentProgram && info.rectangle && info.multitexture && info.maxRect >= 2048) {
        info.tier = LMGPUTierA;
        strcpy(info.why, "fragment programs");
    } else if (info.rectangle && info.maxRect >= 1024 && (info.vramMB == 0 || info.vramMB >= 32)) {
        info.tier = LMGPUTierB;
        info.maxVideoHeight = info.maxRect >= 2048 ? 720 : 540;
        strcpy(info.why, "no fragment programs: the processor converts the picture");
    } else {
        info.tier = LMGPUTierC;
        info.maxVideoHeight = 480;
        snprintf(info.why, sizeof info.why, "limited: %s%s%s", info.rectangle ? "" : "no rectangle textures; ",
                 info.maxRect < 1024 ? "small textures; " : "", info.vramMB && info.vramMB < 32 ? "little video memory" : "");
    }
    return &info;
}

NSString *LMGPUSummary(void)
{
    const LMGPUInfo *g = LMGPUProbe();
    NSString *mem = g->vramMB ? [NSString stringWithFormat:@" (%d MB)", g->vramMB] : @"";
    return [NSString stringWithFormat:@"%s%@: tier %c, %s", g->renderer, mem, 'A' + (int)g->tier, g->why];
}
