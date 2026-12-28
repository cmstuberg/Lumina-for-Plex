#import "LMPhotoView.h"
#import "LMLibrary.h"
#import "LMDraw.h"
#import <Carbon/Carbon.h>
#import <ApplicationServices/ApplicationServices.h>

/* Settings > Photos > Slideshow Speed (seconds a photo shows) */
static NSString *LMSlideSeconds(void)
{
    NSString *v = [[NSUserDefaults standardUserDefaults] stringForKey:@"LMSlideSeconds"];
    return [v intValue] > 0 ? v : @"5";
}

@interface LMPhotoView (Private)
- (void)load:(int)i;
- (void)showIndex:(int)i;
- (void)layoutInfo;
@end

/* a CGImage held in an NSObject (for the cache dictionary) */
@interface LMImageBox : NSObject { @public CGImageRef image; }
@end
@implementation LMImageBox
- (void)dealloc { if (image) CGImageRelease(image); [super dealloc]; }
@end

@implementation LMPhotoView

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
        cache = [[NSMutableDictionary alloc] init];
        root = [[CALayer layer] retain];
        root.frame = CGRectMake(0, 0, W, H);
        root.backgroundColor = LMGrey(0, 1);
        imgA = [CALayer layer];
        imgB = [CALayer layer];
        imgA.frame = root.frame;
        imgB.frame = root.frame;
        imgA.contentsGravity = kCAGravityResizeAspect;
        imgB.contentsGravity = kCAGravityResizeAspect;
        imgB.opacity = 0;
        [root addSublayer:imgA];
        [root addSublayer:imgB];
        {   /* the info: a soft band at the foot */
            NSImage *g = [[[NSImage alloc] initWithSize:NSMakeSize(8, 128)] autorelease];
            NSGradient *gr = [[[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedWhite:0 alpha:0.85]
                                                           endingColor:[NSColor colorWithCalibratedWhite:0 alpha:0]] autorelease];
            CGImageRef gi;
            [g lockFocus];
            [gr drawInRect:NSMakeRect(0, 0, 8, 128) angle:90];
            [g unlockFocus];
            gi = LMCardImage(g, 8, 128, 0);
            infoBg = [CALayer layer];
            infoBg.anchorPoint = CGPointMake(0, 0);
            infoBg.frame = CGRectMake(0, 0, W, 260 * k);
            infoBg.contents = (id)gi;
            CGImageRelease(gi);
            [root addSublayer:infoBg];
        }
        titleL = [self text:40 * k white:1];
        titleL.frame = CGRectMake(60 * k, 96 * k, W - 120 * k, 54 * k);
        subL = [self text:26 * k white:0.75];
        subL.frame = CGRectMake(60 * k, 56 * k, W - 120 * k, 36 * k);
        stateL = [self text:26 * k white:0.9];
        stateL.alignmentMode = kCAAlignmentRight;
        stateL.frame = CGRectMake(W - 560 * k, 56 * k, 500 * k, 36 * k);
        [root addSublayer:titleL];
        [root addSublayer:subL];
        [root addSublayer:stateL];
        [self setLayer:root];
        [self setWantsLayer:YES];
        [self setHidden:YES];
    }
    return self;
}

- (void)dealloc
{
    [timer invalidate]; [timer release];
    [root release]; [cache release]; [list release]; [provider release];
    [super dealloc];
}

- (void)setDelegate:(id)d { delegate = d; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)isOpaque { return YES; }

- (int)count
{
    return provider ? [provider photoCount] : (int)[list count];
}

- (LMEntry *)entryAt:(int)i
{
    if (i < 0 || i >= [self count])
        return nil;
    if (provider)
        return [provider photoAt:i];
    {
        id e = [list objectAtIndex:i];
        return [e isKindOfClass:[LMEntry class]] ? e : nil;
    }
}

/* ---- loading: the original, scaled by the server to fit the screen ---- */

static NSString *originalOf(LMEntry *e)
{
    NSArray *media = [[[e item] dictionary] objectForKey:@"Media"];
    NSArray *parts = [media isKindOfClass:[NSArray class]] && [media count] ? [[media objectAtIndex:0] objectForKey:@"Part"] : nil;
    NSString *key = [parts isKindOfClass:[NSArray class]] && [parts count] ? [[parts objectAtIndex:0] objectForKey:@"key"] : nil;
    return key ? key : [[e item] thumb];
}

