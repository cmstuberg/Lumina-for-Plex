/* yuvtest: lm_yuv420_argb (AltiVec) against the exact C version on random pictures (awkward widths, strides,
 * SD and HD), tolerance 2 per channel; then speed in 32-row bands (as the player runs it). */
#include "../Star/LMYUV.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>
#ifndef BAND
#define BAND 32
#endif
static double now(void) { struct timeval t; gettimeofday(&t, 0); return t.tv_sec + t.tv_usec / 1e6; }
int main(void)
{
    static const int ws[] = { 1, 2, 15, 16, 17, 31, 33, 100, 321, 640, 853, 960, 1280 };
    int i, j, hd, bad = 0, n = 0, worst = 0;
    for (i = 0; i < (int)(sizeof ws / sizeof ws[0]); i++)
        for (hd = 0; hd < 2; hd++)
            for (j = 0; j < 3; j++) {
                int w = ws[i], h = 3 + j * 5, cw = (w + 1) / 2, ch = (h + 1) / 2, ys = w + j * 16, us = cw + j * 8, vs = cw + j * 4, pitch = (w * 4 + 15) & ~15, k, bytes;
                uint8_t *buf = malloc(ys * h + us * ch + vs * ch + 64), *Y = buf + j * 3, *U = Y + ys * h, *V = U + us * ch;
                uint8_t *a = malloc(pitch * h + 16), *b = malloc(pitch * h + 16);
                for (k = 0; k < ys * h + us * ch + vs * ch; k++) Y[k] = rand();
                lm_yuv420_argb(Y, ys, U, us, V, vs, a, pitch, w, h, hd);
                lm_yuv420_argb_c(Y, ys, U, us, V, vs, b, pitch, w, h, hd);
                for (k = 0; k < h; k++)
                    for (bytes = 0; bytes < w * 4; bytes++) {
                        int d = abs(a[k * pitch + bytes] - b[k * pitch + bytes]);
                        if (d > worst) worst = d;
                        if (d > 2) bad++;
                    }
                n++;
                free(buf); free(a); free(b);
            }
    printf("yuvtest: %d cases, %d bytes off by more than 2, worst difference %d\n", n, bad, worst);
    {
        int W = 960, H = 540, cw = W / 2, reps = 100, k, y0, pitch = W * 4;
        uint8_t *Y = malloc(W * H), *U = malloc(cw * H / 2), *V = malloc(cw * H / 2), *d = malloc(pitch * 64 + 16);
        double t0, tc, ta;
        for (k = 0; k < W * H; k++) Y[k] = rand();
        for (k = 0; k < cw * H / 2; k++) { U[k] = rand(); V[k] = rand(); }
        t0 = now(); for (k = 0; k < reps / 4; k++) lm_yuv420_argb_c(Y, W, U, cw, V, cw, d, pitch, W, 32, 0); tc = (now() - t0) / (reps / 4) * (H / 32);
        t0 = now(); for (k = 0; k < reps; k++) for (y0 = 0; y0 < H; y0 += BAND) lm_yuv420_argb(Y + y0 * W, W, U + (y0 / 2) * cw, cw, V + (y0 / 2) * cw, cw, d, pitch, W, BAND, 0); ta = (now() - t0) / reps;
        printf("960x540: C %.2f ms, AltiVec %.2f ms per frame (%.1fx)\n", tc * 1000, ta * 1000, tc / ta);
    }
    return bad != 0;
}
