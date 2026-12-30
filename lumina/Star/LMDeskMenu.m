#import "LMDeskMenu.h"
#import "LMDeskStyle.h"
#import "LMDraw.h"

#define ROW_H  32.0
#define PAD    6.0
#define MIN_W  170.0

@interface LMDeskMenu (Private)
- (void)showRow:(int)i;
- (void)choose:(int)r;
@end

@implementation LMDeskMenu

- (id)initWithFrame:(NSRect)f
{
    if ((self = [super initWithFrame:f])) {
        root = [[CALayer layer] retain];
        root.frame = CGRectMake(0, 0, f.size.width, f.size.height);
        panel = [CALayer layer];
        panel.anchorPoint = CGPointMake(0, 0);
        panel.backgroundColor = LMDeskColor(0.169, 0.196, 0.212, 1);
        panel.hidden = YES;
        [root addSublayer:panel];
        hi = [CALayer layer];
        hi.anchorPoint = CGPointMake(0, 0);
        hi.backgroundColor = LMGrey(1, 0.10);
        hi.hidden = YES;
        [root addSublayer:hi];
        rowLabels = [[NSMutableArray alloc] init];
        hover = focus = -1;
        [self setLayer:root];
        [self setWantsLayer:YES];
    }
    return self;
}

- (void)dealloc
{
    [root release]; [rowLabels release]; [titles release]; [tracking release];
    [super dealloc];
}

- (BOOL)isOpen { return open; }
- (BOOL)acceptsFirstResponder { return NO; }

- (void)setFrameSize:(NSSize)s
{
    [super setFrameSize:s];
    root.frame = CGRectMake(0, 0, s.width, s.height);
}

- (void)updateTrackingAreas
{
    if (tracking) {
        [self removeTrackingArea:tracking];
        [tracking release];
    }
    tracking = [[NSTrackingArea alloc] initWithRect:NSZeroRect
                                            options:NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect
                                              owner:self userInfo:nil];
    [self addTrackingArea:tracking];
    [super updateTrackingAreas];
}

- (void)showTitles:(NSArray *)t at:(NSPoint)topLeft in:(NSView *)container target:(id)tg selector:(SEL)sel
{
    double H = [container bounds].size.height, W = MIN_W, h;
    int i;
    CALayer *l;
    [titles autorelease];
    titles = [t copy];
    target = tg;
    action = sel;
    for (i = 0; i < (int)[titles count]; i++)
        W = MAX(W, LMTextWidth([titles objectAtIndex:i], 14, NO) + 44);
    h = [titles count] * ROW_H + 2 * PAD;
    [self removeFromSuperview];
    [self setFrame:[container bounds]];
    [container addSubview:self positioned:NSWindowAbove relativeTo:nil];
    while ((l = [rowLabels lastObject])) {
        [l removeFromSuperlayer];
        [rowLabels removeLastObject];
    }
    /* keep the panel inside the window */
    topLeft.x = MAX(8, MIN([container bounds].size.width - W - 8, topLeft.x));
    origin = NSMakePoint(topLeft.x, H - topLeft.y);
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    panel.frame = CGRectMake(origin.x, origin.y - h, W, h);
    panel.zPosition = 1;
    hi.zPosition = 2;
    for (i = 0; i < (int)[titles count]; i++) {
        CATextLayer *x = LMDeskLabel(14, NO, 0.94);
        x.string = [titles objectAtIndex:i];
        x.frame = CGRectMake(origin.x + 18, origin.y - PAD - (i + 1) * ROW_H + 7, W - 30, 20);
        x.zPosition = 3;
        [root addSublayer:x];
        [rowLabels addObject:x];
    }
    panel.hidden = NO;
    hi.hidden = YES;
    [CATransaction commit];
    open = YES;
    hover = -1;
    focus = 0;
    [self showRow:0];
}

- (CGRect)rowRect:(int)i
{
    return CGRectMake(panel.frame.origin.x, origin.y - PAD - (i + 1) * ROW_H, panel.frame.size.width, ROW_H);
}

- (void)showRow:(int)i
{
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    if (i >= 0 && i < (int)[titles count]) {
        hi.frame = [self rowRect:i];
        hi.hidden = NO;
    } else
        hi.hidden = YES;
    [CATransaction commit];
}

- (int)rowAt:(NSPoint)p
{
    int i;
    for (i = 0; i < (int)[titles count]; i++)
        if (NSPointInRect(p, NSRectFromCGRect([self rowRect:i])))
            return i;
    return -1;
}

- (void)close
{
    if (!open)
        return;
    open = NO;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    panel.hidden = YES;
    hi.hidden = YES;
    [CATransaction commit];
    [self removeFromSuperview];
}

- (NSView *)hitTest:(NSPoint)p
{
    return open ? self : nil;                    /* modal while open: any click is ours */
}

- (void)mouseMoved:(NSEvent *)e
{
    int r = [self rowAt:[self convertPoint:[e locationInWindow] fromView:nil]];
    if (r != hover) {
        hover = r;
        focus = r >= 0 ? r : focus;
        [self showRow:r >= 0 ? r : -1];
    }
}

- (void)mouseDown:(NSEvent *)e
{
    int r = [self rowAt:[self convertPoint:[e locationInWindow] fromView:nil]];
    if (r < 0) {
        [self close];
        return;
    }
    [self choose:r];
}

- (void)choose:(int)r
{
    id t = target;
    SEL a = action;
    [self close];
    if ([t respondsToSelector:a])
        [t performSelector:a withObject:[NSNumber numberWithInt:r]];
}

- (BOOL)performAction:(LMAction)a
{
    int n = (int)[titles count];
    if (!open)
        return NO;
    if (a == LMActUp && focus > 0) focus--;
    else if (a == LMActDown && focus < n - 1) focus++;
    else if (a == LMActSelect) {
        [self choose:focus];
        return YES;
    } else if (a == LMActBack || a == LMActMenu || a == LMActLeft || a == LMActRight) {
        [self close];
        return YES;
    }
    [self showRow:focus];
    return YES;
}

@end
