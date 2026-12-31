#include "LMPack.h"
#ifdef __ALTIVEC__
#include <altivec.h>
#endif

int lm_pack422_pitch(int w)
{
    int w2 = (w + 1) & ~1;
    return (w2 * 2 + 15) & ~15;
}

void lm_pack422_c(const uint8_t *Y, int ys, const uint8_t *U, int us, const uint8_t *V, int vs,
                  uint8_t *dst, int pitch, int w, int h)
{
    int x, y, w2 = (w + 1) & ~1;
    for (y = 0; y < h; y++) {
        const uint8_t *py = Y + y * ys, *pu = U + (y / 2) * us, *pv = V + (y / 2) * vs;
        uint8_t *d = dst + y * pitch;
        for (x = 0; x < w2; x += 2) {
            *d++ = pu[x / 2];
            *d++ = py[x];
            *d++ = pv[x / 2];
            *d++ = py[x + 1 < w ? x + 1 : x];
        }
    }
}

#ifdef __ALTIVEC__
/* 16 bytes from any address (two aligned loads and a permute; the loads stay inside the
   aligned blocks that hold the bytes, so they can't cross into another page) */
static inline vector unsigned char ldu(const uint8_t *p)
{
    vector unsigned char a = vec_ld(0, p), b = vec_ld(15, p);
    return vec_perm(a, b, vec_lvsl(0, p));
}

void lm_pack422(const uint8_t *Y, int ys, const uint8_t *U, int us, const uint8_t *V, int vs,
                uint8_t *dst, int pitch, int w, int h)
{
    int x, y, w2 = (w + 1) & ~1;
    for (y = 0; y < h; y++) {
        const uint8_t *py = Y + y * ys, *pu = U + (y / 2) * us, *pv = V + (y / 2) * vs;
        uint8_t *d = dst + y * pitch;
        for (x = 0; x + 16 <= w; x += 16) {
#ifdef LM_PF
            /* a few lines ahead: the picture comes from memory the CPU hasn't touched (the decoder wrote it
               a frame ago); without this the loop waits on every line */
            __asm__ volatile("dcbt 0,%0" : : "r"(py + x + LM_PF));
            if ((x & 31) == 0) {
                __asm__ volatile("dcbt 0,%0" : : "r"(pu + x / 2 + LM_PF / 2));
                __asm__ volatile("dcbt 0,%0" : : "r"(pv + x / 2 + LM_PF / 2));
            }
            __asm__ volatile("dcbtst 0,%0" : : "r"(d + 2 * x + 2 * LM_PF));
#endif
            vector unsigned char vy = ldu(py + x), vu = ldu(pu + x / 2), vv = ldu(pv + x / 2);
            vector unsigned char uv = vec_mergeh(vu, vv);          /* U0 V0 U1 V1 ... U7 V7 */
            vec_st(vec_mergeh(uv, vy), 0, d + 2 * x);              /* pixels 0-7: U0 Y0 V0 Y1 ... */
            vec_st(vec_mergel(uv, vy), 16, d + 2 * x);             /* pixels 8-15 */
        }
        for (; x < w2; x += 2) {                                   /* the tail */
            d[2 * x] = pu[x / 2];
            d[2 * x + 1] = py[x];
            d[2 * x + 2] = pv[x / 2];
            d[2 * x + 3] = py[x + 1 < w ? x + 1 : x];
        }
    }
}
#else
void lm_pack422(const uint8_t *Y, int ys, const uint8_t *U, int us, const uint8_t *V, int vs,
                uint8_t *dst, int pitch, int w, int h)
{
    lm_pack422_c(Y, ys, U, us, V, vs, dst, pitch, w, h);
}
#endif
