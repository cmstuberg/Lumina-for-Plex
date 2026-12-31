/* uploadbench: what each way of getting a 960x540 picture to the GPU costs the CPU, on this Mac's own
 * GPU (a CGL context without a window; works over ssh). Per frame: wall time and CPU time including glFinish.
 *   fp        three LUMINANCE textures straight from the planar picture (the tier-A path)
 *   ycbcr     lm_pack422 in 32-row bands, GL_YCBCR_422_APPLE sub-uploads (the tier-B path as it is)
 *   ycbcr-whole  the same, one big upload
 *   rgb       planar -> BGRA on the CPU (scalar C here: a floor for what an AltiVec converter must beat), GL_BGRA upload */
#include "../Star/LMPack.h"
#include "../Star/LMYUV.h"
#include <OpenGL/OpenGL.h>
#include <OpenGL/gl.h>
#include <OpenGL/glext.h>
#include <ApplicationServices/ApplicationServices.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>
#include <sys/resource.h>

static double wall(void) { struct timeval t; gettimeofday(&t, 0); return t.tv_sec + t.tv_usec / 1e6; }
static double cpu(void) { struct rusage r; getrusage(RUSAGE_SELF, &r); return r.ru_utime.tv_sec + r.ru_stime.tv_sec + (r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6; }

static int W = 960, H = 540;
static uint8_t *Y, *U, *V, *packed, *bgra;

static void yuv2bgra(void)   /* BT.601 limited range, integer: plain C */
{
    int x, y;
    for (y = 0; y < H; y++) {
        const uint8_t *py = Y + y * W, *pu = U + (y / 2) * (W / 2), *pv = V + (y / 2) * (W / 2);
        uint8_t *d = bgra + y * W * 4;
        for (x = 0; x < W; x++) {
            int c = (py[x] - 16) * 298, dd = pu[x / 2] - 128, e = pv[x / 2] - 128;
            int r = (c + 409 * e + 128) >> 8, g = (c - 100 * dd - 208 * e + 128) >> 8, b = (c + 516 * dd + 128) >> 8;
            d[0] = b < 0 ? 0 : b > 255 ? 255 : b; d[1] = g < 0 ? 0 : g > 255 ? 255 : g; d[2] = r < 0 ? 0 : r > 255 ? 255 : r; d[3] = 255;
            d += 4;
        }
    }
}

int main(void)
{
    CGLPixelFormatAttribute at[] = { kCGLPFAAccelerated, kCGLPFAColorSize, (CGLPixelFormatAttribute)24, (CGLPixelFormatAttribute)0 };
    CGLPixelFormatObj pf; GLint n; CGLContextObj ctx;
    GLuint t[3];
    int i, k, reps = 120, pitch = lm_pack422_pitch(W), cw = W / 2;
    double w0, c0;
    if (CGLChoosePixelFormat(at, &pf, &n) || !pf || CGLCreateContext(pf, NULL, &ctx)) { printf("no GL context\n"); return 1; }
    CGLSetCurrentContext(ctx);
    printf("%s\n", glGetString(GL_RENDERER));
    Y = malloc(W * H); U = malloc(cw * (H / 2)); V = malloc(cw * (H / 2));
    packed = malloc(pitch * H + 16); bgra = malloc(W * H * 4);
    for (i = 0; i < W * H; i++) Y[i] = rand();
    for (i = 0; i < cw * (H / 2); i++) { U[i] = rand(); V[i] = rand(); }
    glGenTextures(3, t);

    /* fp: three luminance textures */
    for (i = 0; i < 3; i++) {
        glBindTexture(GL_TEXTURE_RECTANGLE_EXT, t[i]);
        glTexImage2D(GL_TEXTURE_RECTANGLE_EXT, 0, GL_LUMINANCE8, i ? cw : W, i ? H / 2 : H, 0, GL_LUMINANCE, GL_UNSIGNED_BYTE, NULL);
    }
    for (k = 0; k < 8; k++) for (i = 0; i < 3; i++) { glBindTexture(GL_TEXTURE_RECTANGLE_EXT, t[i]);
        glTexSubImage2D(GL_TEXTURE_RECTANGLE_EXT, 0, 0, 0, i ? cw : W, i ? H / 2 : H, GL_LUMINANCE, GL_UNSIGNED_BYTE, i == 0 ? Y : (i == 1 ? U : V)); }
    glFinish();
    w0 = wall(); c0 = cpu();
    for (k = 0; k < reps; k++) {
        for (i = 0; i < 3; i++) { glBindTexture(GL_TEXTURE_RECTANGLE_EXT, t[i]);
            glTexSubImage2D(GL_TEXTURE_RECTANGLE_EXT, 0, 0, 0, i ? cw : W, i ? H / 2 : H, GL_LUMINANCE, GL_UNSIGNED_BYTE, i == 0 ? Y : (i == 1 ? U : V)); }
        glFinish();
    }
    printf("fp (3 luminance textures)        wall %.2f ms  cpu %.2f ms per frame\n", (wall() - w0) / reps * 1000, (cpu() - c0) / reps * 1000);

    /* ycbcr, banded */
    glBindTexture(GL_TEXTURE_RECTANGLE_EXT, t[0]);
    glTexImage2D(GL_TEXTURE_RECTANGLE_EXT, 0, GL_RGB8, pitch / 2, H, 0, GL_YCBCR_422_APPLE, GL_UNSIGNED_SHORT_8_8_REV_APPLE, NULL);
    for (k = 0; k < 2; k++) {
        int y0;
        for (y0 = 0; y0 < H; y0 += 32) { int nn = H - y0 < 32 ? H - y0 : 32;
            lm_pack422(Y + y0 * W, W, U + (y0 / 2) * cw, cw, V + (y0 / 2) * cw, cw, packed, pitch, W, nn);
            glTexSubImage2D(GL_TEXTURE_RECTANGLE_EXT, 0, 0, y0, pitch / 2, nn, GL_YCBCR_422_APPLE, GL_UNSIGNED_SHORT_8_8_REV_APPLE, packed); } }
    glFinish();
    w0 = wall(); c0 = cpu();
    for (k = 0; k < reps; k++) {
        int y0;
        for (y0 = 0; y0 < H; y0 += 32) { int nn = H - y0 < 32 ? H - y0 : 32;
            lm_pack422(Y + y0 * W, W, U + (y0 / 2) * cw, cw, V + (y0 / 2) * cw, cw, packed, pitch, W, nn);
            glTexSubImage2D(GL_TEXTURE_RECTANGLE_EXT, 0, 0, y0, pitch / 2, nn, GL_YCBCR_422_APPLE, GL_UNSIGNED_SHORT_8_8_REV_APPLE, packed); }
        glFinish();
    }
    printf("ycbcr, 32-row bands              wall %.2f ms  cpu %.2f ms per frame\n", (wall() - w0) / reps * 1000, (cpu() - c0) / reps * 1000);

    /* ycbcr, whole frame */
    w0 = wall(); c0 = cpu();
    for (k = 0; k < reps; k++) {
        lm_pack422(Y, W, U, cw, V, cw, packed, pitch, W, H);
        glTexSubImage2D(GL_TEXTURE_RECTANGLE_EXT, 0, 0, 0, pitch / 2, H, GL_YCBCR_422_APPLE, GL_UNSIGNED_SHORT_8_8_REV_APPLE, packed);
        glFinish();
    }
    printf("ycbcr, whole frame               wall %.2f ms  cpu %.2f ms per frame\n", (wall() - w0) / reps * 1000, (cpu() - c0) / reps * 1000);

    /* the upload alone (no repack): is the GL side the cost? */
    w0 = wall(); c0 = cpu();
    for (k = 0; k < reps; k++) {
        glTexSubImage2D(GL_TEXTURE_RECTANGLE_EXT, 0, 0, 0, pitch / 2, H, GL_YCBCR_422_APPLE, GL_UNSIGNED_SHORT_8_8_REV_APPLE, packed);
        glFinish();
    }
    printf("ycbcr upload only (no repack)    wall %.2f ms  cpu %.2f ms per frame\n", (wall() - w0) / reps * 1000, (cpu() - c0) / reps * 1000);

    /* rgb: convert on the CPU (plain C), upload BGRA */
    glBindTexture(GL_TEXTURE_RECTANGLE_EXT, t[1]);
    glTexImage2D(GL_TEXTURE_RECTANGLE_EXT, 0, GL_RGBA8, W, H, 0, GL_BGRA, GL_UNSIGNED_INT_8_8_8_8_REV, NULL);
    w0 = wall(); c0 = cpu();
    for (k = 0; k < reps / 4; k++) { yuv2bgra(); }
    printf("   (plain C yuv->bgra alone         cpu %.2f ms per frame)\n", (cpu() - c0) / (reps / 4) * 1000);
    w0 = wall(); c0 = cpu();
    for (k = 0; k < reps; k++) {
        glTexSubImage2D(GL_TEXTURE_RECTANGLE_EXT, 0, 0, 0, W, H, GL_BGRA, GL_UNSIGNED_INT_8_8_8_8_REV, bgra);
        glFinish();
    }
    printf("bgra upload only (no conversion) wall %.2f ms  cpu %.2f ms per frame\n", (wall() - w0) / reps * 1000, (cpu() - c0) / reps * 1000);

    /* ---- upload + DRAW each frame into a 1280x720 pbuffer (the draw side of the cost) ---- */
    {
        CGLPBufferObj pb = NULL;
        static const char *fp = "!!ARBfp1.0\nTEMP y;\nTEX y, fragment.texcoord[0], texture[0], RECT;\nMOV result.color, y;\nEND\n";
        GLuint prog;
        if (CGLCreatePBuffer(1280, 720, GL_TEXTURE_RECTANGLE_EXT, GL_RGBA, 0, &pb) != kCGLNoError || !pb) { printf("no pbuffer\n"); return 0; }
        CGLSetPBuffer(ctx, pb, 0, 0, 0);
        glViewport(0, 0, 1280, 720);
        glMatrixMode(GL_PROJECTION); glLoadIdentity(); glOrtho(0, 1280, 0, 720, -1, 1);
        glMatrixMode(GL_MODELVIEW); glLoadIdentity();
        glGenProgramsARB(1, &prog);
        glBindProgramARB(GL_FRAGMENT_PROGRAM_ARB, prog);
        glProgramStringARB(GL_FRAGMENT_PROGRAM_ARB, GL_PROGRAM_FORMAT_ASCII_ARB, strlen(fp), fp);
        printf("--- upload + draw into a pbuffer, per frame\n");
#define DRAWQUAD(tw, th) glBegin(GL_QUADS); glTexCoord2f(0, th); glVertex2f(160, 90); glTexCoord2f(tw, th); glVertex2f(1120, 90); \
                         glTexCoord2f(tw, 0); glVertex2f(1120, 630); glTexCoord2f(0, 0); glVertex2f(160, 630); glEnd();
        /* ycbcr */
        glEnable(GL_TEXTURE_RECTANGLE_EXT); glBindTexture(GL_TEXTURE_RECTANGLE_EXT, t[0]);
        w0 = wall(); c0 = cpu();
        for (k = 0; k < reps; k++) {
            int y0;
            for (y0 = 0; y0 < H; y0 += 32) { int nn = H - y0 < 32 ? H - y0 : 32;
                lm_pack422(Y + y0 * W, W, U + (y0 / 2) * cw, cw, V + (y0 / 2) * cw, cw, packed, pitch, W, nn);
                glTexSubImage2D(GL_TEXTURE_RECTANGLE_EXT, 0, 0, y0, pitch / 2, nn, GL_YCBCR_422_APPLE, GL_UNSIGNED_SHORT_8_8_REV_APPLE, packed); }
            glClear(GL_COLOR_BUFFER_BIT);
            DRAWQUAD(W, H)
            glFinish();
        }
        printf("ycbcr banded + draw              wall %.2f ms  cpu %.2f ms\n", (wall() - w0) / reps * 1000, (cpu() - c0) / reps * 1000);
        /* argb: the processor converts (AltiVec) in 16-row bands, RGBA texture, draw */
        glBindTexture(GL_TEXTURE_RECTANGLE_EXT, t[1]);
        glTexImage2D(GL_TEXTURE_RECTANGLE_EXT, 0, GL_RGBA8, W, H, 0, GL_BGRA, GL_UNSIGNED_INT_8_8_8_8_REV, NULL);
        glPixelStorei(GL_UNPACK_ROW_LENGTH, W);
        w0 = wall(); c0 = cpu();
        for (k = 0; k < reps; k++) {
            int y0;
            for (y0 = 0; y0 < H; y0 += 16) {
                lm_yuv420_argb(Y + y0 * W, W, U + (y0 / 2) * cw, cw, V + (y0 / 2) * cw, cw, bgra, W * 4, W, 16, 0);
                glTexSubImage2D(GL_TEXTURE_RECTANGLE_EXT, 0, 0, y0, W, 16, GL_BGRA, GL_UNSIGNED_INT_8_8_8_8_REV, bgra);
            }
            glClear(GL_COLOR_BUFFER_BIT);
            DRAWQUAD(W, H)
            glFinish();
        }
        glPixelStorei(GL_UNPACK_ROW_LENGTH, 0);
        printf("ARGB (AltiVec, 16-row bands) + draw  wall %.2f ms  cpu %.2f ms   <- the new tier-B path\n", (wall() - w0) / reps * 1000, (cpu() - c0) / reps * 1000);
        glBindTexture(GL_TEXTURE_RECTANGLE_EXT, t[0]);
        /* the draw alone */
        w0 = wall(); c0 = cpu();
        for (k = 0; k < reps; k++) { glClear(GL_COLOR_BUFFER_BIT); DRAWQUAD(W, H) glFinish(); }
        printf("ycbcr draw only                  wall %.2f ms  cpu %.2f ms\n", (wall() - w0) / reps * 1000, (cpu() - c0) / reps * 1000);
        /* fp: luminance (plane 0 only) upload of all three + draw with the trivial program */
        glDisable(GL_TEXTURE_RECTANGLE_EXT);
        glActiveTexture(GL_TEXTURE0); glEnable(GL_TEXTURE_RECTANGLE_EXT); glBindTexture(GL_TEXTURE_RECTANGLE_EXT, t[2]);
        glTexImage2D(GL_TEXTURE_RECTANGLE_EXT, 0, GL_LUMINANCE8, W, H, 0, GL_LUMINANCE, GL_UNSIGNED_BYTE, NULL);
        glEnable(GL_FRAGMENT_PROGRAM_ARB); glBindProgramARB(GL_FRAGMENT_PROGRAM_ARB, prog);
        w0 = wall(); c0 = cpu();
        for (k = 0; k < reps; k++) {
            glTexSubImage2D(GL_TEXTURE_RECTANGLE_EXT, 0, 0, 0, W, H, GL_LUMINANCE, GL_UNSIGNED_BYTE, Y);
            glBindTexture(GL_TEXTURE_RECTANGLE_EXT, t[2]);
            glClear(GL_COLOR_BUFFER_BIT);
            DRAWQUAD(W, H)
            glFinish();
        }
        printf("fp luminance (1 plane) + draw    wall %.2f ms  cpu %.2f ms\n", (wall() - w0) / reps * 1000, (cpu() - c0) / reps * 1000);
    }
    return 0;
}
