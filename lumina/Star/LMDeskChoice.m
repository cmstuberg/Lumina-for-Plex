#import "LMDeskChoice.h"
#import "LMDeskStyle.h"
#import "LMDraw.h"

#define ROWS     9
#define ROW_H    46.0
#define BTN_W    440.0
#define PIC      260.0
#define PIC_GAP  36.0
#define PAD      30.0

enum { KNone = 0, KRow, KClose, KOutside, KThumb };

@interface LMDeskChoice (Private)
- (void)layoutCard;
@end

@implementation LMDeskChoice

- (id)initWithFrame:(NSRect)f
{
    if ((self = [super initWithFrame:f])) {
        int i;
        hot = -1;
        root = [[CALayer layer] retain];
        root.frame = CGRectMake(0, 0, f.size.width, f.size.height);
        root.backgroundColor = LMGrey(0.05, 0.72);              /* the dimmed page behind */
        card = [CALayer layer];
        card.anchorPoint = CGPointMake(0, 0);
        card.backgroundColor = LMDeskPanel();
        card.cornerRadius = 6;
        [root addSublayer:card];
        titleL = LMDeskLabel(22, YES, 0.98);
        subL = LMDeskLabel(14, NO, 0.65);
        [card addSublayer:titleL];
        [card addSublayer:subL];
        highlight = [CALayer layer];
        highlight.anchorPoint = CGPointMake(0, 0);
        highlight.backgroundColor = LMGrey(1, 0.14);
        highlight.cornerRadius = 4;
        rowLayers = [[NSMutableArray alloc] init];
        for (i = 0; i < ROWS; i++) {
            CALayer *bg = [CALayer layer];
            CATextLayer *t = LMDeskLabel(16, NO, 0.95);
            bg.anchorPoint = CGPointMake(0, 0);
            bg.backgroundColor = LMGrey(1, 0.06);
            bg.cornerRadius = 4;
            [card addSublayer:bg];
            [rowLayers addObject:[NSArray arrayWithObjects:bg, t, nil]];
        }
        [card addSublayer:highlight];
        for (i = 0; i < ROWS; i++)
            [card addSublayer:[[rowLayers objectAtIndex:i] objectAtIndex:1]];
        picL = [CALayer layer];
        picL.anchorPoint = CGPointMake(0, 0);
        picL.hidden = YES;
        picL.magnificationFilter = kCAFilterNearest;
        [card addSublayer:picL];
        capL = LMDeskLabel(13, NO, 0.7);
        capL.alignmentMode = kCAAlignmentCenter;
        capL.hidden = YES;
        [card addSublayer:capL];
        vTrack = [CALayer layer];
        vTrack.anchorPoint = CGPointMake(0, 0);
        vTrack.backgroundColor = LMGrey(1, 0.08);
        vTrack.cornerRadius = 4;
        vTrack.hidden = YES;
        [card addSublayer:vTrack];
        thumb = [CALayer layer];
        thumb.anchorPoint = CGPointMake(0, 0);
        thumb.backgroundColor = LMGrey(1, 0.4);
        thumb.cornerRadius = 4;
        thumb.hidden = YES;
        [card addSublayer:thumb];
        {   /* the close button: a round "x" */
            CGImageRef c = LMDeskCircle(30, 1, 1, 1, 0.14, 0, 1, 1, 1), x = LMIconImage(@"close", 14, 0.95, 0.95, 0.95, 1);
            closeBtn = [CALayer layer];
            closeBtn.anchorPoint = CGPointMake(0, 0);
            closeBtn.bounds = CGRectMake(0, 0, 30, 30);
            closeBtn.contents = (id)c;
            if (c) CGImageRelease(c);
            if (x) {
                CALayer *g = [CALayer layer];
                g.frame = CGRectMake(8, 8, 14, 14);
                g.contents = (id)x;
                [closeBtn addSublayer:g];
                CGImageRelease(x);
            }
            [card addSublayer:closeBtn];
        }
        [self setLayer:root];
        [self setWantsLayer:YES];
        [self setHidden:YES];
    }
    return self;
}

- (void)dealloc
{
    [root release]; [rowLayers release]; [choices release]; [tracking release];
    [super dealloc];
}

- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)isOpaque { return NO; }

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

- (void)setFrameSize:(NSSize)s
{
    [super setFrameSize:s];
    root.frame = CGRectMake(0, 0, s.width, s.height);
    [self layoutCard];
}

/* ---- layout ---- */

- (BOOL)hasSub { return [subL.string length] > 0; }
- (int)shown { return MIN(ROWS, (int)[choices count]); }

