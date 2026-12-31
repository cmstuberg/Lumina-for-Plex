#import "LMPlayback.h"
#import "LMGPU.h"
#import "LMLibrary.h"
#include <CommonCrypto/CommonCryptor.h>
#include <sys/sysctl.h>

#define AHEAD_BYTES   (24 * 1024 * 1024)   /* downloaded ahead of the engine at most */
#define KEEP_BEHIND   (4 * 1024 * 1024)    /* consumed bytes kept before trimming */

/* Settings > Audio > Audio Boost: the server raises the level (100 is none) */
static NSString *audioBoost(void)
{
    /* measured 2026-12-15: a 5.1 show mixed down by the server played at -33 dBFS RMS
       against -26 for a stereo one; 200 brings it to -26 (the server's most: 300 is the
       same); stereo sources aren't changed by it. On unless Settings turns it off. */
    NSString *v = [[NSUserDefaults standardUserDefaults] stringForKey:@"LMAudioBoost"];
    return [v intValue] >= 100 ? v : @"200";
}

static int subtitleSize(void)
{
    int v = (int)[[NSUserDefaults standardUserDefaults] integerForKey:@"LMSubtitleSize"];
    return v > 0 ? v : 100;
}

static NSString *str(id v) { return [v isKindOfClass:[NSString class]] ? v : ([v respondsToSelector:@selector(stringValue)] ? [v stringValue] : nil); }

/* ---- qualities ---- */

static NSDictionary *qual(NSString *title, int w, int h, int kbps, int skip)
{
    return [NSDictionary dictionaryWithObjectsAndKeys:title, @"title", [NSNumber numberWithInt:w], @"w",
            [NSNumber numberWithInt:h], @"h", [NSNumber numberWithInt:kbps], @"kbps", [NSNumber numberWithInt:skip], @"skip", nil];
}

NSArray *LMQualityChoices(void)
{
    return [NSArray arrayWithObjects:
            qual(@"1080p, 12 Mbps", 1920, 1080, 12000, 0),
            qual(@"1080p, 8 Mbps", 1920, 1080, 8000, 0),
            qual(@"720p, 4 Mbps", 1280, 720, 4000, 0),
            qual(@"720p, 4 Mbps (faster decoding)", 1280, 720, 4000, 2),
            qual(@"540p, 3 Mbps", 960, 540, 3000, 0),
            qual(@"540p, 2 Mbps", 960, 540, 2000, 0),
            qual(@"540p, 2 Mbps (faster decoding)", 960, 540, 2000, 2),
            qual(@"480p, 1.5 Mbps", 854, 480, 1500, 2),
            qual(@"360p, 1 Mbps", 640, 360, 1000, 2), nil];
}

/* From the slice 0 benchmarks (lumina/bench/results): a G5 plays 1080p; a dual G4
   (Cube 2x1.3) 540p with the loop filter on; 1.5-1.67 GHz single G4s 540p, 30 fps TV
   needing the filter skipped; a 1 GHz G4 480p. */
static NSDictionary *cpuRecommendedQuality(void)
{
    int ncpu = 1, mhz = 0;
    unsigned long long hz64 = 0;
    unsigned int hz32 = 0;
    size_t len = sizeof ncpu;
    sysctlbyname("hw.ncpu", &ncpu, &len, NULL, 0);
    len = sizeof hz64;
    if (sysctlbyname("hw.cpufrequency", &hz64, &len, NULL, 0) == 0 && len == sizeof hz64)
        mhz = (int)(hz64 / 1000000);
    else {
        len = sizeof hz32;
        if (sysctlbyname("hw.cpufrequency", &hz32, &len, NULL, 0) == 0)
            mhz = (int)(hz32 / 1000000);
    }
#ifdef PPC_SLICE
    if (!strcmp(PPC_SLICE, "g5"))
        return qual(@"1080p, 8 Mbps", 1920, 1080, 8000, 0);
#endif
    if (ncpu >= 2 && mhz >= 1000)
        return qual(@"540p, 2 Mbps", 960, 540, 2000, 0);
    if (mhz >= 1250)
        return qual(@"540p, 2 Mbps (faster decoding)", 960, 540, 2000, 2);
    if (mhz >= 900)
        return qual(@"480p, 1.5 Mbps", 854, 480, 1500, 2);
    return qual(@"360p, 1 Mbps", 640, 360, 1000, 2);
}

/* the CPU's suggestion, held to what the graphics chip takes (LMGPU): tier C (Rage 128 class) gets 480p at most,
   a chip with small textures nothing its textures can't hold */
NSDictionary *LMRecommendedQuality(void)
{
    NSDictionary *q = cpuRecommendedQuality();
    int cap = LMGPUProbe()->maxVideoHeight, h = [[q objectForKey:@"h"] intValue], kbps = [[q objectForKey:@"kbps"] intValue];
    if (cap > 0 && h > cap) {
        NSEnumerator *e = [LMQualityChoices() objectEnumerator];
        NSDictionary *c, *pick = nil;
        while ((c = [e nextObject]))
            if ([[c objectForKey:@"h"] intValue] <= cap && [[c objectForKey:@"kbps"] intValue] <= kbps) {
                pick = c;
                break;
            }
        if (pick)
            return pick;
    }
    return q;
}

BOOL LMPassthroughOn(void)
{
    return [[[NSUserDefaults standardUserDefaults] stringForKey:@"LMPassthrough"] isEqual:@"On"];
}

BOOL LMFrameRateCapped(void)
{
    NSString *v = [[NSUserDefaults standardUserDefaults] stringForKey:@"LMFrameRate"];
    return !v || ![v isEqual:@"Original"];
}

