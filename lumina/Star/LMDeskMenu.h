/* LMDeskMenu: a popup menu in the Desktop skin (Plex Web's: dark #2b3236 panel, 14 pt rows,
 * a lighter row under the mouse). Opened under a button; a click on a row chooses it, a click
 * anywhere else (or Esc) closes it. Arrow keys and Return work too. One instance per
 * screen; it goes over everything in the window while open and is hit-transparent when not.
 *
 *   [menu showTitles:titles at:NSMakePoint(x, yTopFromWindowTop) in:[window contentView]
 *             target:self selector:@selector(menuChose:)];
 *   - (void)menuChose:(NSNumber *)index;     // index into titles; not called when dismissed
 */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import "LMInput.h"

@interface LMDeskMenu : NSView {
    CALayer        *root, *panel, *hi;
    NSMutableArray *rowLabels;
    NSArray        *titles;
    id              target;
    SEL             action;
    int             hover, focus;
    BOOL            open;
    NSTrackingArea *tracking;
    NSPoint         origin;               /* the panel's top left, y from the bottom of this view */
}
- (void)showTitles:(NSArray *)t at:(NSPoint)topLeft in:(NSView *)container target:(id)tg selector:(SEL)sel;
- (BOOL)isOpen;
- (void)close;
- (BOOL)performAction:(LMAction)a;
@end
