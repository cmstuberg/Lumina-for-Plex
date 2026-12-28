#include "LMEngine.h"
#include <math.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <pthread.h>
#include <sys/time.h>
#include <sys/resource.h>
#include <sys/sysctl.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <mach/thread_policy.h>
#include <AudioUnit/AudioUnit.h>
#include <CoreServices/CoreServices.h>

#include <libavutil/channel_layout.h>
#include <libswresample/swresample.h>

#define QMAX   12                  /* decoded frames waiting for the display */
#define RATE   48000
#define RING   (RATE * 2 * 2)      /* 2 s of 16-bit stereo, counted in int16s */
#define LATE   0.15                /* a frame this late is dropped (if one was shown lately) */

typedef struct PktNode { AVPacket *pkt; struct PktNode *next; } PktNode;
typedef struct {
    PktNode *head, *tail;
    int count, max, eof;
    pthread_mutex_t lock;
    pthread_cond_t cond;
} PktQueue;

struct lm_engine {
    lm_read_fn read;
    void *opaque;
    lm_engine_options opt;
    AVIOContext *avio;
    AVFormatContext *fmt;
    AVCodecContext *vctx, *actx;
    SwrContext *swr;
    int vi, ai, haveAudio;
    int w, h, hd;
    double fps, aspect;

    PktQueue vpq, apq;
    pthread_t reader, video, audio, starter;
    int readerUp, videoUp, audioUp, starterUp;

    pthread_mutex_t qlock;
    pthread_cond_t qcond;
    AVFrame *queue[QMAX];
    double qpts[QMAX];
    int qhead, qcount;
    volatile int decoderDone, quitting, started, paused, ended;

    int16_t ring[RING];
    int     spdif;                     /* passthrough: AC3 wrapped, not decoded */
    volatile long ringWrite, ringRead;
    volatile double audioBasePts;
    volatile long framesPlayed;
    volatile double lastCallbackHost;
    AudioUnit out;
    int outOpen;
    double clockStartHost, pausedAt;     /* clock without audio */

    double lastShown;
    long shown, dropped, late, underruns, skipModes;
    double audioSq; long audioN; int audioPeak;   /* loudness of what's played (the log) */
    double winSq; long winN; int winPeak;          /* the same since the last stats line */
    float  limDelay[2 * 192], limPeak[192], limGain;   /* the limiter: delayed frames, their peaks */
    int    limIdx;
    double startHost, startCpu;
};

static double hostSeconds(void)
{
    static mach_timebase_info_data_t tb;
    if (!tb.denom)
        mach_timebase_info(&tb);
    return (double)mach_absolute_time() * tb.numer / tb.denom / 1e9;
}

static double cpuSeconds(void)
{
    struct rusage ru;
    getrusage(RUSAGE_SELF, &ru);
    return ru.ru_utime.tv_sec + ru.ru_utime.tv_usec / 1e6 + ru.ru_stime.tv_sec + ru.ru_stime.tv_usec / 1e6;
}

static void raisePriority(int importance)
{
    thread_precedence_policy_data_t p;
    p.importance = importance;
    thread_policy_set(mach_thread_self(), THREAD_PRECEDENCE_POLICY, (thread_policy_t)&p, THREAD_PRECEDENCE_POLICY_COUNT);
}

/* ---- packet queues ---- */

static void pq_init(PktQueue *q, int max)
{
    memset(q, 0, sizeof *q);
    q->max = max;
    pthread_mutex_init(&q->lock, NULL);
    pthread_cond_init(&q->cond, NULL);
}

static void pq_put(lm_engine *e, PktQueue *q, AVPacket *p)
{
    pthread_mutex_lock(&q->lock);
    while (p && q->count >= q->max && !e->quitting)
        pthread_cond_wait(&q->cond, &q->lock);
    if (!p) {
        q->eof = 1;
    } else if (!e->quitting) {
        PktNode *n = malloc(sizeof *n);
        n->pkt = p;
        n->next = NULL;
        if (q->tail) q->tail->next = n; else q->head = n;
        q->tail = n;
        q->count++;
    } else {
        av_packet_free(&p);
    }
    pthread_cond_broadcast(&q->cond);
    pthread_mutex_unlock(&q->lock);
}