NSDictionary *LMChosenQuality(void)
{
    NSDictionary *q = [[NSUserDefaults standardUserDefaults] dictionaryForKey:@"LMQuality"];
    return q ? q : LMRecommendedQuality();
}

void LMSetChosenQuality(NSDictionary *q)
{
    if (q)
        [[NSUserDefaults standardUserDefaults] setObject:q forKey:@"LMQuality"];
    else
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"LMQuality"];
}

LMQuality LMQualityFrom(NSDictionary *q)
{
    LMQuality r;
    r.width = [[q objectForKey:@"w"] intValue];
    r.height = [[q objectForKey:@"h"] intValue];
    r.kbps = [[q objectForKey:@"kbps"] intValue];
    r.skipLoopFilter = [[q objectForKey:@"skip"] intValue];
    return r;
}

/* ---- the stream ---- */

@implementation LMStream

- (id)initWithClient:(PKClient *)c playlist:(NSString *)url
{
    if ((self = [super init])) {
        client = [c retain];
        playlist = [url copy];
        data = [[NSMutableData alloc] init];
        cond = [[NSCondition alloc] init];
    }
    return self;
}

- (void)dealloc
{
    [client release]; [playlist release]; [data release]; [cond release]; [error release];
    [super dealloc];
}

- (NSString *)error { return error; }
- (NSDictionary *)headersFor:(NSString *)url { return [client headers]; }   /* your server: its headers */

- (void)fail:(NSString *)why
{
    [cond lock];
    if (!error)
        error = [why copy];
    eof = YES;
    [cond broadcast];
    [cond unlock];
}

- (NSData *)get:(NSString *)url tries:(int)tries
{
    int i;
    for (i = 0; i < tries && !cancelled; i++) {
        PKHTTPOptions opt;
        PKHTTPResponse *r;
        memset(&opt, 0, sizeof opt);
        opt.timeout = 60;
        opt.cancel = (volatile int *)&cancelled;
        r = PKHTTPPerform(@"GET", url, [self headersFor:url], nil, &opt);
        if ([r ok] && [[r data] length])
            return [r data];
        usleep(500000);            /* not encoded yet (empty), or the playlist isn't up yet (404) */
    }
    return nil;
}

- (void)fetchThread
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSData *pl = [self get:playlist tries:120];
    NSString *text, *base = [playlist substringToIndex:[playlist rangeOfString:@"/" options:NSBackwardsSearch].location + 1];
    NSMutableArray *segs = [NSMutableArray array];
    NSArray *lines;
    double startAt = 0, t = 0;
    unsigned i;
    int first = -1;
    if (!pl) {
        [self fail:@"The server didn't start the stream"];
        [pool release];
        return;
    }
    text = [[[NSString alloc] initWithData:pl encoding:NSUTF8StringEncoding] autorelease];
    lines = [[text stringByReplacingOccurrencesOfString:@"\r" withString:@""] componentsSeparatedByString:@"\n"];
    /* the playlist covers the whole item; EXT-X-START marks where the transcode starts */
    for (i = 0; i < [lines count]; i++) {
        NSString *l = [lines objectAtIndex:i];
        if ([l hasPrefix:@"#EXT-X-START:TIME-OFFSET="])
            startAt = [[l substringFromIndex:25] doubleValue];
        else if ([l hasPrefix:@"#EXTINF:"] && i + 1 < [lines count]) {
            double d = [[l substringFromIndex:8] doubleValue];
            NSString *name = [lines objectAtIndex:i + 1];
            if ([name length] && ![name hasPrefix:@"#"]) {
                if (first < 0 && t + d > startAt)
                    first = (int)[segs count];
                [segs addObject:name];
                t += d;
            }
        }
    }
    if (first < 0)
        first = 0;
    {
        double at = 0;
        int j;
        NSArray *ex = [lines filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF BEGINSWITH '#EXTINF'"]];
        for (j = 0; j < first && j < (int)[ex count]; j++)
            at += [[[ex objectAtIndex:j] substringFromIndex:8] doubleValue];
        NSLog(@"Lumina: playlist: start %.2f, %lu segments, first %d (%@) at %.2f s", startAt, (unsigned long)[segs count], first,
              first < (int)[segs count] ? [segs objectAtIndex:first] : @"-", at);
    }
    for (i = first; i < [segs count] && !cancelled; i++) {
        NSAutoreleasePool *p2 = [[NSAutoreleasePool alloc] init];
        NSString *name = [segs objectAtIndex:i];
        NSData *seg = [self get:[name hasPrefix:@"http"] ? name : [base stringByAppendingString:name] tries:240];
        if (!seg) {
            if (!cancelled)
                [self fail:@"A part of the stream never arrived"];
            [p2 release];
            break;
        }
        [cond lock];
        while ([data length] - readPos > AHEAD_BYTES && !cancelled)
            [cond wait];
        [data appendData:seg];
        [cond broadcast];
        [cond unlock];
        [p2 release];
    }
    [cond lock];
    eof = YES;
    [cond broadcast];
    [cond unlock];
    [pool release];
}

- (void)start
{
    [NSThread detachNewThreadSelector:@selector(fetchThread) toTarget:self withObject:nil];
}

- (void)cancel
{
    [cond lock];
    cancelled = YES;
    eof = YES;
    [cond broadcast];
    [cond unlock];
}

