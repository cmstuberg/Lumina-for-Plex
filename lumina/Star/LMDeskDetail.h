/* LMDeskDetail: movie, show, season and episode pages in the Desktop skin (Plex Web's episode
 * page, measured from the user's screenshots; see LMDeskStyle.h). A crumb bar (a round "<",
 * the library's name and server, previous/next episode), the fanart dimmed behind everything;
 * a still (episodes) or poster beside the title block: show and episode titles, details, rating
 * chips, the Resume/Play button with round Watchlist, Watched, Share and More buttons, the
 * summary and an info grid (credits, video, audio, subtitles); below, rows of Seasons,
 * Episodes, Cast & Crew and Extras with their own bars. Everything is clickable (the user's
 * mouse has one button and no wheel), and the page scrolls with a visible bar.
 *
 * It answers LMDetailView's calls and keeps its data logic (seasons, episodes, full metadata
 * per episode, the credits of the chosen episode, theme music, marking watched). Core
 * Animation under the Cube's rules (LMHomeView.h). */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import "LMInput.h"
#import "LMDetailView.h"    /* the delegate's methods */

@class LMEntry, LMLibrary, LMServer, LMDeskMenu;

@interface LMDeskDetail : NSView {
    id              delegate;
    LMLibrary      *library;
    CALayer        *root, *back, *backDim, *ct, *thumb, *vTrack, *hotDim, *hotRing, *hotPlay, *imgL, *topBg;
    CATextLayer    *titleL, *epL, *metaL, *ratingL, *summaryL, *captionL, *crumbL, *crumbSubL, *noteL;
    CALayer        *backBtn, *prevBtn, *nextBtn;
    NSMutableArray *chips, *buttons, *infoLabels, *infoValues, *rows, *loaders;
    LMDeskMenu     *menu;
    NSArray        *moreItems;
    NSTrackingArea *tracking;
    LMEntry        *entry, *show, *movie, *heroFor;
    NSArray        *seasons, *episodes;
    NSMutableDictionary *full;
    NSString       *wantEpisode, *themeShow;
    NSSound        *theme;
    NSTimer        *fade;
    int             season, epIndex, generation, hotRow, hotCol, hotButton, downKind, downA, downB, dragRow;
    BOOL            isTV, thumbHot, dragging;
    double          scrollY, totalH, dragOffset, bodyH;
}
- (void)setDelegate:(id)d;
- (void)setLibrary:(LMLibrary *)lib;
- (void)showEntry:(LMEntry *)e;
- (BOOL)performAction:(LMAction)a;
- (void)note:(NSString *)text;
- (void)stopTheme;
- (void)reload;
- (void)scrollBy:(double)px;
@end
