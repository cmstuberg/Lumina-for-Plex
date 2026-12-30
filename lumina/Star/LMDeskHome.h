/* LMDeskHome: Home in the Desktop skin (Plex Web's layout, measured from screenshots; see
 * LMDeskStyle.h). Tabs under the top bar (Home, Trending, ...), then rows of 2:3 posters with
 * the title and details under each; hovering a card shows a gold ring, a dim and a play
 * button; a row's > and < buttons (at the end of its heading line) appear on hover; the page
 * scrolls with the wheel or trackpad, a draggable bar on the right edge, or the arrow keys.
 * Click opens, Return opens, Esc goes back.
 *
 * It answers LMHomeView's calls, so the controller uses it for Home, the online tabs and a
 * library's Recommended page. Core Animation under the Cube's rules (LMHomeView.h): no
 * shadows, no clipping, layers made once, redraw only on change. */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import "LMInput.h"
#import "LMHomeView.h"      /* the delegate's methods (homeOpen:, homeBack, edgeLeft, home:tab:) */

@class LMEntry, LMLibrary;

@interface LMDeskHome : NSView {
    id              delegate;
    CALayer        *root, *ct, *thumb, *vTrack, *hotDim, *hotRing, *hotPlay, *tabUnder, *tabBg;
    CATextLayer    *noteL;
    NSArray        *rows;                 /* LMRow */
    NSMutableArray *rowViews;             /* per row: dictionary (layer, strip, groups, first, arrowL, arrowR) */
    NSMutableArray *loaders;              /* keep art callbacks alive */
    NSMutableArray *tabLayers;
    NSArray        *tabNames;
    NSString       *rowsSignature;
    NSTrackingArea *tracking;
    int             tabActive, focusRow, focusCol, hotRow, hotCol, hotTab;
    int             downKind, downRow, downCol, generation, dragRow;   /* dragRow: a row's own bar is being dragged */
    BOOL            kbFocus, thumbHot, dragging;
    double          scrollY, totalH, dragOffset;
    SEL             openSel, backSel;     /* what the delegate is told (a subclass, Search, picks its own) */
}
- (void)setDelegate:(id)d;
- (void)setRows:(NSArray *)r;
- (LMEntry *)focused;
- (NSArray *)focusedRowEntries;
- (NSArray *)allRows;
- (int)focusedColumn;
- (void)moveRow:(int)d;
- (void)moveCol:(int)d;
- (void)note:(NSString *)text;
- (BOOL)performAction:(LMAction)a;
- (void)setTabs:(NSArray *)names active:(int)i;
- (void)scrollBy:(double)px;                 /* tests, keys */
@end
