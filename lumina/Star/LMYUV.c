#include "LMYUV.h"
#ifndef LM_PF
#define LM_PF 256          /* cache lines ahead: halves the time on a G4 (the loop waits on memory otherwise) */
#endif
#ifdef __ALTIVEC__
#include <altivec.h>
#endif

static inline int clamp8(int v) { return v < 0 ? 0 : (v > 255 ? 255 : v); }

/* coefficients x 65536: Y, V->R, U->G, V->G, U->B */
typedef struct { int y, vr, ug, vg, ub; } Coef;
static const Coef c601 = { 76309, 104597, 25675, 53279, 132201 };      /* 1.164 1.596 0.392 0.813 2.017 */
static const Coef c709 = { 76309, 117489, 13975, 34925, 138438 };      /* 1.164 1.793 0.213 0.533 2.112 */

void lm_yuv420_argb_c(const uint8_t *Y, int ys, const uint8_t *U, int us, const uint8_t *V, int vs,
                      uint8_t *dst, int pitch, int w, int h, int hd)
{
    const Coef *c = hd ? &c709 : &c601;
    int x, y;
    for (y = 0; y < h; y++) {
        const uint8_t *py = Y + y * ys, *pu = U + (y / 2) * us, *pv = V + (y / 2) * vs;
        uint8_t *d = dst + y * pitch;
        for (x = 0; x < w; x++) {
            int yy = (py[x] - 16) * c->y, u = pu[x / 2] - 128, v = pv[x / 2] - 128;
            d[0] = 255;
            d[1] = clamp8((yy + c->vr * v + 32768) >> 16);
            d[2] = clamp8((yy - c->ug * u - c->vg * v + 32768) >> 16);
            d[3] = clamp8((yy + c->ub * u + 32768) >> 16);
            d += 4;
        }
    }
}

#ifdef __ALTIVEC__
static inline vector unsigned char ldu(const uint8_t *p)
{
    vector unsigned char a = vec_ld(0, p), b = vec_ld(15, p);
    return vec_perm(a, b, vec_lvsl(0, p));
}

/* The constants, in a vector each lane of which is splatted when needed:
   [0] 0.164 (the Y gain's part above 1), [1] V->R rest, [2] U->G, [3] V->G, [4] U->B rest; all x 32768 */
static const short k601[8] __attribute__((aligned(16))) = { 5374, 19530, 12845, 26640, 557, 0, 0, 0 };
static const short k709[8] __attribute__((aligned(16))) = { 5374, 25985, 6980, 17465, 3670, 0, 0, 0 };

/* Everything in 16-bit lanes at x8: (Y-16)<<3 is at most 1752 and (U-128)<<3 within +-1024. vec_mradds computes
   (a*b + 0x4000) >> 15 with saturation, so a gain above 1 is split into 1 plus the rest (1.164 = 1 + 0.164;
   BT.601 R: V * (1 + 0.596), B: U * (2 + 0.017)). */
