/* LMPhotoView: photos full screen, and slideshows (slice 6).
 *
 *   Left / Right   the previous / next photo (a short crossfade)
 *   Return, space  slideshow on / off (Settings > Photos: speed, order)
 *   Up / Down      the photo's name, date and place in the list (shows by itself a moment)
 *   Esc            back
 *
 * The server scales each photo to the screen (/photo/:/transcode of the original file,
 * fitted, not cropped); the next one is fetched ahead. Photos come from a provider (the
 * library wall, which loads more as you go) or a plain list (a row on Home).
 * Two image layers crossfade; neither has sublayers (the Cube's GeForce rules). */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import "LMInput.h"

@class LMEntry;

@interface NSObject (LMPhotoProvider)
- (int)photoCount;
- (LMEntry *)photoAt:(int)i;         /* nil while its page loads (asking loads it) */
@end

@interface NSObject (LMPhotoViewDelegate)
- (void)photosClosed:(int)atIndex;
@end

@interface LMPhotoView : NSView {
    id              delegate, provider;
    NSArray        *list;
    CALayer        *root, *imgA, *imgB, *infoBg;
    CATextLayer    *titleL, *subL, *stateL;
    BOOL            frontIsA, slideshow, infoShown;
    int             index, generation;
    NSMutableDictionary *cache;      /* index -> CGImage wrapper (current and next) */
    NSTimer        *timer;
    double          lastShown, k;
}
- (void)setDelegate:(id)d;
- (void)showFrom:(id)providerOrNil list:(NSArray *)entriesOrNil index:(int)i;
- (BOOL)performAction:(LMAction)a;
@end
