/* LMDeskPhoto: the Desktop skin's photo viewer: the HTPC viewer (crossfades, slideshow, the
 * photo's name and place) with controls for the mouse. Move the mouse and round buttons fade
 * in: "<" ">" at the sides for the previous and next photo, play/pause for the slideshow and
 * an info button along the bottom, a round "<" at the top left to go back. They hide again
 * after a few seconds of rest. A click on the photo itself shows or hides them. */
#import "LMPhotoView.h"

@interface LMDeskPhoto : LMPhotoView {
    CALayer        *prevBtn, *nextBtn, *playBtn, *infoBtn, *backBtn;
    NSTrackingArea *tracking;
    int             downHit, hover;
    BOOL            controlsShown;
}
@end
