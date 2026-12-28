/* LMChoiceView: Plex HTPC's full-screen choice page: a title, an optional subtitle and a
 * centred column of wide buttons (the focused one white). Used for the rail's Options
 * (Unpin, Reorder) and More (every library, pin or unpin). Scrolls when the list is long.
 * One instance, shown over everything; Up/Down, Return chooses, Esc closes. */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import "LMInput.h"

@interface LMChoiceView : NSView {
    CALayer        *root, *highlight, *picL;
    CATextLayer    *titleL, *subL, *capL;
    NSMutableArray *rowLayers;       /* [bg, text] per visible row */
    NSArray        *choices;         /* NSStrings */
    id              target;
    SEL             chose, cancelled;
    int             focus, offset;
    double          k;
}
/* chose: gets an NSNumber (the index); cancelled: no argument */
- (void)showTitle:(NSString *)title subtitle:(NSString *)sub choices:(NSArray *)list focus:(int)f
           target:(id)t chose:(SEL)c cancelled:(SEL)x;
- (NSArray *)choices;
- (id)target;                    /* who the page is open for */
- (void)setChoices:(NSArray *)list;      /* new labels, same focus (e.g. Pin <-> Unpin) */
/* a picture left of the buttons with a caption under it (Share: the QR code and its link);
   call after showTitle:, which clears it. NULL removes it. */
- (void)setPicture:(CGImageRef)img caption:(NSString *)cap;
- (BOOL)performAction:(LMAction)a;
@end
