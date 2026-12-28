/* LMDetailView: detail pages, HTPC skin (Plex HTPC's layout; reference screenshots
 * ref03-ref11 in handtest/htpc-ref).
 *
 *   TV page (a show, season or episode): season tabs across the top; the show's title,
 *     the focused episode's title, details (with a "min left" chip), ratings, summary and
 *     director; the season's episode strip (dimmed except the focused one, "E131" badges,
 *     progress); round buttons (Resume/Play, Play from Start, Watchlist, Watched, Share,
 *     More) that widen into a labelled pill when focused; stream chips; Credits (faces).
 *     It opens on the chosen episode, else the next one to watch. Theme music plays.
 *   Movie page: the same text, buttons and chips; Cast and Extras rows below.
 *   More: a full-screen list (Go to Show, Mark Season Watched, ... ; online features
 *     and later slices say so).
 *
 * Keyboard and remote only; Left at a row's start opens the rail. One instance.
 * Core Animation under the Cube's rules (see LMHomeView.h). The slice 2 page is in git. */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import "LMInput.h"

@class LMEntry, LMLibrary, LMServer;

@interface NSObject (LMDetailViewDelegate)
- (void)edgeLeft;
- (void)detailBack;
/* show a list as a poster wall (a person's titles) */
- (void)detailOpenList:(NSString *)title path:(NSString *)path query:(NSDictionary *)q server:(LMServer *)srv;
- (void)detailPlay:(LMEntry *)e fromStart:(BOOL)fromStart;
- (void)detailShuffle:(LMEntry *)season;
- (void)detailTracks:(LMEntry *)e;     /* audio and subtitles, before playing */
- (void)detailWatchlist:(LMEntry *)e;  /* add to (or take off) the Watchlist */
- (void)detailShare:(LMEntry *)e;      /* Share: QR code + link, Send to Friends, Post to Activity */
- (void)detailReport:(LMEntry *)e;     /* Report Issue to the server's owner */
- (void)detailTogether:(LMEntry *)e;   /* Watch Together: invite friends */
- (void)showSettings:(int)focus;
@end

@interface LMDetailView : NSView {
    id              delegate;
    LMLibrary      *library;
    CALayer        *root, *backA, *backB, *content, *moreLayer, *moreHighlight;
    CATextLayer    *titleL, *epL, *metaL, *chipL, *ratingL, *summaryL, *creditsL, *clockL, *noteLayer, *moreTitle, *moreSub;
    NSMutableArray *rows;            /* NSMutableDictionary per row: kind, items, layers, col, top ... */
    NSMutableArray *loaders, *moreItems, *moreButtons;
    LMEntry        *entry;           /* what was opened */
    LMEntry        *show;            /* TV: the show (full metadata) */
    LMEntry        *movie;           /* a movie (full metadata) */
    NSArray        *seasons, *episodes;
    int             season;          /* index into seasons */
    NSString       *wantEpisode;     /* ratingKey to focus when the episodes arrive */
    NSMutableDictionary *full;       /* ratingKey -> LMEntry with full metadata (streams, cast) */
    int             focusRow, generation, moreFocus;
    BOOL            frontIsA, moreOpen, isTV;
    double          k;
    LMEntry        *heroFor;
    NSSound        *theme;
    NSString       *themeShow;
    NSTimer        *fade;
}
- (void)setDelegate:(id)d;
- (void)setLibrary:(LMLibrary *)lib;
- (void)showEntry:(LMEntry *)e;       /* from Home, a wall, a cast list */
- (BOOL)performAction:(LMAction)a;
- (void)note:(NSString *)text;
- (void)stopTheme;
- (void)reload;                      /* after playback: new resume points and watched marks */
@end