- (int)read:(uint8_t *)buf size:(int)size
{
    int n;
    [cond lock];
    while ([data length] == readPos && !eof && !cancelled)
        [cond wait];
    if (cancelled || ([data length] == readPos && eof)) {
        [cond unlock];
        return error && !cancelled ? -1 : 0;
    }
    n = MIN(size, (int)([data length] - readPos));
    memcpy(buf, (const char *)[data bytes] + readPos, n);
    readPos += n;
    if (readPos > KEEP_BEHIND) {        /* drop what's been read */
        [data replaceBytesInRange:NSMakeRange(0, readPos) withBytes:NULL length:0];
        readPos = 0;
    }
    [cond broadcast];
    [cond unlock];
    return n;
}
@end

/* ---- live channels ---- */

@implementation LMLiveStream

- (id)initWithURL:(NSString *)masterURL plexHeaders:(NSDictionary *)h maxKbps:(int)kbps maxHeight:(int)height
{
    if ((self = [super initWithClient:nil playlist:masterURL])) {
        master = [masterURL copy];
        plexHeaders = [h retain];
        maxKbps = kbps;
        maxHeight = height;
    }
    return self;
}

- (void)dealloc { [master release]; [plexHeaders release]; [super dealloc]; }

- (NSDictionary *)headersFor:(NSString *)url
{
    NSString *host = [[NSURL URLWithString:url] host];
    return [host hasSuffix:@"plex.tv"] ? plexHeaders : [NSDictionary dictionary];
}

static NSString *absoluteURL(NSString *ref, NSString *base)
{
    if ([ref hasPrefix:@"http://"] || [ref hasPrefix:@"https://"])
        return ref;
    return [[NSURL URLWithString:ref relativeToURL:[NSURL URLWithString:base]] absoluteString];
}

static NSString *attr(NSString *line, NSString *name)
{
    NSRange r = [line rangeOfString:[name stringByAppendingString:@"="]];
    NSString *rest;
    if (r.location == NSNotFound)
        return nil;
    rest = [line substringFromIndex:NSMaxRange(r)];
    if ([rest hasPrefix:@"\""]) {
        NSRange q = [rest rangeOfString:@"\"" options:0 range:NSMakeRange(1, [rest length] - 1)];
        return q.location == NSNotFound ? [rest substringFromIndex:1] : [rest substringWithRange:NSMakeRange(1, q.location - 1)];
    }
    r = [rest rangeOfString:@","];
    return r.location == NSNotFound ? rest : [rest substringToIndex:r.location];
}

/* the variant: the richest within the limits, else the smallest */
- (NSString *)pickVariant:(NSString *)text base:(NSString *)base
{
    NSArray *lines = [[text stringByReplacingOccurrencesOfString:@"\r" withString:@""] componentsSeparatedByString:@"\n"];
    NSString *best = nil, *smallest = nil;
    double bestBw = -1, smallBw = 1e12;
    unsigned i;
    for (i = 0; i + 1 < [lines count]; i++) {
        NSString *l = [lines objectAtIndex:i], *res;
        double bw;
        int h = 0;
        if (![l hasPrefix:@"#EXT-X-STREAM-INF"])
            continue;
        bw = [attr(l, @"BANDWIDTH") doubleValue];
        res = attr(l, @"RESOLUTION");
        if (res && [res rangeOfString:@"x"].location != NSNotFound)
            h = [[res substringFromIndex:[res rangeOfString:@"x"].location + 1] intValue];
        if (bw < smallBw) { smallBw = bw; smallest = [lines objectAtIndex:i + 1]; }
        if (bw <= maxKbps * 1000.0 * 1.2 && (!h || h <= maxHeight) && bw > bestBw) { bestBw = bw; best = [lines objectAtIndex:i + 1]; }
    }
    if (!best) best = smallest;
    NSLog(@"Lumina: live variant %.0f kb/s", (best == smallest && bestBw < 0 ? smallBw : bestBw) / 1000);
    return best ? absoluteURL([best stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]], base) : nil;
}

- (NSData *)decrypt:(NSData *)seg key:(NSData *)key iv:(NSData *)iv
{
    NSMutableData *out = [NSMutableData dataWithLength:[seg length] + kCCBlockSizeAES128];
    size_t moved = 0;
    if (CCCrypt(kCCDecrypt, kCCAlgorithmAES128, kCCOptionPKCS7Padding, [key bytes], kCCKeySizeAES128, [iv bytes],
                [seg bytes], [seg length], [out mutableBytes], [out length], &moved) != kCCSuccess)
        return nil;
    [out setLength:moved];
    return out;
}

static NSData *hexIV(NSString *s)
{
    unsigned char b[16];
    int i;
    memset(b, 0, sizeof b);
    if ([s hasPrefix:@"0x"] || [s hasPrefix:@"0X"])
        s = [s substringFromIndex:2];
    if ([s length] > 32)
        s = [s substringFromIndex:[s length] - 32];
    while ([s length] < 32)
        s = [@"0" stringByAppendingString:s];             /* right-aligned in 16 bytes */
    for (i = 0; i < 16; i++) {
        unsigned v = 0;
        sscanf([[s substringWithRange:NSMakeRange(2 * i, 2)] UTF8String], "%2x", &v);
        b[i] = (unsigned char)v;
    }
    return [NSData dataWithBytes:b length:16];
}

- (void)append:(NSData *)seg
{
    [cond lock];
    while ([data length] - readPos > AHEAD_BYTES && !cancelled)
        [cond wait];
    [data appendData:seg];
    [cond broadcast];
    [cond unlock];
}