static AVPacket *pq_get(lm_engine *e, PktQueue *q)
{
    AVPacket *p = NULL;
    pthread_mutex_lock(&q->lock);
    while (!q->head && !q->eof && !e->quitting)
        pthread_cond_wait(&q->cond, &q->lock);
    if (q->head) {
        PktNode *n = q->head;
        q->head = n->next;
        if (!q->head) q->tail = NULL;
        q->count--;
        p = n->pkt;
        free(n);
        pthread_cond_broadcast(&q->cond);
    }
    pthread_mutex_unlock(&q->lock);
    return p;
}

static void pq_wake(PktQueue *q)
{
    pthread_mutex_lock(&q->lock);
    pthread_cond_broadcast(&q->cond);
    pthread_mutex_unlock(&q->lock);
}

static void pq_free(PktQueue *q)
{
    while (q->head) {
        PktNode *n = q->head;
        q->head = n->next;
        av_packet_free(&n->pkt);
        free(n);
    }
    pthread_mutex_destroy(&q->lock);
    pthread_cond_destroy(&q->cond);
}

/* ---- the clock ---- */

double lm_engine_clock(lm_engine *e)
{
    if (!e->started)
        return -1;
    if (e->haveAudio) {
        double t;
        if (e->audioBasePts < 0)
            return -1;
        t = e->audioBasePts + (double)e->framesPlayed / RATE;
        if (!e->paused && e->lastCallbackHost > 0) {
            double since = hostSeconds() - e->lastCallbackHost;
            if (since < 0.1)
                t += since;          /* between callbacks (~11 ms apart) */
        }
        return t;
    }
    return (e->paused ? e->pausedAt : hostSeconds()) - e->clockStartHost;
}

/* ---- audio ---- */

static OSStatus render(void *ref, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *ts,
                       UInt32 bus, UInt32 nframes, AudioBufferList *io)
{
    lm_engine *e = ref;
    int16_t *outp = io->mBuffers[0].mData;
    long need = nframes * 2, have = e->ringWrite - e->ringRead, i;
    if (e->paused) {                       /* paused: silence, the ring and the clock stand still */
        memset(outp, 0, need * 2);
        return noErr;
    }
    if (have < need) {
        memset(outp, 0, need * 2);         /* underrun: silence, and the clock waits */
        if (!e->decoderDone)
            e->underruns++;
        e->lastCallbackHost = hostSeconds();
        return noErr;
    }
    for (i = 0; i < need; i++)
        outp[i] = e->ring[(e->ringRead + i) % RING];
    e->ringRead += need;
    e->framesPlayed += nframes;
    e->lastCallbackHost = hostSeconds();
    return noErr;
}

static int startAudio(lm_engine *e)
{
    ComponentDescription d = { kAudioUnitType_Output, kAudioUnitSubType_DefaultOutput, kAudioUnitManufacturer_Apple, 0, 0 };
    Component c = FindNextComponent(NULL, &d);
    AudioStreamBasicDescription f;
    AURenderCallbackStruct cb;
    if (!c || OpenAComponent(c, &e->out) != noErr)
        return 0;
    e->outOpen = 1;
    memset(&f, 0, sizeof f);
    f.mSampleRate = RATE;
    f.mFormatID = kAudioFormatLinearPCM;
    f.mFormatFlags = kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked | kAudioFormatFlagsNativeEndian;
    f.mBytesPerPacket = 4;
    f.mFramesPerPacket = 1;
    f.mBytesPerFrame = 4;
    f.mChannelsPerFrame = 2;
    f.mBitsPerChannel = 16;
    cb.inputProc = render;
    cb.inputProcRefCon = e;
    AudioUnitSetProperty(e->out, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &f, sizeof f);
    AudioUnitSetProperty(e->out, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &cb, sizeof cb);
    AudioUnitInitialize(e->out);
    AudioOutputUnitStart(e->out);
    return 1;
}

