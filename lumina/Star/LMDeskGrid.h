/* LMDeskGrid: a library as a wall of posters in the Desktop skin (Plex Web's library page,
 * measured from screenshots; see LMDeskStyle.h): the library's name and server, tabs
 * (Recommended, Library, Categories), a toolbar with Sort and Filter menus, Collections and the
 * count, the posters with their titles under them, an A-Z rail on the right and a zoom slider.
 * Collections, playlists, a genre or a person's titles open as walls of their own with a
 * "<" button to step back. Mouse first (every scroll control is a visible bar or button: the
 * user's mouse has one button and no wheel), keys too.
 *
 * It answers LMGridView's calls and keeps its logic (state stack, pages of 60, sort and filter
 * options, genres): LMAppController uses either. A fixed pool of card layers is moved and
 * rebound as the wall scrolls (the Cube's GeForce rules, LMHomeView.h). */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import "LMInput.h"
#import "LMGridView.h"      /* the delegate's methods */

@class LMEntry, LMLibrary, LMServer, LMDeskMenu;

@interface LMDeskGrid : NSView {
    id              delegate;
    LMLibrary      *library;
    CALayer        *root, *gridL, *thumb, *vTrack, *hotDim, *hotRing, *hotPlay, *tabBg, *tabUnder, *zoomTrack, *zoomKnob, *azHi;
    CATextLayer    *titleL, *subL, *countL, *noteL;
    CALayer        *backL;
    NSMutableArray *tabLayers, *pills, *azLabels, *slots, *stack, *items;
    NSMutableSet   *pagesAsked;
    NSMutableDictionary *letterStart;
    NSArray        *menuOptions;
    LMDeskMenu     *menu;
    NSTrackingArea *tracking;
    int             total, generation, cols, firstRow, hot, focus, downKind, downIndex, hotPill, hotTab, hotLetter;
    BOOL            kbFocus, thumbHot, dragging, draggingZoom, menuForGenres;
    double          scrollY, cardW, dragOffset;
    int             zoomKeep;                 /* the first card in view when a zoom drag began (-1: none) */
}
- (void)setDelegate:(id)d;
- (void)setLibrary:(LMLibrary *)lib;
- (void)showLibrary:(LMEntry *)section;
- (void)showLibrary:(LMEntry *)section tab:(int)t;
- (void)showList:(NSString *)title path:(NSString *)path query:(NSDictionary *)q server:(LMServer *)srv;
- (BOOL)performAction:(LMAction)a;
- (void)note:(NSString *)text;
- (LMEntry *)currentLibrary;
- (int)photoCount;
- (LMEntry *)photoAt:(int)i;
- (void)focusIndex:(int)i;
- (void)scrollBy:(double)px;
@end