- (void)fetchThread
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSData *m = [self get:master tries:4];
    NSString *text = m ? [[[NSString alloc] initWithData:m encoding:NSUTF8StringEncoding] autorelease] : nil;
    NSString *media = master;
    NSMutableDictionary *keys = [NSMutableDictionary dictionary];
    long long next = -1;
    int misses = 0;
    if (!text) {
        [self fail:@"The channel didn't answer"];
        [pool release];
        return;
    }
    if ([text rangeOfString:@"#EXT-X-STREAM-INF"].location != NSNotFound)
        media = [self pickVariant:text base:master];
    while (!cancelled && media) {
        NSAutoreleasePool *p2 = [[NSAutoreleasePool alloc] init];
        NSData *pl = [self get:media tries:6];
        NSArray *lines;
        long long seq = 0;
        double target = 6;
        BOOL ended = NO;
        NSString *keyURI = nil, *ivHex = nil;
        NSMutableArray *segs = [NSMutableArray array];          /* [seq, url, keyURI, iv] */
        unsigned i;
        int fresh = 0;
        if (!pl) {
            if (++misses < 5 && !cancelled) {       /* a hiccup: try again in a moment */
                [p2 release];
                sleep(2);
                continue;
            }
            [self fail:@"The channel stopped answering"];
            [p2 release];
            break;
        }
        misses = 0;
        lines = [[[[[NSString alloc] initWithData:pl encoding:NSUTF8StringEncoding] autorelease]
                  stringByReplacingOccurrencesOfString:@"\r" withString:@""] componentsSeparatedByString:@"\n"];
        for (i = 0; i < [lines count]; i++) {
            NSString *l = [lines objectAtIndex:i];
            if ([l hasPrefix:@"#EXT-X-MEDIA-SEQUENCE:"]) seq = [[l substringFromIndex:22] longLongValue];
            else if ([l hasPrefix:@"#EXT-X-TARGETDURATION:"]) target = [[l substringFromIndex:22] doubleValue];
            else if ([l hasPrefix:@"#EXT-X-ENDLIST"]) ended = YES;
            else if ([l hasPrefix:@"#EXT-X-KEY:"]) {
                NSString *method = attr(l, @"METHOD");
                keyURI = [method isEqual:@"AES-128"] ? absoluteURL(attr(l, @"URI"), media) : nil;
                ivHex = attr(l, @"IV");
            } else if ([l length] && ![l hasPrefix:@"#"]) {
                [segs addObject:[NSArray arrayWithObjects:[NSNumber numberWithLongLong:seq + [segs count]], absoluteURL(l, media),
                                 keyURI ? keyURI : @"", ivHex ? ivHex : @"", nil]];
            }
        }
        if (next < 0)          /* start 6 segments (~36 s) behind the live edge: a cushion for a slow
                                  segment (3 behind ran dry and stalled in a test) */
            next = [segs count] > 6 ? [[[segs objectAtIndex:[segs count] - 6] objectAtIndex:0] longLongValue] : seq;
        for (i = 0; i < [segs count] && !cancelled; i++) {
            NSArray *sg = [segs objectAtIndex:i];
            long long n = [[sg objectAtIndex:0] longLongValue];
            NSData *seg;
            if (n < next)
                continue;
            seg = [self get:[sg objectAtIndex:1] tries:3];
            next = n + 1;
            if (!seg)
                continue;                                     /* a missing segment: go on with the next */
            if ([[sg objectAtIndex:2] length]) {
                NSString *ku = [sg objectAtIndex:2];
                NSData *key = [keys objectForKey:ku], *iv;
                if (!key && (key = [self get:ku tries:3]))
                    [keys setObject:key forKey:ku];
                if ([[sg objectAtIndex:3] length])
                    iv = hexIV([sg objectAtIndex:3]);
                else {
                    unsigned char b[16];
                    int k;
                    memset(b, 0, 16);
                    for (k = 0; k < 8; k++)
                        b[15 - k] = (unsigned char)((n >> (8 * k)) & 0xff);
                    iv = [NSData dataWithBytes:b length:16];
                }
                seg = key ? [self decrypt:seg key:key iv:iv] : nil;
                if (!seg)
                    continue;
            }
            [self append:seg];
            fresh++;
        }
        {
            static int logged;
            if (logged++ < 12)
                NSLog(@"Lumina: live playlist: seq %lld..%lld, next %lld, %d new, target %.0f s, buffered %lu KB",
                      seq, seq + (long long)[segs count] - 1, next, fresh, target, (unsigned long)(([data length] - readPos) / 1024));
        }
        [p2 release];
        if (ended)
            break;
        if (!fresh && !cancelled)
            usleep((useconds_t)(MAX(1.0, target / 2) * 1000000));   /* nothing new yet: read the playlist again soon */
    }
    [cond lock];
    eof = YES;
    [cond broadcast];
    [cond unlock];
    [pool release];
}
@end


/* ---- the session ---- */

@implementation LMPlayback

- (id)initWithEntry:(LMEntry *)e quality:(LMQuality)q
{
    if ((self = [super init])) {
        CFUUIDRef u = CFUUIDCreate(NULL);
        entry = [e retain];
        quality = q;
        session = [[[(NSString *)CFUUIDCreateString(NULL, u) autorelease] lowercaseString] copy];
        CFRelease(u);
        lastReport = -100;
    }
    return self;
}

- (void)dealloc
{
    [entry release]; [session release]; [stream release]; [lastState release]; [streams release];
    [super dealloc];
}

- (LMEntry *)entry { return entry; }
- (LMQuality)quality { return quality; }
- (double)offset { return offset; }
- (double)duration { return [[entry item] number:@"duration"] / 1000.0; }
- (PKClient *)client { return [[entry server] client]; }