/* ---- threads ---- */

static void *videoMain(void *arg)
{
    lm_engine *e = arg;
    AVFrame *fr = av_frame_alloc();
    AVStream *st = e->fmt->streams[e->vi];
    double lastPts = -1e10;
    for (;;) {
        AVPacket *p = pq_get(e, &e->vpq);
        if (e->quitting) {
            av_packet_free(&p);
            break;
        }
        if (p && lastPts > -1e9 && e->started && !e->paused) {
            /* behind the clock: skip work until caught up (non-reference, then non-key) */
            double now = lm_engine_clock(e), lag = now < 0 ? 0 : now - lastPts;
            enum AVDiscard want = e->vctx->skip_frame;
            if (lag > 0.6)
                want = AVDISCARD_NONKEY;
            else if (lag > 0.1 && want != AVDISCARD_NONKEY)
                want = AVDISCARD_NONREF;
            if (lag < 0.02)
                want = AVDISCARD_DEFAULT;
            if (want != e->vctx->skip_frame) {
                e->vctx->skip_frame = want;
                e->skipModes++;
            }
        }
        if (avcodec_send_packet(e->vctx, p) < 0 && p) {
            av_packet_free(&p);
            continue;
        }
        while (avcodec_receive_frame(e->vctx, fr) >= 0) {
            int64_t ts = fr->best_effort_timestamp;
            double pts = ts == AV_NOPTS_VALUE ? lastPts + 1 / e->fps : ts * av_q2d(st->time_base);
            lastPts = pts;
            pthread_mutex_lock(&e->qlock);
            while (e->qcount == QMAX && !e->quitting)
                pthread_cond_wait(&e->qcond, &e->qlock);
            if (!e->quitting) {
                int slot = (e->qhead + e->qcount) % QMAX;
                e->queue[slot] = av_frame_clone(fr);
                e->qpts[slot] = pts;
                e->qcount++;
            }
            pthread_mutex_unlock(&e->qlock);
            av_frame_unref(fr);
        }
        if (!p)
            break;
        av_packet_free(&p);
    }
    av_frame_free(&fr);
    e->decoderDone = 1;
    pthread_mutex_lock(&e->qlock);
    pthread_cond_broadcast(&e->qcond);
    pthread_mutex_unlock(&e->qlock);
    return NULL;
}

/* ---- Volume Boost ----
   Film and TV soundtracks sit around -26 dBFS RMS with peaks near full scale (about 17 dB
   of crest), 12-15 dB under music, so on a Mac's own speakers they sound quiet (user,
   2026-12-18 and again 2026-12-28: "much quieter than Sonora"). The boost is a plain gain
   in dB, followed by a look-ahead peak limiter: each sample is delayed LIM_N frames (4 ms)
   and the gain is brought down smoothly before a peak arrives, so loud moments are tamed,
   not clipped or squashed with a hard knee, and the whole mix can go well past what a plain
   gain allows. Ceiling 0.95 of full scale; recovers in about 70 ms. */
#define LIM_N 192