- (CGRect)cardRect
{
    double W = [self bounds].size.width, H = [self bounds].size.height;
    BOOL pic = !picL.hidden;
    double cw = pic ? PAD * 2 + PIC + PIC_GAP + BTN_W : PAD * 2 + BTN_W + ([choices count] > ROWS ? 22 : 0);
    double rowsH = [self shown] * ROW_H, left = [self hasSub] ? 22 : 0;
    double ch = PAD + 30 + left + 18 + MAX(rowsH, pic ? PIC + 34 : 0) + PAD;
    return CGRectMake(floor((W - cw) / 2), floor((H - ch) / 2), cw, ch);
}

- (CGRect)rowRect:(int)i            /* in card coordinates */
{
    CGRect c = [self cardRect];
    double left = [self hasSub] ? 22 : 0, x = !picL.hidden ? PAD + PIC + PIC_GAP : PAD;
    double top = PAD + 30 + left + 18 + i * ROW_H;
    return CGRectMake(x, c.size.height - top - (ROW_H - 6), BTN_W, ROW_H - 6);
}

- (void)layoutCard
{
    CGRect c = [self cardRect];
    int i, n = (int)[choices count];
    BOOL pic = !picL.hidden;
    if (focus < offset)
        offset = focus;
    else if (focus >= offset + ROWS)
        offset = focus - ROWS + 1;
    offset = MAX(0, MIN(offset, MAX(0, n - ROWS)));
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    card.frame = c;
    titleL.frame = CGRectMake(PAD, c.size.height - PAD - 30, c.size.width - PAD * 2 - 40, 28);
    subL.frame = CGRectMake(PAD, c.size.height - PAD - 30 - 22, c.size.width - PAD * 2, 18);
    closeBtn.frame = CGRectMake(c.size.width - 14 - 30, c.size.height - 14 - 30, 30, 30);
    for (i = 0; i < ROWS; i++) {
        CALayer *bg = [[rowLayers objectAtIndex:i] objectAtIndex:0];
        CATextLayer *t = [[rowLayers objectAtIndex:i] objectAtIndex:1];
        int idx = offset + i;
        CGRect r = [self rowRect:i];
        bg.hidden = t.hidden = idx >= n;
        if (idx < n) {
            bg.frame = r;
            t.frame = CGRectMake(r.origin.x + 16, r.origin.y + (r.size.height - 20) / 2, r.size.width - 32, 20);
            t.string = [choices objectAtIndex:idx];
            t.foregroundColor = (idx == focus || idx == hot) ? LMDeskGold() : LMGrey(0.95, 1);
            bg.backgroundColor = LMGrey(1, idx == hot ? 0.12 : 0.06);
            if (idx == focus) {
                highlight.frame = r;
                highlight.backgroundColor = LMGrey(1, 0.14);
            }
        }
    }
    highlight.hidden = n == 0;
    if (pic) {
        picL.frame = CGRectMake(PAD, c.size.height - PAD - 30 - ([self hasSub] ? 22 : 0) - 18 - PIC, PIC, PIC);
        capL.frame = CGRectMake(PAD - 10, picL.frame.origin.y - 24, PIC + 20, 18);
    }
    if (n > ROWS) {
        double top = PAD + 30 + ([self hasSub] ? 22 : 0) + 18, th = ROWS * ROW_H - 6, h = MAX(30, th * ROWS / n), travel = th - h;
        vTrack.frame = CGRectMake(c.size.width - 20, c.size.height - top - th, 8, th);
        thumb.frame = CGRectMake(c.size.width - 20, c.size.height - top - h - travel * offset / MAX(1, n - ROWS), 8, h);
        vTrack.hidden = thumb.hidden = NO;
    } else
        vTrack.hidden = thumb.hidden = YES;
    [CATransaction commit];
}

- (void)showTitle:(NSString *)title subtitle:(NSString *)sub choices:(NSArray *)list focus:(int)f
           target:(id)t chose:(SEL)c cancelled:(SEL)x
{
    [choices autorelease];
    choices = [list retain];
    target = t;
    chose = c;
    cancelled = x;
    focus = MAX(0, MIN((int)[list count] - 1, f));
    offset = 0;
    hot = -1;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    titleL.string = title ? title : @"";
    subL.string = sub ? sub : @"";
    picL.hidden = YES;
    picL.contents = nil;
    capL.hidden = YES;
    [CATransaction commit];
    [self layoutCard];
    [self setHidden:NO];
    [[self window] makeFirstResponder:self];
}

- (void)setPicture:(CGImageRef)img caption:(NSString *)cap
{
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    picL.contents = (id)img;
    picL.hidden = img == NULL;
    capL.string = cap ? cap : @"";
    capL.hidden = img == NULL || ![cap length];
    [CATransaction commit];
    [self layoutCard];
}