- (void)loadThread:(NSArray *)a
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    LMEntry *e = [a objectAtIndex:0];
    PKClient *c = [[e server] client];
    int w = [[a objectAtIndex:2] intValue], h = [[a objectAtIndex:3] intValue];
    NSString *path = [NSString stringWithFormat:@"/photo/:/transcode?%@", PKQueryString([NSDictionary dictionaryWithObjectsAndKeys:
                       originalOf(e), @"url", [NSString stringWithFormat:@"%d", w], @"width",
                       [NSString stringWithFormat:@"%d", h], @"height", @"0", @"minSize", @"1", @"upscale", nil])];
    PKHTTPResponse *r = PKHTTPPerform(@"GET", [[c baseURL] stringByAppendingString:path], [c headers], nil, NULL);
    LMImageBox *box = [[[LMImageBox alloc] init] autorelease];
    if ([r ok] && [[r data] length]) {
        /* drawn into a plain bitmap of its own (a copy, not the decoder's image: the
           GeForce rules on 10.5) */
        CGImageSourceRef src = CGImageSourceCreateWithData((CFDataRef)[r data], NULL);
        CGImageRef im = src ? CGImageSourceCreateImageAtIndex(src, 0, NULL) : NULL;
        if (im) {
            size_t iw = CGImageGetWidth(im), ih = CGImageGetHeight(im);
            CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
            CGContextRef ctx = CGBitmapContextCreate(NULL, iw, ih, 8, iw * 4, cs, kCGImageAlphaNoneSkipFirst);
            if (ctx) {
                CGContextDrawImage(ctx, CGRectMake(0, 0, iw, ih), im);
                box->image = CGBitmapContextCreateImage(ctx);
                CGContextRelease(ctx);
            }
            CGColorSpaceRelease(cs);
            CGImageRelease(im);
        }
        if (src) CFRelease(src);
    } else
        NSLog(@"Lumina: photo %@ didn't load (HTTP %d)", [e title], [r status]);
    [self performSelectorOnMainThread:@selector(loaded:) withObject:
     [NSArray arrayWithObjects:box, [a objectAtIndex:1], [a objectAtIndex:4], nil] waitUntilDone:NO];
    [pool release];
}

- (void)load:(int)i
{
    LMEntry *e = [self entryAt:i];
    NSNumber *key = [NSNumber numberWithInt:i];
    if (!e || [cache objectForKey:key])
        return;
    [cache setObject:[NSNull null] forKey:key];      /* asked */
    [NSThread detachNewThreadSelector:@selector(loadThread:) toTarget:self withObject:
     [NSArray arrayWithObjects:e, key, [NSNumber numberWithInt:(int)[self bounds].size.width],
      [NSNumber numberWithInt:(int)[self bounds].size.height], [NSNumber numberWithInt:generation], nil]];
}

- (void)loaded:(NSArray *)a
{
    LMImageBox *box = [a objectAtIndex:0];
    NSNumber *key = [a objectAtIndex:1];
    if ([[a objectAtIndex:2] intValue] != generation)
        return;
    if (!box->image) {
        [cache setObject:@"failed" forKey:key];     /* the server can't make it: don't ask again */
        if ([key intValue] == index) {
            stateL.string = @"Your server can't show this photo";
            infoShown = YES;
            [self layoutInfo];
        }
        return;
    }
    [cache setObject:box forKey:key];
    if ([key intValue] == index)
        [self showIndex:index];
}

/* keep the current, the one before and the next two; drop the rest */
- (void)trimCache
{
    NSEnumerator *e = [[cache allKeys] objectEnumerator];
    NSNumber *n;
    while ((n = [e nextObject]))
        if ([n intValue] < index - 1 || [n intValue] > index + 2)
            [cache removeObjectForKey:n];
}

/* ---- showing ---- */

- (void)layoutInfo
{
    LMEntry *e = [self entryAt:index];
    PKItem *it = [e item];
    NSMutableArray *bits = [NSMutableArray array];
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    titleL.string = e ? [e title] : @"";
    if ([it string:@"originallyAvailableAt"]) [bits addObject:[it string:@"originallyAvailableAt"]];
    [bits addObject:[NSString stringWithFormat:@"%d of %d", index + 1, [self count]]];
    subL.string = [bits componentsJoinedByString:@"   ·   "];
    if (slideshow)
        stateL.string = [NSString stringWithFormat:@"Slideshow · %@ s%@", LMSlideSeconds(),
                         [[[NSUserDefaults standardUserDefaults] stringForKey:@"LMSlideOrder"] isEqual:@"Shuffle"] ? @" · shuffle" : @""];
    else if (![stateL.string hasPrefix:@"Your server"])
        stateL.string = @"Return: slideshow";
    infoBg.hidden = titleL.hidden = subL.hidden = stateL.hidden = !infoShown;
    [CATransaction commit];
}