static void boost(lm_engine *e, int16_t *s, int count, double gainDb)
{
    const float g = (float)pow(10.0, gainDb / 20.0), ceil = 0.95f * 32767.0f;
    const float atk = 0.03f, rel = 0.0003f;
    float *dl = e->limDelay, *pk = e->limPeak, gain = e->limGain;
    int idx = e->limIdx, i, j;
    for (i = 0; i + 1 < count; i += 2) {
        float l = s[i] * g, r = s[i + 1] * g, p = fabsf(l) > fabsf(r) ? fabsf(l) : fabsf(r), m = 0, target, outl, outr;
        int o;
        /* the oldest frame leaves, the new one goes in */
        o = idx * 2;
        outl = dl[o]; outr = dl[o + 1];
        dl[o] = l; dl[o + 1] = r;
        pk[idx] = p;
        idx = idx + 1 == LIM_N ? 0 : idx + 1;
        for (j = 0; j < LIM_N; j++)                /* the loudest of what's about to play */
            if (pk[j] > m) m = pk[j];
        target = m > ceil ? ceil / m : 1.0f;
        gain += (target - gain) * (target < gain ? atk : rel);
        outl *= gain; outr *= gain;
        s[i] = (int16_t)(outl > 32767.0f ? 32767 : (outl < -32768.0f ? -32768 : lrintf(outl)));
        s[i + 1] = (int16_t)(outr > 32767.0f ? 32767 : (outr < -32768.0f ? -32768 : lrintf(outr)));
    }
    e->limIdx = idx;
    e->limGain = gain;
}

/* ---- AC3 passthrough (alpha) ----
   Each AC3 sync frame becomes one IEC 61937 burst of 1536 stereo 16-bit samples:
   Pa 0xF872, Pb 0x4E1F, Pc (data type 1 = AC3, bsmod in bits 8-10), Pd (payload bits),
   then the frame as 16-bit words, then zeros. A receiver on the optical out decodes it,
   if the Mac passes the samples unchanged (volume at full, output at 48 kHz). */
static int ac3FrameBytes(const uint8_t *b, int n)
{
    static const int kbps[19] = { 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384, 448, 512, 576, 640 };
    int fscod, code;
    if (n < 6 || b[0] != 0x0B || b[1] != 0x77)
        return 0;
    fscod = b[4] >> 6;
    code = b[4] & 0x3F;
    if (code / 2 >= 19)
        return 0;
    if (fscod == 0) return kbps[code / 2] * 4;                     /* 48 kHz: 2 words per kbps */
    if (fscod == 1) return (kbps[code / 2] * 1000 * 1536 / 44100 / 16 + (code & 1)) * 2;
    if (fscod == 2) return kbps[code / 2] * 6;
    return 0;
}

static void spdifPacket(lm_engine *e, AVPacket *p, AVStream *as)
{
    const uint8_t *b = p->data;
    int left = p->size;
    if (e->audioBasePts < 0)
        e->audioBasePts = p->pts == AV_NOPTS_VALUE ? e->opt.startAt : p->pts * av_q2d(as->time_base);
    while (left >= 6 && !e->quitting) {
        int fb = ac3FrameBytes(b, left), i;
        int16_t burst[1536 * 2];
        if (fb <= 0 || fb > left || fb > (int)sizeof burst - 8) {
            b++; left--;                                           /* hunt for the next sync word */
            continue;
        }
        memset(burst, 0, sizeof burst);
        burst[0] = (int16_t)0xF872;
        burst[1] = (int16_t)0x4E1F;
        burst[2] = (int16_t)(0x0001 | ((b[5] & 0x07) << 8));
        burst[3] = (int16_t)(fb * 8);
        for (i = 0; i < fb / 2; i++)
            burst[4 + i] = (int16_t)((b[2 * i] << 8) | b[2 * i + 1]);
        while (e->ringWrite - e->ringRead + 1536 * 2 > RING && !e->quitting)
            usleep(5000);
        for (i = 0; i < 1536 * 2; i++)
            e->ring[(e->ringWrite + i) % RING] = burst[i];
        e->ringWrite += 1536 * 2;
        b += fb;
        left -= fb;
    }
}