/* Lumina's client profile: H.264 + AAC in MPEG-TS over HLS, stereo (the server converts
   anything else; measured on PMS 1.43: only H.264 encodes) */
- (NSDictionary *)headers
{
    NSMutableDictionary *h = [NSMutableDictionary dictionaryWithDictionary:[[self client] headers]];
    [h setObject:@"Generic" forKey:@"X-Plex-Platform"];
    [h setObject:session forKey:@"X-Plex-Session-Identifier"];
    NSString *profile = @"add-transcode-target(type=videoProfile&context=streaming&protocol=hls&container=mpegts&videoCodec=h264&audioCodec=aac)"
                         "+add-transcode-target-audio-codec(type=videoProfile&context=streaming&protocol=hls&audioCodec=aac)"
                         "+add-limitation(scope=videoAudioCodec&scopeName=*&type=upperBound&name=audio.channels&value=2)";
    /* 60 fps sources (SNL, sports) at 30: half the frames to decode for the same bitrate.
       Measured 2026-12-14: SNL 1080p60 at 540p gave 600 frames per 10 s, 300 with this;
       the Cube had been decoding 60 and dropping ~30 of them a second at 165% CPU. */
    if (LMPassthroughOn())               /* AC3 5.1 for the receiver (alpha); stereo AAC otherwise */
        /* measured 2026-12-15 (PMS 1.43.5): "ac3,aac" got AAC 5.1; AC3 alone gets AC3, but the
           server fits audio inside maxVideoBitrate, so at 2 Mbps it was stereo 199 kb/s; with
           640 kb/s more (see query:) it sends AC3 5.1 and the video keeps its 2 Mbps */
        profile = @"add-transcode-target(type=videoProfile&context=streaming&protocol=hls&container=mpegts&videoCodec=h264&audioCodec=ac3)"
                   "+add-limitation(scope=videoAudioCodec&scopeName=ac3&type=upperBound&name=audio.channels&value=6)";
    if (LMFrameRateCapped())
        profile = [profile stringByAppendingString:
                   @"+add-limitation(scope=videoCodec&scopeName=h264&type=upperBound&name=video.frameRate&value=30)"];
    [h setObject:profile forKey:@"X-Plex-Client-Profile-Extra"];
    return h;
}

- (NSString *)query:(double)at
{
    NSString *path = [NSString stringWithFormat:@"/library/metadata/%@", [[entry item] ratingKey]];
    NSDictionary *q = [NSDictionary dictionaryWithObjectsAndKeys:
                       path, @"path", @"0", @"mediaIndex", @"0", @"partIndex", @"hls", @"protocol",
                       @"1", @"fastSeek", @"0", @"directPlay", @"0", @"directStream", LMPassthroughOn() ? @"1" : @"0", @"directStreamAudio",
                       @"100", @"videoQuality", [NSString stringWithFormat:@"%dx%d", quality.width, quality.height], @"videoResolution",
                       [NSString stringWithFormat:@"%d", quality.kbps + (LMPassthroughOn() ? 640 : 0)], @"maxVideoBitrate", audioBoost(), @"audioBoost",
                       @"lan", @"location", [NSString stringWithFormat:@"%.3f", at], @"offset", session, @"session",
                       @"1", @"hasMDE", @"0", @"autoAdjustQuality", @"1", @"copyts",
                       @"burn", @"subtitles",           /* a chosen subtitle goes into the picture */
                       [NSString stringWithFormat:@"%d", subtitleSize()], @"subtitleSize", nil];
    return PKQueryString(q);
}

- (NSDictionary *)streams { return streams; }

- (LMStream *)openAt:(double)at why:(NSString **)why
{
    PKClient *c = [self client];
    if (!streams) {                 /* the first open: tracks, and the remembered choice */
        NSDictionary *s = LMStreamsOf(entry);
        streams = [(s ? LMApplyRememberedTracks(entry, s) : [NSDictionary dictionary]) retain];
    }
    NSString *q = [self query:at], *base = [[c baseURL] stringByAppendingString:@"/video/:/transcode/universal/"];
    PKHTTPResponse *r;
    NSString *master, *sub = nil;
    NSEnumerator *e;
    NSString *l;
    [self stopTranscode];
    offset = at;
    r = PKHTTPPerform(@"GET", [base stringByAppendingFormat:@"decision?%@", q], [self headers], nil, NULL);
    if (![r ok]) {
        if (why) *why = [NSString stringWithFormat:@"The server refused to convert this (HTTP %d)", [r status]];
        return nil;
    }
    {   /* a decision the server can't carry out says so in its text */
        NSDictionary *mc = PKObjectFromJSONData([r data]);
        mc = [mc isKindOfClass:[NSDictionary class]] ? [mc objectForKey:@"MediaContainer"] : nil;
        if ([str([mc objectForKey:@"generalDecisionCode"]) intValue] >= 2000) {
            if (why) *why = str([mc objectForKey:@"generalDecisionText"]);
            return nil;
        }
    }
    r = PKHTTPPerform(@"GET", [base stringByAppendingFormat:@"start.m3u8?%@", q], [self headers], nil, NULL);
    master = [r ok] ? [[[NSString alloc] initWithData:[r data] encoding:NSUTF8StringEncoding] autorelease] : nil;
    e = [[master componentsSeparatedByString:@"\n"] objectEnumerator];
    while ((l = [e nextObject]))
        if ([l length] && ![l hasPrefix:@"#"])
            sub = [l stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!sub) {
        if (why) *why = [NSString stringWithFormat:@"The server didn't start the conversion (HTTP %d)", [r status]];
        return nil;
    }
    usleep(1500000);        /* asking for the playlist at once got 404s for a whole session */
    [stream cancel];
    [stream release];
    stream = [[LMStream alloc] initWithClient:c playlist:[base stringByAppendingString:sub]];
    [stream start];
    NSLog(@"Lumina: playing %@ from %.0f s at %dx%d %d kbps, %@ (session %@)", [entry title], at, quality.width, quality.height,
          quality.kbps, LMFrameRateCapped() ? @"up to 30 fps" : @"original frame rate", session);
    return stream;
}

