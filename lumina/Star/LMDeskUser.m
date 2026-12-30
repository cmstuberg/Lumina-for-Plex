#import "LMDeskUser.h"
#import "LMDeskStyle.h"

@interface LMUserView (DeskAccess)
- (void)layoutPin;
- (void)layoutPicker;
@end

#define FACE     180.0
#define FACE_GAP 70.0

@implementation LMDeskUser

- (id)initWithFrame:(NSRect)f
{
    if ((self = [super initWithFrame:f])) {
        CGImageRef im = LMDeskArrowButton(40, NO, 0.18);
        root.backgroundColor = LMDeskPage();
        backBtn = [[CALayer layer] retain];
        backBtn.anchorPoint = CGPointMake(0, 0);
        backBtn.contents = (id)im;
        if (im) CGImageRelease(im);
        backBtn.frame = CGRectMake(24, f.size.height - 64, 40, 40);
        [root addSublayer:backBtn];
    }
    return self;
}

- (void)dealloc
{
    [backBtn release]; [tracking release];
    [super dealloc];
}

- (void)updateTrackingAreas
{
    if (tracking) {
        [self removeTrackingArea:tracking];
        [tracking release];
    }
    tracking = [[NSTrackingArea alloc] initWithRect:NSZeroRect
                                            options:NSTrackingMouseMoved | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect
                                              owner:self userInfo:nil];
    [self addTrackingArea:tracking];
    [super updateTrackingAreas];
}

- (void)setFrameSize:(NSSize)s
{
    [super setFrameSize:s];
    backBtn.frame = CGRectMake(24, s.height - 64, 40, 40);
}

/* what's under the point: 1000 = back, 0..n-1 a face, 2000+i a key, -1 nothing */
- (int)hitAt:(NSPoint)p
{
    double W = [self bounds].size.width, H = [self bounds].size.height;
    int i;
    if (NSPointInRect(p, NSInsetRect(NSRectFromCGRect(backBtn.frame), -6, -6)))
        return 1000;
    if (pinFor) {
        for (i = 0; i < 12; i++) {
            CATextLayer *t = [keys objectAtIndex:i];
            if (!t.hidden && i != 9 && NSPointInRect(p, NSRectFromCGRect(t.frame)))
                return 2000 + i;
        }
        return -1;
    }
    {
        int n = (int)[faces count];
        double x0 = (W - (n * FACE + (n - 1) * FACE_GAP) * k) / 2, cy = H / 2 + 20 * k, r = FACE * k / 2 * 1.1;
        for (i = 0; i < n; i++) {
            double cx = x0 + (i * (FACE + FACE_GAP) + FACE / 2) * k, dx = p.x - cx, dy = p.y - cy;
            if (dx * dx + dy * dy <= r * r)
                return i;
        }
    }
    return -1;
}

- (void)mouseMoved:(NSEvent *)e
{
    int h = [self hitAt:[self convertPoint:[e locationInWindow] fromView:nil]];
    if (busy)
        return;
    if (h >= 2000 && h - 2000 != keyFocus) {
        keyFocus = h - 2000;
        [self layoutPin];
    } else if (h >= 0 && h < 1000 && h != focus) {
        focus = h;
        [self layoutPicker];
    }
}

- (void)mouseDown:(NSEvent *)e
{
    downHit = [self hitAt:[self convertPoint:[e locationInWindow] fromView:nil]];
}

- (void)mouseUp:(NSEvent *)e
{
    int h = [self hitAt:[self convertPoint:[e locationInWindow] fromView:nil]];
    if (h != downHit || h < 0)
        return;
    if (h == 1000)
        [self performAction:LMActBack];
    else if (h >= 2000) {
        keyFocus = h - 2000;
        [self performAction:LMActSelect];
    } else {
        focus = h;
        [self performAction:LMActSelect];
    }
}

@end