static void *audioMain(void *arg)
{
    lm_engine *e = arg;
    AVFrame *fr = av_frame_alloc();
    AVStream *as = e->fmt->streams[e->ai];
    int16_t *abuf = NULL;
    int abufcap = 0;
    raisePriority(30);
    for (;;) {
        AVPacket *p = pq_get(e, &e->apq);
        if (!p || e->quitting) {
            av_packet_free(&p);
            break;
        }
        if (e->spdif) {
            spdifPacket(e, p, as);
            av_packet_free(&p);
            continue;
        }
        if (avcodec_send_packet(e->actx, p) >= 0) {
            while (avcodec_receive_frame(e->actx, fr) >= 0) {
                int n = swr_get_out_samples(e->swr, fr->nb_samples), got, i;
                if (n * 2 > abufcap) {
                    abufcap = n * 2;
                    abuf = realloc(abuf, abufcap * 2);
                }
                got = swr_convert(e->swr, (uint8_t **)&abuf, n, (const uint8_t **)fr->extended_data, fr->nb_samples);
                if (e->opt.boostDb > 0.01 && got > 0)
                    boost(e, abuf, got * 2, e->opt.boostDb);
                {   /* loudness for the stats: RMS and peak of the 16-bit samples (after the boost) */
                    int s;
                    for (s = 0; s < got * 2; s += 4) {
                        int v = abuf[s] < 0 ? -abuf[s] : abuf[s];
                        e->audioSq += (double)abuf[s] * abuf[s];
                        e->winSq += (double)abuf[s] * abuf[s];
                        if (v > e->audioPeak) e->audioPeak = v;
                        if (v > e->winPeak) e->winPeak = v;
                    }
                    e->audioN += got > 0 ? (got * 2 + 3) / 4 : 0;
                    e->winN += got > 0 ? (got * 2 + 3) / 4 : 0;
                }
                if (e->audioBasePts < 0) {
                    int64_t ts = fr->best_effort_timestamp;
                    e->audioBasePts = ts == AV_NOPTS_VALUE ? e->opt.startAt : ts * av_q2d(as->time_base);
                }
                while (got > 0 && e->ringWrite - e->ringRead + got * 2 > RING && !e->quitting)
                    usleep(5000);
                for (i = 0; i < got * 2; i++)
                    e->ring[(e->ringWrite + i) % RING] = abuf[i];
                if (got > 0)
                    e->ringWrite += got * 2;
                av_frame_unref(fr);
            }
        }
        av_packet_free(&p);
    }
    free(abuf);
    av_frame_free(&fr);
    return NULL;
}

static void *readerMain(void *arg)
{
    lm_engine *e = arg;
    raisePriority(20);
    while (!e->quitting) {
        AVPacket *p = av_packet_alloc();
        if (av_read_frame(e->fmt, p) < 0) {
            av_packet_free(&p);
            break;
        }
        if (p->stream_index == e->vi)
            pq_put(e, &e->vpq, p);
        else if (e->haveAudio && p->stream_index == e->ai)
            pq_put(e, &e->apq, p);
        else
            av_packet_free(&p);
    }
    pq_put(e, &e->vpq, NULL);
    pq_put(e, &e->apq, NULL);
    return NULL;
}

/* start the clock once a few frames and half a second of sound are ready */
static void *starterMain(void *arg)
{
    lm_engine *e = arg;
    while (!e->quitting) {
        int frames;
        pthread_mutex_lock(&e->qlock);
        frames = e->qcount;
        pthread_mutex_unlock(&e->qlock);
        if ((frames >= 3 && (!e->haveAudio || e->ringWrite - e->ringRead >= RATE)) || e->decoderDone)
            break;
        usleep(10000);
    }
    if (e->quitting)
        return NULL;
    e->startHost = hostSeconds();
    e->startCpu = cpuSeconds();
    if (e->haveAudio && !startAudio(e))
        e->haveAudio = 0;                      /* no output device: run on the host clock */
    if (!e->haveAudio) {
        double first = e->qcount ? e->qpts[e->qhead] : e->opt.startAt;
        e->clockStartHost = hostSeconds() - first;
    }
    e->started = 1;
    if (e->paused && e->outOpen)
        AudioOutputUnitStop(e->out);
    return NULL;
}

/* ---- the custom input ---- */