- (id)target { return target; }
- (NSArray *)choices { return choices; }

- (void)setChoices:(NSArray *)list
{
    [choices autorelease];
    choices = [list retain];
    focus = MAX(0, MIN(focus, (int)[list count] - 1));
    [self layoutCard];
}

/* ---- the mouse ---- */

- (int)kindAt:(NSPoint)p row:(int *)row
{
    CGRect c = [self cardRect];
    int i;
    *row = -1;
    if (!CGRectContainsPoint(c, NSPointToCGPoint(p)))
        return KOutside;
    {
        NSPoint q = NSMakePoint(p.x - c.origin.x, p.y - c.origin.y);
        if (NSPointInRect(q, NSRectFromCGRect(CGRectInset(closeBtn.frame, -4, -4))))
            return KClose;
        if (!thumb.hidden && q.x >= vTrack.frame.origin.x - 6)
            return KThumb;
        for (i = 0; i < ROWS; i++) {
            CALayer *bg = [[rowLayers objectAtIndex:i] objectAtIndex:0];
            if (!bg.hidden && NSPointInRect(q, NSRectFromCGRect(bg.frame))) {
                *row = offset + i;
                return KRow;
            }
        }
    }
    return KNone;
}

- (void)mouseMoved:(NSEvent *)e
{
    int row, k = [self kindAt:[self convertPoint:[e locationInWindow] fromView:nil] row:&row];
    int nh = k == KRow ? row : -1;
    if (nh != hot) {
        hot = nh;
        if (nh >= 0)
            focus = nh;
        [self layoutCard];
    }
}

- (void)mouseExited:(NSEvent *)e
{
    if (hot >= 0) {
        hot = -1;
        [self layoutCard];
    }
}

- (void)mouseDown:(NSEvent *)e
{
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    int row, k = [self kindAt:p row:&row];
    downKind = k * 1000 + (row + 1);
    if (k == KThumb) {
        CGRect c = [self cardRect];
        double ty = c.origin.y + thumb.frame.origin.y, th = thumb.frame.size.height;
        if (p.y >= ty && p.y <= ty + th) {
            dragging = YES;
            dragOffset = p.y - ty;
        } else {
            focus = MAX(0, MIN((int)[choices count] - 1, focus + (p.y > ty ? -1 : 1) * ROWS));
            [self layoutCard];
        }
    }
}

- (void)mouseDragged:(NSEvent *)e
{
    if (dragging) {
        NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
        CGRect c = [self cardRect];
        double th = thumb.frame.size.height, track = ROWS * ROW_H - 6, travel = track - th;
        double topEdge = c.origin.y + vTrack.frame.origin.y + track - th, y = p.y - dragOffset;
        int n = (int)[choices count];
        if (travel > 0) {
            offset = (int)floor((topEdge - y) / travel * (n - ROWS) + 0.5);
            offset = MAX(0, MIN(n - ROWS, offset));
            if (focus < offset) focus = offset;
            if (focus >= offset + ROWS) focus = offset + ROWS - 1;
            [self layoutCard];
        }
    }
}

- (void)mouseUp:(NSEvent *)e
{
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    int row, k = [self kindAt:p row:&row];
    if (dragging) {
        dragging = NO;
        return;
    }
    if (downKind != k * 1000 + (row + 1))
        return;
    if (k == KRow) {
        focus = row;
        [self performAction:LMActSelect];
    } else if (k == KClose || k == KOutside)
        [self performAction:LMActBack];
}

- (void)scrollWheel:(NSEvent *)e
{
    int n = (int)[choices count];
    if (n <= ROWS)
        return;
    offset = MAX(0, MIN(n - ROWS, offset - (int)([e deltaY] > 0 ? 1 : ([e deltaY] < 0 ? -1 : 0))));
    [self layoutCard];
}

/* ---- keys ---- */

- (BOOL)performAction:(LMAction)a
{
    switch (a) {
    case LMActUp:
        if (focus > 0) { focus--; [self layoutCard]; }
        return YES;
    case LMActDown:
        if (focus < (int)[choices count] - 1) { focus++; [self layoutCard]; }
        return YES;
    case LMActLeft:
        focus = MAX(0, focus - ROWS);
        [self layoutCard];
        return YES;
    case LMActRight:
        focus = MIN((int)[choices count] - 1, focus + ROWS);
        [self layoutCard];
        return YES;
    case LMActSelect:
        if (target && chose)
            [target performSelector:chose withObject:[NSNumber numberWithInt:focus]];
        return YES;
    case LMActBack:
    case LMActMenu:
        [self setHidden:YES];
        if (target && cancelled)
            [target performSelector:cancelled];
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
