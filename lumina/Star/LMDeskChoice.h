/* LMDeskChoice: the Desktop skin's pop-up dialog (Plex Web's modal): a card in the middle of a
 * dimmed page with a title, an optional line under it and a column of buttons (hover and click,
 * or Up/Down and Return); a picture beside them for Share's QR code; a round close button
 * and a click outside the card cancel it; Esc too. A long list (the channel list) gets a
 * draggable bar. Same API as LMChoiceView, so the controller uses either. */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import "LMInput.h"

@interface LMDeskChoice : NSView {
    CALayer        *root, *card, *highlight, *picL, *vTrack, *thumb, *closeBtn;
    CATextLayer    *titleL, *subL, *capL;
    NSMutableArray *rowLayers;       /* [bg, text] per visible row */
    NSArray        *choices;
    NSTrackingArea *tracking;
    id              target;
    SEL             chose, cancelled;
    int             focus, offset, hot, downKind;
    BOOL            dragging;
    double          dragOffset;
}
- (void)showTitle:(NSString *)title subtitle:(NSString *)sub choices:(NSArray *)list focus:(int)f
           target:(id)t chose:(SEL)c cancelled:(SEL)x;
- (NSArray *)choices;
- (id)target;
- (void)setChoices:(NSArray *)list;
- (void)setPicture:(CGImageRef)img caption:(NSString *)cap;
- (BOOL)performAction:(LMAction)a;
@end