static int avioRead(void *opaque, uint8_t *buf, int size)
{
    lm_engine *e = opaque;
    int n;
    if (e->quitting)
        return AVERROR_EOF;
    n = e->read(e->opaque, buf, size);
    return n > 0 ? n : (n == 0 ? AVERROR_EOF : AVERROR(EIO));
}

lm_engine *lm_engine_open(lm_read_fn read, void *opaque, const char *formatName, const lm_engine_options *opt)
{
    lm_engine *e = calloc(1, sizeof *e);
    const AVInputFormat *ifmt = formatName ? av_find_input_format(formatName) : NULL;
    unsigned char *iobuf = av_malloc(65536);
    AVStream *st;
    const AVCodec *c;
    int ncpu = 1;
    size_t len = sizeof ncpu;
    e->read = read;
    e->opaque = opaque;
    if (opt)
        e->opt = *opt;
        e->limGain = 1.0f;
    e->audioBasePts = -1;
    pthread_mutex_init(&e->qlock, NULL);
    pthread_cond_init(&e->qcond, NULL);
    pq_init(&e->vpq, 900);
    pq_init(&e->apq, 3000);
    e->avio = avio_alloc_context(iobuf, 65536, 0, e, avioRead, NULL, NULL);
    e->fmt = avformat_alloc_context();
    e->fmt->pb = e->avio;
    e->fmt->flags |= AVFMT_FLAG_CUSTOM_IO;
    if (avformat_open_input(&e->fmt, NULL, ifmt, NULL) < 0 || avformat_find_stream_info(e->fmt, NULL) < 0)
        goto fail;
    e->vi = av_find_best_stream(e->fmt, AVMEDIA_TYPE_VIDEO, -1, -1, NULL, 0);
    e->ai = av_find_best_stream(e->fmt, AVMEDIA_TYPE_AUDIO, -1, e->vi, NULL, 0);
    if (e->vi < 0)
        goto fail;
    st = e->fmt->streams[e->vi];
    c = avcodec_find_decoder(st->codecpar->codec_id);
    if (!c)
        goto fail;
    sysctlbyname("hw.ncpu", &ncpu, &len, NULL, 0);
    e->vctx = avcodec_alloc_context3(c);
    avcodec_parameters_to_context(e->vctx, st->codecpar);
    e->vctx->pkt_timebase = st->time_base;
    e->vctx->thread_count = e->opt.threads > 0 ? e->opt.threads : (ncpu > 0 ? ncpu : 1);
    e->vctx->thread_type = FF_THREAD_FRAME;
    if (e->opt.skipLoopFilter == 1)
        e->vctx->skip_loop_filter = AVDISCARD_NONREF;
    else if (e->opt.skipLoopFilter == 2)
        e->vctx->skip_loop_filter = AVDISCARD_ALL;
    if (avcodec_open2(e->vctx, c, NULL) < 0)
        goto fail;
    e->w = e->vctx->width;
    e->h = e->vctx->height;
    e->hd = e->h > 576;
    e->fps = av_q2d(st->avg_frame_rate) > 0 ? av_q2d(st->avg_frame_rate) : 24;
    {
        AVRational sar = st->sample_aspect_ratio.num ? st->sample_aspect_ratio : e->vctx->sample_aspect_ratio;
        if (!sar.num)
            sar = (AVRational){ 1, 1 };
        e->aspect = e->h ? (double)e->w * sar.num / sar.den / e->h : 16.0 / 9;
    }
    if (e->ai >= 0) {
        AVStream *as = e->fmt->streams[e->ai];
        const AVCodec *ac = avcodec_find_decoder(as->codecpar->codec_id);
        AVChannelLayout stereo = AV_CHANNEL_LAYOUT_STEREO;
        if (ac && e->opt.passthrough && as->codecpar->codec_id == AV_CODEC_ID_AC3 && as->codecpar->sample_rate == RATE) {
            e->actx = avcodec_alloc_context3(ac);      /* kept only for its codec id (the log) */
            avcodec_parameters_to_context(e->actx, as->codecpar);
            e->spdif = 1;
            e->haveAudio = 1;
            fprintf(stderr, "Lumina engine: AC3 passthrough (IEC 61937 over PCM)\n");
        } else if (ac) {
            e->actx = avcodec_alloc_context3(ac);
            avcodec_parameters_to_context(e->actx, as->codecpar);
            e->actx->pkt_timebase = as->time_base;
            if (avcodec_open2(e->actx, ac, NULL) < 0 ||
                swr_alloc_set_opts2(&e->swr, &stereo, AV_SAMPLE_FMT_S16, RATE,
                                    &e->actx->ch_layout, e->actx->sample_fmt, e->actx->sample_rate, 0, NULL) < 0 ||
                swr_init(e->swr) < 0)
                avcodec_free_context(&e->actx);
            else
                e->haveAudio = 1;
        }
    }
    fprintf(stderr, "Lumina engine: %s %s %dx%d %.3f fps, %d threads, loop filter %s; audio %s\n",
            avcodec_get_name(e->vctx->codec_id),
            avcodec_profile_name(e->vctx->codec_id, e->vctx->profile) ? avcodec_profile_name(e->vctx->codec_id, e->vctx->profile) : "",
            e->w, e->h, e->fps, e->vctx->thread_count,
            e->opt.skipLoopFilter == 2 ? "skipped" : (e->opt.skipLoopFilter == 1 ? "skipped on non-ref" : "on"),
            e->haveAudio ? avcodec_get_name(e->actx->codec_id) : "none");
    return e;
fail:
    fprintf(stderr, "Lumina engine: can't open the stream\n");
    lm_engine_close(e);
    return NULL;
}