- (void)stopTranscode
{
    if (!stream)
        return;
    [stream cancel];
    PKHTTPPerform(@"GET", [[[self client] baseURL] stringByAppendingFormat:@"/video/:/transcode/universal/stop?session=%@", session],
                  [self headers], nil, NULL);
}

- (void)report:(NSString *)state time:(double)seconds force:(BOOL)force
{
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    PKItem *it = [entry item];
    NSDictionary *q;
    if (!force && [state isEqual:lastState] && now - lastReport < 10)
        return;
    lastReport = now;
    [lastState autorelease];
    lastState = [state copy];
    q = [NSDictionary dictionaryWithObjectsAndKeys:[it ratingKey], @"ratingKey",
         [NSString stringWithFormat:@"/library/metadata/%@", [it ratingKey]], @"key", state, @"state",
         [NSString stringWithFormat:@"%.0f", seconds * 1000], @"time",
         [NSString stringWithFormat:@"%.0f", [it number:@"duration"]], @"duration",
         @"1", @"hasMDE", @"library", @"context", nil];
    PKHTTPPerform(@"GET", [[[self client] baseURL] stringByAppendingFormat:@"/:/timeline?%@", PKQueryString(q)],
                  [self headers], nil, NULL);
}
@end

@implementation LMPlayback (TV)

static NSArray *metadataOf(NSDictionary *mc)
{
    NSArray *md = [mc isKindOfClass:[NSDictionary class]] ? [mc objectForKey:@"Metadata"] : nil;
    return [md isKindOfClass:[NSArray class]] ? md : [NSArray array];
}

static NSArray *entriesAt(LMEntry *from, NSString *path)
{
    NSDictionary *mc = [[[from server] client] request:@"GET" path:path query:nil];
    NSMutableArray *out = [NSMutableArray array];
    NSEnumerator *e = [metadataOf(mc) objectEnumerator];
    NSDictionary *d;
    while ((d = [e nextObject]))
        [out addObject:[LMEntry entryWithItem:[PKItem itemWithDictionary:d] server:[from server] library:NO]];
    return out;
}

+ (NSArray *)markersOf:(LMEntry *)e
{
    NSDictionary *mc = [[[e server] client] request:@"GET"
                                               path:[NSString stringWithFormat:@"/library/metadata/%@", [[e item] ratingKey]]
                                              query:[NSDictionary dictionaryWithObject:@"1" forKey:@"includeMarkers"]];
    NSArray *md = metadataOf(mc), *mk;
    NSMutableArray *out = [NSMutableArray array];
    NSEnumerator *en;
    NSDictionary *m;
    if (![md count])
        return out;
    mk = [[md objectAtIndex:0] objectForKey:@"Marker"];
    if (![mk isKindOfClass:[NSArray class]])
        return out;
    en = [mk objectEnumerator];
    while ((m = [en nextObject])) {
        NSString *type = [m objectForKey:@"type"];
        if ([type isEqual:@"intro"] || [type isEqual:@"credits"])
            [out addObject:[NSDictionary dictionaryWithObjectsAndKeys:type, @"type",
                            [NSNumber numberWithDouble:[[m objectForKey:@"startTimeOffset"] doubleValue] / 1000.0], @"start",
                            [NSNumber numberWithDouble:[[m objectForKey:@"endTimeOffset"] doubleValue] / 1000.0], @"end", nil]];
    }
    return out;
}

+ (LMEntry *)episodeAfter:(LMEntry *)e
{
    PKItem *it = [e item];
    NSString *season = [it string:@"parentRatingKey"], *show = [it string:@"grandparentRatingKey"], *me = [it ratingKey];
    NSArray *eps, *seasons;
    int i, n, at = -1;
    if (![[it typeName] isEqual:@"episode"] || !season)
        return nil;
    eps = entriesAt(e, [NSString stringWithFormat:@"/library/metadata/%@/children", season]);
    n = (int)[eps count];
    for (i = 0; i < n; i++)
        if ([[[[eps objectAtIndex:i] item] ratingKey] isEqual:me])
            at = i;
    if (at >= 0 && at + 1 < n)
        return [eps objectAtIndex:at + 1];
    if (at < 0 || !show)
        return nil;
    /* the last of its season: the first episode of the next season */
    seasons = entriesAt(e, [NSString stringWithFormat:@"/library/metadata/%@/children", show]);
    n = (int)[seasons count];
    for (i = 0; i < n; i++)
        if ([[[[seasons objectAtIndex:i] item] ratingKey] isEqual:season] && i + 1 < n) {
            NSArray *next = entriesAt(e, [NSString stringWithFormat:@"/library/metadata/%@/children",
                                          [[[seasons objectAtIndex:i + 1] item] ratingKey]]);
            return [next count] ? [next objectAtIndex:0] : nil;
        }
    return nil;
}

+ (NSArray *)episodesOf:(LMEntry *)season
{
    return entriesAt(season, [NSString stringWithFormat:@"/library/metadata/%@/children", [[season item] ratingKey]]);
}

