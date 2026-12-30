/* LMPlayer: Lumina's playback screen (slice 3).
 *
 * A full-screen window of its own with an OpenGL view (YUV textures, colours converted on
 * the GPU: an ARB fragment program, or Apple's YCbCr textures on cards without one) and a
 * transparent window above it for the overlay: title, scrubber, times, pause, the quality
 * menu. The overlay fades when idle.
 *
 *   Select / space   pause, play          Left / Right   back 10 s, forward 30 s (they add up;
 *   Down             quality menu                          the transcode restarts there)
 *   Back             stop                 mouse          move: overlay; click the scrubber: seek
 *
 * The server transcodes (LMPlayback); LMEngine decodes and keeps time. Timeline reports go
 * to the server every 10 s and on every change, so other Plex clients resume where this
 * one stopped. */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import "LMInput.h"

@class LMEntry, LMPlayback, LMStream, LMVideoView, LMTogether;

@interface NSObject (LMPlayerDelegate)
- (void)playerDone:(LMEntry *)e;      /* stopped or finished: the player has closed */
- (void)playerProblem:(NSString *)why entry:(LMEntry *)e;   /* it couldn't play: a notice */
- (void)playerNext:(LMEntry *)e queue:(NSArray *)rest;   /* closed: play e next (Up Next, a queue) */
- (NSRect)playerFrame;                /* where the video goes (the screen, or Lumina's window) */
@end

/* TV flow settings (NSUserDefaults; the Settings page sets them):
 *   LMSkipIntro, LMSkipCredits   "Manual" (a Skip button) | "Automatic" | "Off"
 *   LMAutoplay                   YES: play the next episode after a countdown (Up Next)
 *   LMAutoplaySeconds            the countdown, default 10 */
NSString *LMPref(NSString *key, NSString *fallback);

@interface LMPlayer : NSObject {
    id            delegate;
    LMEntry      *entry;
    NSWindow     *videoWin, *overlayWin;
    LMVideoView  *video;
    CALayer      *root, *track, *bar, *mark, *shade, *menuPanel, *menuHighlight;
    CATextLayer  *titleL, *subL, *timeL, *endL, *stateL;
    NSMutableArray *menuItems;
    NSMutableArray *buttons;          /* the bar's buttons: [background, icon, what] */
    int            osdFocus;
    BOOL           osdActive;         /* the bar's buttons have the keyboard */
    NSArray      *menuChoices;
    LMPlayback   *playback;
    void         *engine;            /* lm_engine * */
    LMStream     *stream;
    NSTimer      *uiTimer;
    double        seekTarget, lastInput, posBase, lastPos, lastReportSpawn, lastStatsLog;
    BOOL          seeking, opening, overlayShown, menuOpen, closed, posBaseKnown;
    int           menuFocus, menuOffset, generation;
    double        k;
    /* the TV flow (slice 4) */
    NSArray      *markers;           /* intro/credits: type, start, end */
    NSMutableArray *queue;           /* what plays after this (Shuffle Season); nil: the next episode */
    LMEntry      *nextEntry, *playNextEntry;
    NSDictionary *skipMarker;         /* the marker the Skip button is for */
    NSMutableSet *autoSkipped;
    NSArray      *barLayers;          /* hidden when only the Skip button / Up Next show */
    CALayer      *skipBg, *upPanel, *upThumb;
    CATextLayer  *skipL, *upHead, *upTitle, *upCount;
    double        upDeadline;
    BOOL          upShown, upDismissed, finishedWait, wantNext, tvLooked;
    CFDictionaryRef savedMode;        /* the display mode before refresh-rate matching */
    /* Plex HTPC's player bar (2026-12-15): knob, seek ghost, times, clock */
    CALayer      *knob, *ghost;
    CATextLayer  *durL, *stepL, *clockL;
    /* stepped skips (PlexKodiConnect's): 10 s, 30 s, 1, 3, 5, 10 min as presses repeat */
    int           stepIndex;
    double        stepBase, lastStepTime;
    /* full-screen pages: a single list (Quality, Language, Up Next) or two-pane Settings */
    CALayer      *pageL;
    CATextLayer  *pageTitle;
    NSMutableArray *pageRowsL, *pageRowsR;   /* per row: bg, title, value, icon */
    CALayer      *pagePane;
    NSString     *pageKind;            /* "single:<what>" or "settings" */
    NSArray      *pageLeft, *pageRight; /* row dictionaries: title, value, do, data, checked, info */
    int           pageCol, pageFocusL, pageFocusR, pageOffL, pageOffR;
    BOOL          skipFocus;          /* Up from the bar: the Skip button has the keyboard */
    BOOL          live;               /* a Live TV channel: no seeking, no length, no reports */
    /* the Desktop skin's bar: Plex Web's, with a mouse for everything */
    BOOL          desk, scrubbing;
    double        deskHoverX;
    int           deskHover, pageHover;
    CALayer      *deskBack;
    CATextLayer  *deskTitle;
    NSArray      *deskExtra;
    /* Watch Together: the room's sync; others' pauses and seeks are followed */
    LMTogether   *together;
    NSString     *togetherNote;       /* "Ann paused", shown a few seconds */
    double        togetherNoteUntil, lastSyncSeek;
    BOOL          remoteSeek, remotePaused, remotePausedKnown, togetherHost, togetherLive;
}
- (id)initWithEntry:(LMEntry *)e fromStart:(BOOL)fromStart delegate:(id)d;
- (id)initWithEntry:(LMEntry *)e fromStart:(BOOL)fromStart queue:(NSArray *)q delegate:(id)d;
- (BOOL)performAction:(LMAction)a;
- (void)stop;
- (void)testMouse:(NSString *)kind x:(double)x y:(double)yTop;      /* tests */
- (void)testShot:(NSString *)path;
/* Watch Together: play in step with the room (the player keeps it, and stops it at the end).
   An entry whose item has luminaStartAt (seconds) starts there (joining a room). */
- (void)setTogether:(LMTogether *)t;
- (void)showNoticeTitle:(NSString *)t text:(NSString *)s;   /* a notice, as a line a few seconds */
/* host: the room follows us from the start. A guest joins paused or playing as the room is. */
- (void)setTogether:(LMTogether *)t host:(BOOL)host roomPaused:(BOOL)p;
- (LMTogether *)together;
@end
