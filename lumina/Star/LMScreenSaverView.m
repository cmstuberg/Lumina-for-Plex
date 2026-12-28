#import "LMScreenSaverView.h"
#import "LMLibrary.h"
#import "LMArt.h"
#import "LMDraw.h"

#define EACH 12.0

@implementation LMScreenSaverView

- (CATextLayer *)text:(double)size white:(double)w
{
    CATextLayer *t = [CATextLayer layer];
    t.font = (CFTypeRef)[NSFont systemFontOfSize:size];
    t.fontSize = size;
    t.foregroundColor = LMGrey(w, 1);
    t.anchorPoint = CGPointMake(0, 0);
    t.truncationMode = kCATruncationEnd;
    return t;
}

- (id)initWithFrame:(NSRect)f
{
    if ((self = [super initWithFrame:f])) {
        double W = f.size.width, H = f.size.height;
        k = H / 1080.0;
        root = [[CALayer layer] retain];
        root.frame = CGRectMake(0, 0, W, H);
        root.backgroundColor = LMGrey(0, 1);
        imgA = [CALayer layer];
        imgB = [CALayer layer];
        imgA.frame = root.frame;
        imgB.frame = root.frame;
        imgA.contentsGravity = kCAGravityResizeAspectFill;
        imgB.contentsGravity = kCAGravityResizeAspectFill;
        imgA.opacity = 0;
        imgB.opacity = 0;
        [root addSublayer:imgA];
        [root addSublayer:imgB];
        {   /* soft dark bands, so the title and clock read over bright pictures (an image
               layer: no shadows on the GeForce) */
            int i;
            for (i = 0; i < 2; i++) {
                NSImage *g = [[[NSImage alloc] initWithSize:NSMakeSize(8, 128)] autorelease];
                NSGradient *gr = [[[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedWhite:0 alpha:0.6]
                                                               endingColor:[NSColor colorWithCalibratedWhite:0 alpha:0]] autorelease];
                CALayer *band = [CALayer layer];
                CGImageRef gi;
                [g lockFocus];
                [gr drawInRect:NSMakeRect(0, 0, 8, 128) angle:i ? -90 : 90];
                [g unlockFocus];
                gi = LMCardImage(g, 8, 128, 0);
                band.anchorPoint = CGPointMake(0, 0);
                band.frame = CGRectMake(0, i ? H - 200 * k : 0, W, 200 * k);
                band.contents = (id)gi;
                CGImageRelease(gi);
                [root addSublayer:band];
            }
        }
        titleL = [self text:40 * k white:0.9];
        titleL.frame = CGRectMake(70 * k, 60 * k, W - 140 * k, 54 * k);
        titleL.shadowOpacity = 0;
        clockL = [self text:34 * k white:0.85];
        clockL.alignmentMode = kCAAlignmentRight;
        clockL.frame = CGRectMake(W - 470 * k, H - 100 * k, 400 * k, 46 * k);
        [root addSublayer:titleL];
        [root addSublayer:clockL];
        [self setLayer:root];
        [self setWantsLayer:YES];
        [self setHidden:YES];
    }
    return self;
}

- (void)dealloc { [timer invalidate]; [timer release]; [root release]; [entries release]; [super dealloc]; }
- (void)setOwner:(id)o { owner = o; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)isOpaque { return YES; }
- (BOOL)running { return ![self isHidden]; }

- (void)gotArt:(NSImage *)img
{
    CALayer *from = frontIsA ? imgA : imgB, *to = frontIsA ? imgB : imgA;
    NSBitmapImageRep *rep = nil;
    CGImageRef c;
    NSEnumerator *e = [[img representations] objectEnumerator];
    id r;
    if ([self isHidden])
        return;
    while ((r = [e nextObject]))
        if ([r isKindOfClass:[NSBitmapImageRep class]])
            rep = r;
    if (!rep)
        return;
    c = CGImageCreateCopy([rep CGImage]);           /* a copy of the rep's image (10.5 rules) */
    if (!c)
        return;
    [CATransaction begin];
    [CATransaction setValue:[NSNumber numberWithFloat:2.0f] forKey:kCATransactionAnimationDuration];
    to.contents = (id)c;
    to.opacity = 1;
    from.opacity = 0;
    [CATransaction commit];
    CGImageRelease(c);
    frontIsA = !frontIsA;
}

- (void)next:(NSTimer *)t
{
    LMEntry *e;
    NSImage *img;
    clockL.string = LMClockString();
    if (![entries count])
        return;
    e = [entries objectAtIndex:random() % [entries count]];
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    titleL.string = [e title];
    [CATransaction commit];
    img = [[LMArt shared] image:[e fanartPath] client:[[e server] client] width:(int)[self bounds].size.width
                         height:(int)[self bounds].size.height for:self selector:@selector(gotArt:)];
    if (img)
        [self gotArt:img];
    shownCount++;
}

- (void)startWith:(NSArray *)list
{
    NSMutableArray *withArt = [NSMutableArray array];
    NSEnumerator *e = [list objectEnumerator];
    LMEntry *en;
    while ((en = [e nextObject]))
        if ([en isKindOfClass:[LMEntry class]] && [en fanartPath])
            [withArt addObject:en];
    [entries autorelease];
    entries = [withArt retain];
    srandom((unsigned)time(NULL));
    [self setHidden:NO];
    [[self window] makeFirstResponder:self];
    [NSCursor setHiddenUntilMouseMoves:YES];
    [self next:nil];
    if (!timer)
        timer = [[NSTimer scheduledTimerWithTimeInterval:EACH target:self selector:@selector(next:) userInfo:nil repeats:YES] retain];
    NSLog(@"Lumina: screensaver on (%lu pictures)", (unsigned long)[entries count]);
}

- (void)stop
{
    [timer invalidate];
    [timer release];
    timer = nil;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    imgA.opacity = 0;
    imgB.opacity = 0;
    imgA.contents = nil;
    imgB.contents = nil;
    [CATransaction commit];
    [self setHidden:YES];
    NSLog(@"Lumina: screensaver off");
}

- (void)keyDown:(NSEvent *)e
{
    [self stop];
    [owner saverEnded];
}
@end
