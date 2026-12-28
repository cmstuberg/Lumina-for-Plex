/* LMScreenSaverView: Lumina's screensaver (Settings > Experience > Screen Saver).
 * The backdrop art of what's on Home, one after another (a slow crossfade every 12 s),
 * the title at the foot and the clock at the top. Any key or mouse movement ends it, and
 * that key does nothing else. Two picture layers, no sublayers (the GeForce rules). */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>

@interface LMScreenSaverView : NSView {
    CALayer      *root, *imgA, *imgB;
    CATextLayer  *titleL, *clockL;
    NSArray      *entries;           /* LMEntry with a backdrop */
    NSTimer      *timer;
    id            owner;
    BOOL          frontIsA;
    int           shownCount;
    double        k;
}
- (void)setOwner:(id)o;              /* told saverEnded when a key ends it */
- (void)startWith:(NSArray *)list;
- (void)stop;
- (BOOL)running;
@end

@interface NSObject (LMScreenSaverOwner)
- (void)saverEnded;
@end
