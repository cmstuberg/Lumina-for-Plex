/* LMEngine: Lumina's playback engine (slice 3), grown from the slice 0 spike (lplay).
 *
 *   - a reader thread pulls the stream through a callback (an HLS transcode from Plex, or
 *     a file) into one packet queue per stream; video and audio decode on their own
 *     threads (audio and the reader above the video decoders: the sound never starves)
 *   - libavcodec decodes (AltiVec, frame threads, lock-free atomics); audio is resampled to
 *     16-bit stereo 48 kHz and played by Core Audio, whose clock is the master
 *   - a short queue of decoded frames; the display takes the newest due frame each refresh
 *     (lm_engine_take_frame); behind the clock, the decoder skips non-reference frames,
 *     then everything but keyframes, and late frames are dropped: video, never audio
 *
 * Plain C (pthreads, Core Audio, ffmpeg); 10.4-safe. */
#ifndef LMENGINE_H
#define LMENGINE_H

#include <libavformat/avformat.h>
#include <libavcodec/avcodec.h>

typedef struct lm_engine lm_engine;

/* reads up to size bytes; returns the count, 0 at the end, < 0 on error (blocking) */
typedef int (*lm_read_fn)(void *opaque, uint8_t *buf, int size);

typedef struct {
    int    threads;        /* decoder threads; 0: one per CPU */
    int    skipLoopFilter; /* H.264 loop filter: 0 keep, 1 non-reference frames, 2 all */
    double startAt;        /* media time the stream starts at (for position before audio) */
    int    passthrough;    /* AC3 is not decoded: IEC 61937 bursts go out as 16-bit stereo PCM for
                              a receiver on the optical out (alpha: needs a bit-exact path) */
    double boostDb;        /* Volume Boost: gain in dB on decoded audio, with a soft limiter so
                              loud moments never clip (0: off; passthrough is never touched) */
} lm_engine_options;

/* open: reads the stream header (blocking; call from a worker thread); NULL on failure */
lm_engine *lm_engine_open(lm_read_fn read, void *opaque, const char *formatName, const lm_engine_options *opt);
/* start decoding; playback (and the clock) start once a little is buffered */
void lm_engine_start(lm_engine *e);
void lm_engine_pause(lm_engine *e, int paused);
int  lm_engine_paused(lm_engine *e);
/* stop everything and free (joins the threads; the read callback must return soon:
   cancel its source first) */
void lm_engine_close(lm_engine *e);

/* the media clock in seconds (-1 before playback starts) */
double lm_engine_clock(lm_engine *e);
int    lm_engine_started(lm_engine *e);
int    lm_engine_finished(lm_engine *e);   /* every frame shown, the stream ended */
int    lm_engine_buffering(lm_engine *e);  /* waiting for data (underruns) */

/* for the display, once per refresh: the newest frame that is due (caller owns it:
   av_frame_free), or NULL if the current one stays. *dropped counts frames skipped. */
AVFrame *lm_engine_take_frame(lm_engine *e, double *ptsOut);

/* stream facts (valid after open) */
int    lm_engine_width(lm_engine *e);
int    lm_engine_height(lm_engine *e);
double lm_engine_fps(lm_engine *e);
double lm_engine_aspect(lm_engine *e);    /* display aspect (sample aspect applied) */
int    lm_engine_is_hd(lm_engine *e);
int    lm_engine_has_audio(lm_engine *e);

/* one line of statistics: shown, dropped, late, underruns, cpu (for the log) */
void   lm_engine_stats(lm_engine *e, char *buf, int size);

#endif
