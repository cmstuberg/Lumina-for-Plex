/* LMUserView: Plex Home's "Select User" screen and its PIN pad (slice 7).
 *
 *   picker   the Home's users as round pictures in a row, names under them, a lock on
 *            those with a PIN; Left/Right, Return chooses, Esc goes back
 *   PIN      four dots and a keypad (1-9, 0, delete); arrows and Return, or the
 *            keyboard's digits and Backspace; the fourth digit sends it; Esc: the picker
 *
 * The app does the switching (LMSession switchToUser:pin:) and tells this view whether
 * it worked (pinRefused:). Pictures come from plex.tv; a user without one gets a circle
 * in a colour of their own with their initial. */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import "LMInput.h"

@interface NSObject (LMUserViewDelegate)
- (void)userChose:(NSDictionary *)user pin:(NSString *)pin;   /* pin nil: no PIN needed */
- (void)userViewClosed;
@end

@interface LMUserView : NSView {
    id              delegate;
    CALayer        *root;
    CATextLayer    *titleL, *noteL;
    NSMutableArray *faces;           /* per user: picture layer, name, lock */
    NSMutableArray *keys;            /* the keypad: CATextLayers */
    NSMutableArray *dots;
    NSArray        *users;
    NSDictionary   *pinFor;          /* the user the PIN pad is for */
    NSMutableString *pin;
    int             focus, keyFocus;
    BOOL            busy;
    double          k;
}
- (void)setDelegate:(id)d;
- (void)showUsers:(NSArray *)list current:(NSString *)uuid;
- (void)pinRefused:(NSString *)why;   /* the switch didn't work: say why, empty the dots */
- (BOOL)performAction:(LMAction)a;
@end
