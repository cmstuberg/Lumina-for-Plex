/* LMPlayback: one playback session with Plex (slice 3).
 *
 *   LMStream   pulls Plex's HLS transcode segment by segment (our curl + OpenSSL, not
 *              ffmpeg's network code) into a buffer the engine reads from; starts at the
 *              segment holding EXT-X-START (Plex lists the whole item), retries segments
 *              that aren't encoded yet (they come back empty).
 *   LMPlayback the decision and start requests (Lumina's client profile: H.264 + AAC in
 *              MPEG-TS, stereo), seeking (a new transcode at the new time), timeline
 *              reports as official clients send them, and stopping the transcode.
 *
 * Quality (LMQuality): what to ask the server for. Lumina suggests one per Mac from the
 * slice 0 benchmarks ("Recommended"); the user can always choose another (user,
 * 2026-12-10). Measured on PMS 1.43.5: see lumina/tools/plexprobe.py and NOTES. */
#import <Foundation/Foundation.h>
#import "PlexKit.h"

@class LMEntry;

typedef struct {
    int  width, height;       /* the most the server may send */
    int  kbps;                /* video bitrate cap */
    int  skipLoopFilter;      /* 0 keep, 2 skip (faster decoding, a little softer) */
} LMQuality;

/* the qualities offered, best first; the recommended one for this Mac */
NSArray *LMQualityChoices(void);                 /* NSDictionaries: title, w, h, kbps, skip */
NSDictionary *LMRecommendedQuality(void);
NSDictionary *LMChosenQuality(void);             /* the user's choice, else the recommended one */
void LMSetChosenQuality(NSDictionary *q);        /* nil: back to Recommended */
LMQuality LMQualityFrom(NSDictionary *q);
/* LMFrameRate: "30" (default: the server sends at most 30 fps) or "Original" (up to 60) */
BOOL LMFrameRateCapped(void);
/* LMPassthrough "On": AC3 5.1 sent untouched to a receiver on the optical out (alpha) */
BOOL LMPassthroughOn(void);

@interface LMStream : NSObject {
    PKClient        *client;
    NSString        *playlist;      /* absolute URL of the segment playlist */
    NSMutableData   *data;
    NSUInteger       readPos;
    NSCondition     *cond;
    BOOL             eof, cancelled;
    NSString        *error;
}
- (id)initWithClient:(PKClient *)c playlist:(NSString *)url;
- (NSDictionary *)headersFor:(NSString *)url;   /* what a request to this URL carries */
- (void)start;
- (void)cancel;
- (int)read:(uint8_t *)buf size:(int)size;     /* blocking; 0 at the end, -1 on error */
- (NSString *)error;
@end

/* Live TV (slice 8): a live HLS channel from plex.tv's free lineup. The master playlist's
 * best variant within the quality limit, then the media playlist read again and again,
 * new segments appended as they appear (starting near the live edge), AES-128 segments
 * decrypted. Plex's headers (the account token) go only to plex.tv hosts: the segments
 * come from the channels' own CDNs, which get no headers at all. */
@interface LMLiveStream : LMStream {
    NSString     *master;
    NSDictionary *plexHeaders;
    int           maxKbps, maxHeight;
}
- (id)initWithURL:(NSString *)masterURL plexHeaders:(NSDictionary *)h maxKbps:(int)kbps maxHeight:(int)height;
@end

@interface LMPlayback : NSObject {
    LMEntry   *entry;
    NSString  *session;
    LMQuality  quality;
    LMStream  *stream;
    double     offset;              /* where this transcode starts, seconds */
    double     lastReport;
    NSString   *lastState;
    NSDictionary *streams;          /* slice 5: LMStreamsOf, after the remembered choice */
}
- (id)initWithEntry:(LMEntry *)e quality:(LMQuality)q;
/* the item's tracks and chapters (read before the first transcode): see LMStreamsOf */
- (NSDictionary *)streams;
- (LMEntry *)entry;
- (LMQuality)quality;
- (double)duration;                 /* seconds */
/* worker thread: ask the server for a transcode starting at `at` seconds; the stream
   is started and returned (nil, with *why set, if the server refuses) */
- (LMStream *)openAt:(double)at why:(NSString **)why;
- (double)offset;
/* the transcode is no longer needed (seek or stop) */
- (void)stopTranscode;
/* timeline: state "playing" | "paused" | "buffering" | "stopped"; every ~10 s and on
   changes (worker thread: it waits on the network) */
- (void)report:(NSString *)state time:(double)seconds force:(BOOL)force;
@end

/* Tracks (slice 5). Subtitles are off unless chosen; a chosen one is burned into the
 * picture by the server (user, 2026-12-10). Choices are remembered per show (per movie
 * for a movie) in LMTrackPrefs: audio language and title, subtitle language or "off".
 * All but LMRememberTracks wait on the network: worker threads. */
/* partId; audio, subs: NSDictionaries id, title, lang, selected (NSNumber), forced;
   chapters: title, start (seconds) */
NSDictionary *LMStreamsOf(LMEntry *e);
/* nil leaves a track as it is; subId @"0" turns subtitles off (PUT /library/parts/N) */
BOOL LMSelectStreams(LMEntry *e, NSString *partId, NSString *audioId, NSString *subId);
void LMRememberTracks(LMEntry *e, NSDictionary *audio, NSDictionary *sub);   /* sub nil: off */
/* sets the server's selection to the remembered one (or subtitles off); the streams after */
NSDictionary *LMApplyRememberedTracks(LMEntry *e, NSDictionary *streams);
/* LMSubtitleSize: the burned-in size, percent (75, 100, 125, 150, 200) */
NSString *LMSubtitleSizeName(int pct);

/* The TV flow (slice 4). All of these wait on the network: worker threads only. */
@interface LMPlayback (TV)
/* intro and credits markers: NSDictionaries type ("intro" | "credits"), start, end (seconds);
   empty when the server hasn't analysed the item (Plex Pass intro/credits detection) */
+ (NSArray *)markersOf:(LMEntry *)e;
/* the episode after this one: the next in its season, else the first of the next season */
+ (LMEntry *)episodeAfter:(LMEntry *)e;
/* what to play for a show (its On Deck episode) or season (the first not yet watched) */
+ (LMEntry *)upNextIn:(LMEntry *)showOrSeason;
/* a season's episodes (for Shuffle Season) */
+ (NSArray *)episodesOf:(LMEntry *)season;
/* cinema trailers before a movie (the server's own cinema trailer choices, via a play
   queue with extrasPrefixCount): the trailers, then the movie; nil if none */
+ (NSArray *)cinemaQueueFor:(LMEntry *)movie count:(int)n;
@end