void lm_engine_start(lm_engine *e)
{
    if (!e || e->readerUp)
        return;
    pthread_create(&e->video, NULL, videoMain, e);
    e->videoUp = 1;
    if (e->haveAudio) {
        pthread_create(&e->audio, NULL, audioMain, e);
        e->audioUp = 1;
    }
    pthread_create(&e->reader, NULL, readerMain, e);
    e->readerUp = 1;
    pthread_create(&e->starter, NULL, starterMain, e);
    e->starterUp = 1;
}

void lm_engine_pause(lm_engine *e, int paused)
{
    if (!e || e->paused == paused)
        return;
    if (paused)
        e->pausedAt = hostSeconds();
    else if (!e->haveAudio && e->started)
        e->clockStartHost += hostSeconds() - e->pausedAt;
    e->paused = paused;
    /* The sound output keeps running through a pause (the render callback plays silence).
       Stopping and starting it made outputs that mute or fade in on a new stream (USB and
       HDMI speakers, receivers) come back quieter after every pause (user, 2026-12-28:
       "the volume seems to drop after a pause"). */
}

int lm_engine_paused(lm_engine *e) { return e && e->paused; }
int lm_engine_started(lm_engine *e) { return e && e->started; }
int lm_engine_finished(lm_engine *e) { return e && e->ended; }
int lm_engine_buffering(lm_engine *e)
{
    return e && e->started && !e->paused && !e->decoderDone && e->haveAudio && e->ringWrite - e->ringRead < 4096;
}

AVFrame *lm_engine_take_frame(lm_engine *e, double *ptsOut)
{
    double clock = lm_engine_clock(e), frameDur = 1.0 / (e->fps > 0 ? e->fps : 24);
    AVFrame *pick = NULL;
    double pickPts = 0;
    if (clock < 0)
        return NULL;
    pthread_mutex_lock(&e->qlock);
    while (e->qcount > 0 && e->qpts[e->qhead] <= clock + frameDur / 2) {
        if (pick) {
            av_frame_free(&pick);
            e->dropped++;
        }
        pick = e->queue[e->qhead];
        pickPts = e->qpts[e->qhead];
        e->qhead = (e->qhead + 1) % QMAX;
        e->qcount--;
    }
    if (pick)
        pthread_cond_signal(&e->qcond);
    if (e->decoderDone && e->qcount == 0 && !pick)
        e->ended = 1;
    pthread_mutex_unlock(&e->qlock);
    if (pick && pickPts < clock - LATE && hostSeconds() - e->lastShown < 0.25) {
        av_frame_free(&pick);                 /* too late to be worth showing: stay in sync */
        e->dropped++;
        e->late++;
        return NULL;
    }
    if (pick) {
        e->shown++;
        e->lastShown = hostSeconds();
        if (ptsOut)
            *ptsOut = pickPts;
    }
    return pick;
}