+ (LMEntry *)upNextIn:(LMEntry *)x
{
    NSString *t = [[x item] typeName];
    if ([t isEqual:@"show"]) {
        NSDictionary *mc = [[[x server] client] request:@"GET"
                                                   path:[NSString stringWithFormat:@"/library/metadata/%@", [[x item] ratingKey]]
                                                  query:[NSDictionary dictionaryWithObject:@"1" forKey:@"includeOnDeck"]];
        NSArray *md = metadataOf(mc);
        NSDictionary *od = [md count] ? [[md objectAtIndex:0] objectForKey:@"OnDeck"] : nil;
        NSArray *deck = metadataOf(od);
        NSArray *seasons;
        if ([deck count])
            return [LMEntry entryWithItem:[PKItem itemWithDictionary:[deck objectAtIndex:0]] server:[x server] library:NO];
        /* nothing on deck (all watched, or none started): the first episode */
        seasons = entriesAt(x, [NSString stringWithFormat:@"/library/metadata/%@/children", [[x item] ratingKey]]);
        if ([seasons count]) {
            NSArray *eps = [self episodesOf:[seasons objectAtIndex:0]];
            return [eps count] ? [eps objectAtIndex:0] : nil;
        }
        return nil;
    }
    if ([t isEqual:@"season"]) {
        NSArray *eps = [self episodesOf:x];
        NSEnumerator *e = [eps objectEnumerator];
        LMEntry *ep;
        while ((ep = [e nextObject]))
            if ([[ep item] viewCount] == 0 || [[ep item] number:@"viewOffset"] > 0)
                return ep;
        return [eps count] ? [eps objectAtIndex:0] : nil;
    }
    return x;
}
+ (NSArray *)cinemaQueueFor:(LMEntry *)movie count:(int)n
{
    PKClient *c = [[movie server] client];
    NSString *mid, *uri;
    NSDictionary *mc;
    NSMutableArray *out = [NSMutableArray array];
    NSEnumerator *e;
    NSDictionary *d;
    if (![c machineIdentifier])
        [c fetchIdentity];
    mid = [c machineIdentifier];
    if (!mid || n < 1)
        return nil;
    uri = [NSString stringWithFormat:@"server://%@/com.plexapp.plugins.library/library/metadata/%@", mid, [[movie item] ratingKey]];
    mc = [c request:@"POST" path:@"/playQueues" query:[NSDictionary dictionaryWithObjectsAndKeys:@"video", @"type", uri, @"uri",
                                                       [NSString stringWithFormat:@"%d", n], @"extrasPrefixCount", @"0", @"continuous",
                                                       @"1", @"own", nil]];
    e = [metadataOf(mc) objectEnumerator];
    while ((d = [e nextObject])) {
        if ([str([d objectForKey:@"ratingKey"]) isEqual:[[movie item] ratingKey]])
            break;                          /* the movie: everything before it is a trailer */
        [out addObject:[LMEntry entryWithItem:[PKItem itemWithDictionary:d] server:[movie server] library:NO]];
    }
    NSLog(@"Lumina: %lu cinema trailers before %@", (unsigned long)[out count], [movie title]);
    if (![out count])
        return nil;
    [out addObject:movie];
    return out;
}
@end


/* ---- tracks (slice 5) ---- */

NSString *LMSubtitleSizeName(int pct)
{
    switch (pct) {
    case 75: return @"Small";
    case 125: return @"Large";
    case 150: return @"Larger";
    case 200: return @"Huge";
    default: return @"Normal";
    }
}

static NSArray *arrayAt(NSDictionary *d, NSString *k)
{
    id v = [d isKindOfClass:[NSDictionary class]] ? [d objectForKey:k] : nil;
    return [v isKindOfClass:[NSArray class]] ? v : [NSArray array];
}

NSDictionary *LMStreamsOf(LMEntry *e)
{
    NSDictionary *mc = [[[e server] client] request:@"GET"
                                               path:[NSString stringWithFormat:@"/library/metadata/%@", [[e item] ratingKey]]
                                              query:[NSDictionary dictionaryWithObject:@"1" forKey:@"includeChapters"]];
    NSArray *md = arrayAt(mc, @"Metadata"), *media, *parts;
    NSMutableArray *audio = [NSMutableArray array], *subs = [NSMutableArray array], *chapters = [NSMutableArray array];
    NSDictionary *part, *st;
    NSEnumerator *en;
    if (![md count])
        return nil;
    media = arrayAt([md objectAtIndex:0], @"Media");
    parts = [media count] ? arrayAt([media objectAtIndex:0], @"Part") : nil;
    part = [parts count] ? [parts objectAtIndex:0] : nil;
    en = [arrayAt(part, @"Stream") objectEnumerator];
    while ((st = [en nextObject])) {
        int type = [[st objectForKey:@"streamType"] intValue];
        NSString *title = str([st objectForKey:@"extendedDisplayTitle"]);
        NSDictionary *d;
        if (type != 2 && type != 3)
            continue;
        if (!title)
            title = str([st objectForKey:@"displayTitle"]);
        d = [NSDictionary dictionaryWithObjectsAndKeys:str([st objectForKey:@"id"]), @"id", title ? title : @"Unknown", @"title",
             str([st objectForKey:@"languageCode"]) ? str([st objectForKey:@"languageCode"]) : @"", @"lang",
             [NSNumber numberWithBool:[[st objectForKey:@"selected"] boolValue]], @"selected",
             [NSNumber numberWithBool:[[st objectForKey:@"forced"] boolValue]], @"forced", nil];
        [type == 2 ? audio : subs addObject:d];
    }
    en = [arrayAt([md objectAtIndex:0], @"Chapter") objectEnumerator];
    while ((st = [en nextObject]))
        [chapters addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                             str([st objectForKey:@"tag"]) ? str([st objectForKey:@"tag"]) : [NSString stringWithFormat:@"Chapter %lu", (unsigned long)[chapters count] + 1], @"title",
                             [NSNumber numberWithDouble:[[st objectForKey:@"startTimeOffset"] doubleValue] / 1000.0], @"start", nil]];
    return [NSDictionary dictionaryWithObjectsAndKeys:str([part objectForKey:@"id"]) ? str([part objectForKey:@"id"]) : @"", @"partId",
            audio, @"audio", subs, @"subs", chapters, @"chapters", nil];
}

