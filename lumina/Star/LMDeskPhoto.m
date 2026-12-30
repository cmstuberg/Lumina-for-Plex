#import "LMDeskPhoto.h"
#import "LMDeskStyle.h"
#import "LMDraw.h"

@interface LMDeskPhoto (Private)
- (void)layoutControls;
- (void)hideControls;
@end

enum { PBack = 1, PPrev, PNext, PPlay, PInfo };

@implementation LMDeskPhoto

- (CALayer *)roundButton:(int)d icon:(NSString *)name
{
    CGImageRef c = LMDeskCircle(d, 0.05, 0.05, 0.05, 0.62, 0, 1, 1, 1), ic = LMIconImage(name, d * 0.5, 0.97, 0.97, 0.97, 1);
    CALayer *b = [CALayer layer];
    b.anchorPoint = CGPointMake(0, 0);
    b.bounds = CGRectMake(0, 0, d, d);
    b.contents = (id)c;
    if (c) CGImageRelease(c);
    if (ic) {
        CALayer *g = [CALayer layer];
        g.frame = CGRectMake(d * 0.25, d * 0.25, d * 0.5, d * 0.5);
        g.contents = (id)ic;
        [b addSublayer:g];
        CGImageRelease(ic);
    }
    b.zPosition = 20;
    b.hidden = YES;
    [root addSublayer:b];
    return b;
}

- (CALayer *)arrowButton:(int)d right:(BOOL)r
{
    CGImageRef im = LMDeskArrowButton(d, r, 0.28);
    CALayer *b = [CALayer layer];
    b.anchorPoint = CGPointMake(0, 0);
    b.bounds = CGRectMake(0, 0, d, d);
    b.contents = (id)im;
    if (im) CGImageRelease(im);
    b.zPosition = 20;
    b.hidden = YES;
    [root addSublayer:b];
    return b;
}

- (id)initWithFrame:(NSRect)f
{
    if ((self = [super initWithFrame:f])) {
        backBtn = [[self arrowButton:44 right:NO] retain];
        prevBtn = [[self arrowButton:56 right:NO] retain];
        nextBtn = [[self arrowButton:56 right:YES] retain];
        playBtn = [[self roundButton:48 icon:@"play"] retain];
        infoBtn = [[self roundButton:48 icon:@"queue"] retain];
        [self layoutControls];
    }
    return self;
}

- (void)dealloc
{
    [backBtn release]; [prevBtn release]; [nextBtn release]; [playBtn release]; [infoBtn release]; [tracking release];
    [super dealloc];
}

- (void)layoutControls
{
    double W = [self bounds].size.width, H = [self bounds].size.height;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    backBtn.frame = CGRectMake(24, H - 24 - 44, 44, 44);
    prevBtn.frame = CGRectMake(24, (H - 56) / 2, 56, 56);
    nextBtn.frame = CGRectMake(W - 24 - 56, (H - 56) / 2, 56, 56);
    playBtn.frame = CGRectMake(W / 2 - 54, 28, 48, 48);
    infoBtn.frame = CGRectMake(W / 2 + 6, 28, 48, 48);
    [CATransaction commit];
}

- (void)setFrameSize:(NSSize)s
{
    [super setFrameSize:s];
    [self layoutControls];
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

- (void)showControls:(BOOL)on
{
    CALayer *all[5];
    int i;
    all[0] = backBtn; all[1] = prevBtn; all[2] = nextBtn; all[3] = playBtn; all[4] = infoBtn;
    controlsShown = on;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    for (i = 0; i < 5; i++)
        all[i].hidden = !on;
    {   /* the slideshow button shows what a click would do */
        CGImageRef c = LMDeskCircle(48, 0.05, 0.05, 0.05, 0.62, 0, 1, 1, 1), ic = LMIconImage(slideshow ? @"pause" : @"play", 24, 0.97, 0.97, 0.97, 1);
        playBtn.contents = (id)c;
        if (c) CGImageRelease(c);
        [[[playBtn sublayers] lastObject] setContents:(id)ic];
        if (ic) CGImageRelease(ic);
    }
    [CATransaction commit];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideControls) object:nil];
    if (on)
        [self performSelector:@selector(hideControls) withObject:nil afterDelay:3.5];
}

- (void)hideControls { [self showControls:NO]; }

- (int)hitAt:(NSPoint)p
{
    CGPoint q = NSPointToCGPoint(p);
    if (!controlsShown)
        return 0;
    if (CGRectContainsPoint(CGRectInset(backBtn.frame, -6, -6), q)) return PBack;
    if (CGRectContainsPoint(CGRectInset(prevBtn.frame, -8, -8), q)) return PPrev;
    if (CGRectContainsPoint(CGRectInset(nextBtn.frame, -8, -8), q)) return PNext;
    if (CGRectContainsPoint(CGRectInset(playBtn.frame, -6, -6), q)) return PPlay;
    if (CGRectContainsPoint(CGRectInset(infoBtn.frame, -6, -6), q)) return PInfo;
    return 0;
}

- (void)mouseMoved:(NSEvent *)e
{
    [self showControls:YES];
}

- (void)mouseDown:(NSEvent *)e
{
    downHit = [self hitAt:[self convertPoint:[e locationInWindow] fromView:nil]];
}

- (void)mouseUp:(NSEvent *)e
{
    int h = [self hitAt:[self convertPoint:[e locationInWindow] fromView:nil]];
    if (h != downHit)
        return;
    if (h == PBack) [self performAction:LMActBack];
    else if (h == PPrev) { [self performAction:LMActLeft]; [self showControls:YES]; }
    else if (h == PNext) { [self performAction:LMActRight]; [self showControls:YES]; }
    else if (h == PPlay) { [self performAction:LMActSelect]; [self showControls:YES]; }
    else if (h == PInfo) { [self performAction:LMActUp]; [self showControls:YES]; }
    else
        [self showControls:!controlsShown];          /* a click on the photo: controls on / off */
}

@end