int lm_engine_width(lm_engine *e) { return e->w; }
int lm_engine_height(lm_engine *e) { return e->h; }
double lm_engine_fps(lm_engine *e) { return e->fps; }
double lm_engine_aspect(lm_engine *e) { return e->aspect; }
int lm_engine_is_hd(lm_engine *e) { return e->hd; }
int lm_engine_has_audio(lm_engine *e) { return e->haveAudio; }

void lm_engine_stats(lm_engine *e, char *buf, int size)
{
    double wall = e->startHost > 0 ? hostSeconds() - e->startHost : 0, cpu = e->startHost > 0 ? cpuSeconds() - e->startCpu : 0;
    long total = e->shown + e->dropped;
    double rms = e->audioN ? sqrt(e->audioSq / e->audioN) : 0, wrms = e->winN ? sqrt(e->winSq / e->winN) : 0;
    snprintf(buf, size, "shown=%ld dropped=%ld (%.1f%%, %ld late) skip-changes=%ld underruns=%ld cpu=%.0f%% over %.0fs audio rms %.1f dBFS peak %.1f dBFS, since the last line rms %.1f peak %.1f boost +%.0f dB%s",
             e->shown, e->dropped, total ? 100.0 * e->dropped / total : 0, e->late, e->skipModes, e->underruns,
             wall > 0 ? 100 * cpu / wall : 0, wall,
             rms > 0 ? 20 * log10(rms / 32768.0) : -99.0, e->audioPeak > 0 ? 20 * log10(e->audioPeak / 32768.0) : -99.0,
             wrms > 0 ? 20 * log10(wrms / 32768.0) : -99.0, e->winPeak > 0 ? 20 * log10(e->winPeak / 32768.0) : -99.0,
             e->opt.boostDb, e->paused ? ", paused" : "");
    e->winSq = 0; e->winN = 0; e->winPeak = 0;
}

void lm_engine_close(lm_engine *e)
{
    int i;
    if (!e)
        return;
    e->quitting = 1;
    pq_wake(&e->vpq);
    pq_wake(&e->apq);
    pthread_mutex_lock(&e->qlock);
    pthread_cond_broadcast(&e->qcond);
    pthread_mutex_unlock(&e->qlock);
    if (e->outOpen) {
        AudioOutputUnitStop(e->out);
        AudioUnitUninitialize(e->out);
        CloseComponent(e->out);
    }
    if (e->starterUp) pthread_join(e->starter, NULL);
    if (e->readerUp) pthread_join(e->reader, NULL);
    if (e->videoUp) pthread_join(e->video, NULL);
    if (e->audioUp) pthread_join(e->audio, NULL);
    for (i = 0; i < e->qcount; i++)
        av_frame_free(&e->queue[(e->qhead + i) % QMAX]);
    pq_free(&e->vpq);
    pq_free(&e->apq);
    if (e->vctx) avcodec_free_context(&e->vctx);
    if (e->actx) avcodec_free_context(&e->actx);
    if (e->swr) swr_free(&e->swr);
    if (e->fmt) avformat_close_input(&e->fmt);
    if (e->avio) {
        av_freep(&e->avio->buffer);
        avio_context_free(&e->avio);
    }
    pthread_mutex_destroy(&e->qlock);
    pthread_cond_destroy(&e->qcond);
    free(e);
}
