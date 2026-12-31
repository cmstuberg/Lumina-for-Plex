/* LMYUV: 4:2:0 planar YUV -> 32-bit ARGB on the CPU, AltiVec, for the "tier B" video path (GPUs without
 * fragment programs). The pictures are uploaded as ordinary RGBA textures (GL_BGRA, GL_UNSIGNED_INT_8_8_8_8_REV:
 * big-endian bytes A R G B). Limited-range BT.601 for SD, BT.709 for HD, as the fragment programs do.
 * (YCbCr textures were tried first and measured: drawing a freshly uploaded GL_YCBCR_422_APPLE texture makes
 * the 10.5 drivers convert it on the CPU, 17 ms a 540p frame on a GeForce 6200 and 60 ms on a Radeon 9000.)
 * dst rows are `pitch` bytes apart (a multiple of 16). */
#ifndef LMYUV_H
#define LMYUV_H
#include <stdint.h>

void lm_yuv420_argb(const uint8_t *Y, int ys, const uint8_t *U, int us, const uint8_t *V, int vs,
                    uint8_t *dst, int pitch, int w, int h, int hd);

/* the plain C version, exact to rounding: the reference, and the fallback without AltiVec */
void lm_yuv420_argb_c(const uint8_t *Y, int ys, const uint8_t *U, int us, const uint8_t *V, int vs,
                      uint8_t *dst, int pitch, int w, int h, int hd);
#endif
