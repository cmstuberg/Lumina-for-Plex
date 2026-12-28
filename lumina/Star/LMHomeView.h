/* LMHomeView: Lumina's Home in the HTPC skin (Plex HTPC's layout). The focused item's
 * title, episode, details, summary and cast at the top left, its art on the right fading
 * into the slate, poster rows below (progress bars, unwatched counts, watched ticks).
 * Arrows move the focus, Return opens, Esc goes back; Left at a row's start goes to the
 * rail (LMSidebar). Keyboard and remote only.
 *
 * Core Animation, under the rules the Cube's GeForce taught Sonora (sonora/README.md):
 * no shadows, no cornerRadius clipping (corners are cut into the pictures), no fading a
 * layer that has sublayers, layers made once and reused, redraw only on change. */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import "LMInput.h"

@class LMEntry, LMLibrary;

@interface NSObject (LMHomeViewDelegate)
- (void)homeOpen:(LMEntry *)e;
- (void)homeBack;
- (void)edgeLeft;                    /* Left at the start of a row: into the rail */
- (LMLibrary *)library;
- (void)home:(id)view tab:(int)i;    /* a tab chosen (Home's online tabs, a library's Library/Categories) */
@end

@interface LMHomeView : NSView {
    id              delegate;
    CALayer        *root, *backA, *backB, *rowsLayer;
    CATextLayer    *titleLayer, *epLayer, *subLayer, *chipLayer, *summaryLayer, *castLayer, *clockLayer, *noteLayer;
    NSArray        *rows;            /* LMRow */
    NSMutableArray *rowViews;        /* per row: NSMutableDictionary (layer, strip, cards, top, step) */
    NSMutableArray *loaders;         /* keep art callbacks alive */
    NSMutableDictionary *lastCol;    /* row identifier -> column, so a row keeps its place */
    NSMutableDictionary *castFor;    /* ratingKey -> "Name, Name, Name" */
    int             focusRow, focusCol;
    BOOL            frontIsA;
    LMEntry        *backdropFor;
    double          k;               /* scale: screen height / 1080 */
    NSMutableArray *tabLayers;       /* the tabs across the top */
    CALayer        *tabUnder;
    int             tabActive, tabFocus;
    BOOL            inTabs;
    NSString       *rowsSignature;    /* what the rows show: an unchanged reload builds nothing */
}
- (void)setDelegate:(id)d;
- (void)setRows:(NSArray *)r;        /* keeps the focus on the same row when it can */
- (LMEntry *)focused;
- (NSArray *)focusedRowEntries;
- (NSArray *)allRows;
- (int)focusedColumn;
- (void)moveRow:(int)d;
- (void)moveCol:(int)d;
- (void)note:(NSString *)text;       /* a short message near the bottom, fades out */
- (BOOL)performAction:(LMAction)a;
- (void)setTabs:(NSArray *)names active:(int)i;
@end