- (void)showIndex:(int)i
{
    LMImageBox *box = [cache objectForKey:[NSNumber numberWithInt:i]];
    CALayer *from = frontIsA ? imgA : imgB, *to = frontIsA ? imgB : imgA;
    index = i;
    [self load:i];
    [self load:i + 1];                                   /* the next, ahead of time */
    [self load:i - 1];
    [self trimCache];
    [self layoutInfo];
    if ([box isEqual:@"failed"]) {
        stateL.string = @"Your server can't show this photo";
        infoShown = YES;
        [self layoutInfo];
        lastShown = [NSDate timeIntervalSinceReferenceDate] - [LMSlideSeconds() doubleValue] + 1;   /* slideshow: on soon */
        return;
    }
    if (![box isKindOfClass:[LMImageBox class]])
        return;                                          /* shown when it arrives */
    if ([stateL.string hasPrefix:@"Your server"])
        stateL.string = @"";
    [CATransaction begin];
    [CATransaction setValue:[NSNumber numberWithFloat:0.6f] forKey:kCATransactionAnimationDuration];
    to.contents = (id)box->image;
    to.opacity = 1;
    from.opacity = 0;
    [CATransaction commit];
    frontIsA = !frontIsA;
    lastShown = [NSDate timeIntervalSinceReferenceDate];
}

- (void)showFrom:(id)p list:(NSArray *)entries index:(int)i
{
    [provider autorelease];
    provider = [p retain];
    [list autorelease];
    list = [entries retain];
    [cache removeAllObjects];
    generation++;
    slideshow = NO;
    infoShown = YES;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    imgA.contents = nil;
    imgB.contents = nil;
    imgA.opacity = 1;
    imgB.opacity = 0;
    frontIsA = YES;
    [CATransaction commit];
    [self setHidden:NO];
    [[self window] makeFirstResponder:self];
    [self showIndex:MAX(0, i)];
    [self performSelector:@selector(hideInfo) withObject:nil afterDelay:4];
    if (!timer)
        timer = [[NSTimer scheduledTimerWithTimeInterval:0.5 target:self selector:@selector(tick:) userInfo:nil repeats:YES] retain];
}

- (void)hideInfo
{
    if (!slideshow || YES) {
        infoShown = NO;
        [self layoutInfo];
    }
}

- (void)step:(int)d
{
    int n = [self count], to;
    if (n <= 0)
        return;
    if (slideshow && [[[NSUserDefaults standardUserDefaults] stringForKey:@"LMSlideOrder"] isEqual:@"Shuffle"] && d > 0)
        to = (int)(random() % n);
    else
        to = (index + d + n) % n;                        /* wraps at either end */
    [self showIndex:to];
}

/* the slideshow clock; also keeps the display awake while it runs */
- (void)tick:(NSTimer *)t
{
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if ([self isHidden] || !slideshow)
        return;
    if ((int)now % 30 == 0)
        UpdateSystemActivity(UsrActivity);
    if (now - lastShown >= [LMSlideSeconds() doubleValue])
        [self step:1];
}

- (BOOL)performAction:(LMAction)a
{
    switch (a) {
    case LMActLeft:
    case LMActPrevious:
        [self step:-1];
        return YES;
    case LMActRight:
    case LMActNext:
        [self step:1];
        return YES;
    case LMActSelect:
    case LMActPlayPause:
        slideshow = !slideshow;
        srandom((unsigned)time(NULL));
        lastShown = [NSDate timeIntervalSinceReferenceDate];
        infoShown = YES;
        [self layoutInfo];
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideInfo) object:nil];
        [self performSelector:@selector(hideInfo) withObject:nil afterDelay:3];
        NSLog(@"Lumina: slideshow %@ at photo %d", slideshow ? @"on" : @"off", index + 1);
        return YES;
    case LMActUp:
    case LMActDown:
        infoShown = !infoShown;
        [self layoutInfo];
        return YES;
    case LMActBack:
    case LMActMenu:
        slideshow = NO;
        generation++;
        [cache removeAllObjects];
        [self setHidden:YES];
        if ([delegate respondsToSelector:@selector(photosClosed:)])
            [delegate photosClosed:index];
        return YES;
    default:
        return YES;
    }
}

- (void)keyDown:(NSEvent *)e
{
    [self performAction:LMActionForKey(e)];
}
@end
