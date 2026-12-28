/* LMSearchView: the HTPC skin's Search page (Plex HTPC's layout): the query and an
 * on-screen keyboard on the left, results on the right as rows (Movies, Shows,
 * Episodes...), from every server you can reach (LMLibrary search:).
 *
 *   keyboard   arrows move, Return types the key (Space, Delete, Clear on the last row);
 *              a real keyboard types straight into the query, Backspace deletes
 *   Right      from the keyboard's last column into the results; Left at their start back
 *   Left       at the keyboard's first column: the rail
 *   Return     on a result: open it            Esc: back
 *
 * The search runs half a second after the last key. Cards are cut with rounded corners
 * on the CPU (LMCardImage), no layer clipping: the Cube's GeForce rules. */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import "LMInput.h"

@class LMEntry, LMLibrary;

@interface NSObject (LMSearchViewDelegate)
- (void)searchOpen:(LMEntry *)e;
- (void)searchBack;
- (void)edgeLeft;
@end

@interface LMSearchView : NSView {
    id              delegate;
    LMLibrary      *library;
    CALayer        *root, *keysLayer, *resultsLayer, *keyHighlight, *fieldBg;
    CATextLayer    *titleL, *queryL, *noteL;
    NSMutableArray *keyLayers;       /* CATextLayers, in key order */
    NSMutableArray *rowViews;        /* per result row: layer, strip, cards */
    NSMutableArray *loaders;
    NSArray        *rows;            /* LMRow */
    NSMutableString *query;
    int             area, kr, kc, focusRow, focusCol, generation;
    BOOL            rebuild;        /* a new result set: make its layers */
    double          k;
}
- (void)setDelegate:(id)d;
- (void)setLibrary:(LMLibrary *)l;
- (BOOL)performAction:(LMAction)a;
- (void)takeFocus;                   /* shown: the keyboard has the focus */
@end