void lm_yuv420_argb(const uint8_t *Y, int ys, const uint8_t *U, int us, const uint8_t *V, int vs,
                    uint8_t *dst, int pitch, int w, int h, int hd)
{
    const Coef *cf = hd ? &c709 : &c601;
    vector signed short kv = vec_ld(0, hd ? k709 : k601);
    vector signed short vky = vec_splat(kv, 0), vkvr = vec_splat(kv, 1), vkug = vec_splat(kv, 2), vkvg = vec_splat(kv, 3), vkub = vec_splat(kv, 4);
    vector signed short zero16 = vec_splat_s16(0), c3 = vec_splat_s16(3);
    vector signed short c16 = vec_sl(vec_splat_s16(8), vec_splat_u16(1));                 /* 16 */
    vector signed short c128 = vec_sl(vec_splat_s16(8), vec_splat_u16(4));                /* 128 */
    vector unsigned char zero8 = vec_splat_u8(0), opaque = vec_splat_u8(-1);
    int x, y;
    for (y = 0; y < h; y++) {
        const uint8_t *py = Y + y * ys, *pu = U + (y / 2) * us, *pv = V + (y / 2) * vs;
        uint8_t *d = dst + y * pitch;
        for (x = 0; x + 16 <= w; x += 16) {
#ifdef LM_PF
            __asm__ volatile("dcbt 0,%0" : : "r"(py + x + LM_PF));
            if ((x & 31) == 0) {
                __asm__ volatile("dcbt 0,%0" : : "r"(pu + x / 2 + LM_PF / 2));
                __asm__ volatile("dcbt 0,%0" : : "r"(pv + x / 2 + LM_PF / 2));
            }
            __asm__ volatile("dcbtst 0,%0" : : "r"(d + 4 * x + 4 * LM_PF));
#endif
            vector unsigned char vy = ldu(py + x), vu8 = ldu(pu + x / 2), vv8 = ldu(pv + x / 2);
            vector unsigned char uu = vec_mergeh(vu8, vu8), vvv = vec_mergeh(vv8, vv8);   /* each chroma sample twice */
            vector signed short yl = (vector signed short)vec_mergeh(zero8, vy), yh = (vector signed short)vec_mergel(zero8, vy);
            vector signed short ul = (vector signed short)vec_mergeh(zero8, uu), uh = (vector signed short)vec_mergel(zero8, uu);
            vector signed short vl = (vector signed short)vec_mergeh(zero8, vvv), vh = (vector signed short)vec_mergel(zero8, vvv);
            vector signed short rl, gl, bl, rh, gh, bh;
#define CONV(yy, uu_, vv_, r, g, b) do { \
                vector signed short y8 = vec_sl(vec_sub(yy, c16), (vector unsigned short)c3); \
                vector signed short u8 = vec_sl(vec_sub(uu_, c128), (vector unsigned short)c3); \
                vector signed short v8 = vec_sl(vec_sub(vv_, c128), (vector unsigned short)c3); \
                vector signed short ty = vec_adds(y8, vec_mradds(y8, vky, zero16)); \
                r = vec_adds(ty, vec_adds(v8, vec_mradds(v8, vkvr, zero16))); \
                g = vec_subs(vec_subs(ty, vec_mradds(u8, vkug, zero16)), vec_mradds(v8, vkvg, zero16)); \
                b = vec_adds(ty, vec_adds(vec_adds(u8, u8), vec_mradds(u8, vkub, zero16))); \
                r = vec_sra(r, (vector unsigned short)c3); g = vec_sra(g, (vector unsigned short)c3); b = vec_sra(b, (vector unsigned short)c3); \
            } while (0)
            CONV(yl, ul, vl, rl, gl, bl);
            CONV(yh, uh, vh, rh, gh, bh);
            {
                vector unsigned char R = vec_packsu(rl, rh), G = vec_packsu(gl, gh), B = vec_packsu(bl, bh);
                vector unsigned short ar0 = (vector unsigned short)vec_mergeh(opaque, R), gb0 = (vector unsigned short)vec_mergeh(G, B);
                vector unsigned short ar1 = (vector unsigned short)vec_mergel(opaque, R), gb1 = (vector unsigned short)vec_mergel(G, B);
                vec_st((vector unsigned char)vec_mergeh(ar0, gb0), 0, d + 4 * x);          /* pixels 0-3:  A R G B ... */
                vec_st((vector unsigned char)vec_mergel(ar0, gb0), 16, d + 4 * x);         /* 4-7 */
                vec_st((vector unsigned char)vec_mergeh(ar1, gb1), 32, d + 4 * x);         /* 8-11 */
                vec_st((vector unsigned char)vec_mergel(ar1, gb1), 48, d + 4 * x);         /* 12-15 */
            }
        }
        for (; x < w; x++) {                                                              /* the tail */
            int yy = (py[x] - 16) * cf->y, u = pu[x / 2] - 128, v = pv[x / 2] - 128;
            uint8_t *q = d + 4 * x;
            q[0] = 255;
            q[1] = clamp8((yy + cf->vr * v + 32768) >> 16);
            q[2] = clamp8((yy - cf->ug * u - cf->vg * v + 32768) >> 16);
            q[3] = clamp8((yy + cf->ub * u + 32768) >> 16);
        }
    }
}
#else
void lm_yuv420_argb(const uint8_t *Y, int ys, const uint8_t *U, int us, const uint8_t *V, int vs,
                    uint8_t *dst, int pitch, int w, int h, int hd)
{
    lm_yuv420_argb_c(Y, ys, U, us, V, vs, dst, pitch, w, h, hd);
}
#endif
