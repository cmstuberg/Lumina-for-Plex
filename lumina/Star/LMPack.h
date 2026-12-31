/* LMPack: 4:2:0 planar -> 2vuy (Cb Y0 Cr Y1), the YCbCr texture path's repack on the CPU (the
 * "tier B" video path: GPUs without fragment programs, which take 2vuy straight into a texture).
 * AltiVec, 16 pixels per step: merge(merge(U, V), Y) is the 2vuy order exactly. The rows of dst
 * are `pitch` bytes apart (a multiple of 16, so every row start is aligned); odd widths repeat
 * the last luma sample. */
#ifndef LMPACK_H
#define LMPACK_H
#include <stdint.h>

/* the row pitch (bytes) lm_pack422 wants for a picture w pixels wide */
int lm_pack422_pitch(int w);

void lm_pack422(const uint8_t *Y, int ys, const uint8_t *U, int us, const uint8_t *V, int vs,
                uint8_t *dst, int pitch, int w, int h);

/* the plain C version: the reference, and the fallback without AltiVec */
void lm_pack422_c(const uint8_t *Y, int ys, const uint8_t *U, int us, const uint8_t *V, int vs,
                  uint8_t *dst, int pitch, int w, int h);
#endif
