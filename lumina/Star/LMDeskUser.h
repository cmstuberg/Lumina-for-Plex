/* LMDeskUser: the Desktop skin's "Who's watching?" screen and PIN pad: the HTPC picker (its
 * faces, keypad and PIN logic) on the Desktop page colour, with the mouse: hover a face or a key
 * to focus it, click to choose it, and a round "<" at the top left to go back. */
#import "LMUserView.h"

@interface LMDeskUser : LMUserView {
    CALayer        *backBtn;
    NSTrackingArea *tracking;
    int             downHit;
}
@end
