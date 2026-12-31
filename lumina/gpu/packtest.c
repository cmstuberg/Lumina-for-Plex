/* packtest: lm_pack422 (AltiVec) against lm_pack422_c on random pictures of awkward sizes
 * and strides, then a speed comparison at 960x540 and 1280x720. */
#include "../Star/LMPack.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>

static double now(void) { struct timeval t; gettimeofday(&t, 0); return t.tv_sec + t.tv_usec / 1e6; }

static int check(int w, int h, int ys, int us, int vs, int off)
{
    int cw = (w + 1) / 2, ch = (h + 1) / 2, pitch = lm_pack422_pitch(w), i;
    uint8_t *base = malloc(ys * h + us * ch + vs * ch + 64 + 16), *Y = base + off, *U = Y + ys * h, *V = U + us * ch;
    uint8_t *a = malloc(pitch * h + 16), *b = malloc(pitch * h + 16);
    int bad = 0;
    for (i = 0; i < ys * h + us * ch + vs * ch; i++) Y[i] = rand();
    memset(a, 1, pitch * h); memset(b, 2, pitch * h);
    lm_pack422(Y, ys, U, us, V, vs, a, pitch, w, h);
    lm_pack422_c(Y, ys, U, us, V, vs, b, pitch, w, h);
    for (i = 0; i < h; i++)
        if (memcmp(a + i * pitch, b + i * pitch, ((w + 1) & ~1) * 2)) bad++;
    (void)cw;
    free(base); free(a); free(b);
    return bad;
}

int main(void)
{
    static const int ws[] = { 1, 2, 3, 15, 16, 17, 31, 32, 33, 100, 321, 640, 853, 854, 960, 1280, 1920 };
    int i, j, fails = 0, n = 0;
    for (i = 0; i < (int)(sizeof ws / sizeof ws[0]); i++)
        for (j = 0; j < 4; j++) {
            int w = ws[i], h = 2 + j * 3 + (j & 1), cw = (w + 1) / 2;
            int bad = check(w, h, w + (j * 8), cw + (j * 4), cw + (j * 12), j * 3);   /* odd strides, unaligned starts */
            n++;
            if (bad) { printf("FAIL w=%d h=%d (%d bad rows)\n", w, h, bad); fails++; }
        }
    printf("packtest: %d cases, %d failures\n", n, fails);
    {
        int sizes[2][2] = { { 960, 540 }, { 1280, 720 } }, s, k;
        for (s = 0; s < 2; s++) {
            int w = sizes[s][0], h = sizes[s][1], cw = w / 2, ch = h / 2, pitch = lm_pack422_pitch(w), reps = 200;
            uint8_t *Y = malloc(w * h), *U = malloc(cw * ch), *V = malloc(cw * ch), *d;
            double t0, tc, ta;
            d = malloc(pitch * h + 16);
            for (k = 0; k < w * h; k++) Y[k] = rand();
            for (k = 0; k < cw * ch; k++) { U[k] = rand(); V[k] = rand(); }
            t0 = now(); for (k = 0; k < reps; k++) lm_pack422_c(Y, w, U, cw, V, cw, d, pitch, w, h); tc = (now() - t0) / reps;
            t0 = now(); for (k = 0; k < reps; k++) lm_pack422(Y, w, U, cw, V, cw, d, pitch, w, h); ta = (now() - t0) / reps;
            printf("%dx%d: C %.2f ms, AltiVec %.2f ms (%.1fx)\n", w, h, tc * 1000, ta * 1000, tc / ta);
            {   /* banded: the same rows packed 32 at a time into one small buffer that stays in cache (the GL
                   upload of each band would follow it); a checksum keeps the compiler honest */
                int band, y0, bh, nb = 0; double tb; unsigned sum = 0;
                uint8_t *small = malloc(pitch * 32 + 16);
                t0 = now();
                for (k = 0; k < reps; k++)
                    for (y0 = 0; y0 < h; y0 += 32) {
                        bh = h - y0 < 32 ? h - y0 : 32;
                        lm_pack422(Y + y0 * w, w, U + (y0 / 2) * cw, cw, V + (y0 / 2) * cw, cw, small, pitch, w, bh);
                        sum += small[(k + y0) % (pitch * bh)];
                        nb++;
                    }
                tb = (now() - t0) / reps;
                printf("   banded (32 rows, cache-hot buffer): %.2f ms (%.1fx the C loop) [%u %d]\n", tb * 1000, tc / tb, sum & 1, nb & 1);
                (void)band;
                {   /* the banded rows must equal the full pass */
                    uint8_t *full = malloc(pitch * h + 16); int bad = 0;
                    lm_pack422_c(Y, w, U, cw, V, cw, full, pitch, w, h);
                    for (y0 = 0; y0 < h; y0 += 32) {
                        bh = h - y0 < 32 ? h - y0 : 32;
                        lm_pack422(Y + y0 * w, w, U + (y0 / 2) * cw, cw, V + (y0 / 2) * cw, cw, small, pitch, w, bh);
                        if (memcmp(small, full + y0 * pitch, pitch * bh)) bad++;
                    }
                    printf("   banded == full pass: %s\n", bad ? "MISMATCH" : "yes");
                    free(full);
                }
                free(small);
            }
        }
    }
    return fails != 0;
}