BOOL LMSelectStreams(LMEntry *e, NSString *partId, NSString *audioId, NSString *subId)
{
    NSMutableDictionary *q = [NSMutableDictionary dictionaryWithObject:@"1" forKey:@"allParts"];
    PKClient *c = [[e server] client];
    if (![partId length] || (!audioId && !subId))
        return NO;
    if (audioId) [q setObject:audioId forKey:@"audioStreamID"];
    if (subId) [q setObject:subId forKey:@"subtitleStreamID"];
    [c request:@"PUT" path:[NSString stringWithFormat:@"/library/parts/%@", partId] query:q];
    NSLog(@"Lumina: tracks for %@: audio %@, subtitles %@ (HTTP %d)", [e title], audioId ? audioId : @"-", subId ? subId : @"-", [c lastStatus]);
    return [c lastStatus] >= 200 && [c lastStatus] < 300;
}

static NSString *prefKey(LMEntry *e)
{
    NSString *show = [[e item] string:@"grandparentRatingKey"];
    return [NSString stringWithFormat:@"%@@%@", show ? show : [[e item] ratingKey], [[e server] name]];
}

void LMRememberTracks(LMEntry *e, NSDictionary *audio, NSDictionary *sub)
{
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary *all = [NSMutableDictionary dictionaryWithDictionary:[d dictionaryForKey:@"LMTrackPrefs"]];
    NSMutableDictionary *p = [NSMutableDictionary dictionaryWithDictionary:[all objectForKey:prefKey(e)]];
    if (audio) {
        [p setObject:[audio objectForKey:@"lang"] forKey:@"audioLang"];
        [p setObject:[audio objectForKey:@"title"] forKey:@"audioTitle"];
    }
    if (sub) {
        [p setObject:[sub objectForKey:@"lang"] forKey:@"subLang"];
        [p setObject:[sub objectForKey:@"forced"] forKey:@"subForced"];
        [p setObject:[sub objectForKey:@"title"] forKey:@"subTitle"];
    } else if (![p objectForKey:@"subLang"] || audio == nil)
        [p setObject:@"off" forKey:@"subLang"];
    [all setObject:p forKey:prefKey(e)];
    [d setObject:all forKey:@"LMTrackPrefs"];
}

/* the remembered track: same language and title if there is one, else same language
   (and forced-ness) first, else any of the language */
static NSDictionary *bestMatch(NSArray *a, NSString *lang, NSString *title, id forced)
{
    NSEnumerator *e = [a objectEnumerator];
    NSDictionary *d, *exact = nil, *close = nil, *any = nil;
    while ((d = [e nextObject])) {
        if (![[d objectForKey:@"lang"] isEqual:lang])
            continue;
        if (!exact && title && [[d objectForKey:@"title"] isEqual:title])
            exact = d;
        if (!close && (!forced || [[d objectForKey:@"forced"] isEqual:forced]))
            close = d;
        if (!any)
            any = d;
    }
    return exact ? exact : (close ? close : any);
}

static NSDictionary *selectedIn(NSArray *a)
{
    NSEnumerator *e = [a objectEnumerator];
    NSDictionary *d;
    while ((d = [e nextObject]))
        if ([[d objectForKey:@"selected"] boolValue])
            return d;
    return nil;
}

NSDictionary *LMApplyRememberedTracks(LMEntry *e, NSDictionary *s)
{
    NSDictionary *p = [[[NSUserDefaults standardUserDefaults] dictionaryForKey:@"LMTrackPrefs"] objectForKey:prefKey(e)];
    NSArray *audio = [s objectForKey:@"audio"], *subs = [s objectForKey:@"subs"];
    NSDictionary *curA = selectedIn(audio), *curS = selectedIn(subs), *wantA = nil, *wantS = nil;
    NSString *subLang = [p objectForKey:@"subLang"], *newA = nil, *newS = nil;
    if ([p objectForKey:@"audioLang"]) {
        wantA = bestMatch(audio, [p objectForKey:@"audioLang"], [p objectForKey:@"audioTitle"], nil);
        if (wantA && ![[wantA objectForKey:@"id"] isEqual:[curA objectForKey:@"id"]])
            newA = [wantA objectForKey:@"id"];
    }
    if (subLang && ![subLang isEqual:@"off"])
        wantS = bestMatch(subs, subLang, [p objectForKey:@"subTitle"], [p objectForKey:@"subForced"]);
    if (wantS && ![[wantS objectForKey:@"id"] isEqual:[curS objectForKey:@"id"]])
        newS = [wantS objectForKey:@"id"];
    else if (!wantS && curS)
        newS = @"0";                    /* off unless chosen */
    if ((newA || newS) && LMSelectStreams(e, [s objectForKey:@"partId"], newA, newS)) {
        NSDictionary *again = LMStreamsOf(e);
        return again ? again : s;
    }
    return s;
}
