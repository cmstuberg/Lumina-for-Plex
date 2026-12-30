#import "LMDeskSettings.h"
#import "LMDeskStyle.h"
#import "LMDraw.h"

#define CAT_W    290.0
#define CAT_ROW  40.0
#define PANE_X   340.0
#define PANE_MAX 820.0
#define ROW_PAD  14.0
#define TOP_PAD  96.0

enum { KNone = 0, KCat, KRow, KThumb, KBack };

@interface LMDeskSettings (Private)
- (double)heightOfRow:(NSDictionary *)r;
- (void)activateRow:(int)i;
- (void)build;
- (void)applyScroll;
- (void)showHover;
@end

@implementation LMDeskSettings

- (id)initWithFrame:(NSRect)f
{
    if ((self = [super initWithFrame:f])) {
        catLayers = [[NSMutableArray alloc] init];
        rowLayers = [[NSMutableArray alloc] init];
        hotRow = hotCat = -1;
        root = [[CALayer layer] retain];
        root.frame = CGRectMake(0, 0, f.size.width, f.size.height);
        root.backgroundColor = LMDeskPage();
        ct = [CALayer layer];
        ct.anchorPoint = CGPointMake(0, 0);
        [root addSublayer:ct];
        catHi = [CALayer layer];
        catHi.anchorPoint = CGPointMake(0, 0);
        catHi.backgroundColor = LMGrey(1, 0.08);
        catHi.hidden = YES;
        [root addSublayer:catHi];
        hi = [CALayer layer];
        hi.anchorPoint = CGPointMake(0, 0);
        hi.backgroundColor = LMGrey(1, 0.07);
        hi.hidden = YES;
        [ct addSublayer:hi];
        titleL = LMDeskLabel(26, YES, 0.97);
        [ct addSublayer:titleL];
        vTrack = [CALayer layer];
        vTrack.anchorPoint = CGPointMake(0, 0);
        vTrack.backgroundColor = LMGrey(1, 0.07);
        vTrack.cornerRadius = 4;
        vTrack.zPosition = 5;
        vTrack.hidden = YES;
        [root addSublayer:vTrack];
        thumb = [CALayer layer];
        thumb.anchorPoint = CGPointMake(0, 0);
        thumb.backgroundColor = LMGrey(1, 0.36);
        thumb.cornerRadius = 4;
        thumb.zPosition = 6;
        thumb.hidden = YES;
        [root addSublayer:thumb];
        {
            CGImageRef im = LMDeskArrowButton(40, NO, 0.18);
            backBtn = [[CALayer layer] retain];
            backBtn.anchorPoint = CGPointMake(0, 0);
            backBtn.contents = (id)im;
            if (im) CGImageRelease(im);
            backBtn.zPosition = 8;
            backBtn.frame = CGRectMake(24, f.size.height - 64, 40, 40);
            [root addSublayer:backBtn];
        }
        [self setLayer:root];
        [self setWantsLayer:YES];
        [self setHidden:YES];
    }
    return self;
}

- (void)dealloc
{
    [backBtn release]; [root release]; [catLayers release]; [rowLayers release]; [model release]; [tracking release];
    [super dealloc];
}

- (void)setDelegate:(id)d { delegate = d; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)isOpaque { return YES; }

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
    backBtn.frame = CGRectMake(24, s.height - 64, 40, 40);
    if (model)
        [self build];
}

- (void)show { [self showFocusing:0]; }

- (void)showFocusing:(int)n
{
    cat = n;
    focusRow = hotRow = hotCat = -1;
    scrollY = 0;
    [self reload];
    [self setHidden:NO];
    [[self window] makeFirstResponder:self];
}

- (void)reload
{
    [model autorelease];
    model = [[delegate settingsModel] retain];
    cat = MAX(0, MIN(cat, (int)[model count] - 1));
    [self build];
}

/* ---- laying out ---- */

- (double)paneW { return MIN(PANE_MAX, [self bounds].size.width - PANE_X - 70); }
- (double)viewportH { return [self bounds].size.height - DK_BAR_H; }
- (double)maxScroll { return MAX(0, totalH - [self viewportH]); }
- (NSArray *)rowsOfCat { return cat < (int)[model count] ? [[model objectAtIndex:cat] objectForKey:@"rows"] : nil; }

/* a row's top-down offset and height in the pane */
- (double)rowTop:(int)i
{
    NSArray *rs = [self rowsOfCat];
    double t = TOP_PAD;
    int j;
    for (j = 0; j < i; j++)
        t += [self heightOfRow:[rs objectAtIndex:j]];
    return t;
}

- (double)heightOfRow:(NSDictionary *)r
{
    NSString *note = [r objectForKey:@"note"];
    int lines = [note length] ? MAX(1, MIN(3, (int)ceil(LMTextWidth(note, 12, NO) / ([self paneW] - 260)))) : 0;
    return 54 + lines * 16 + ROW_PAD - 14;
}

- (void)build
{
    NSArray *rs = [self rowsOfCat];
    double W = [self bounds].size.width, H = [self bounds].size.height, pw = [self paneW];
    int i;
    CALayer *l;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    while ((l = [catLayers lastObject])) { [l removeFromSuperlayer]; [catLayers removeLastObject]; }
    while ([rowLayers count]) {
        NSArray *g = [rowLayers lastObject];
        int j;
        for (j = 0; j < (int)[g count]; j++)
            if ([[g objectAtIndex:j] isKindOfClass:[CALayer class]])
                [(CALayer *)[g objectAtIndex:j] removeFromSuperlayer];
        [rowLayers removeLastObject];
    }
    for (i = 0; i < (int)[model count]; i++) {
        CATextLayer *t = LMDeskLabel(15, i == cat, i == cat ? 1 : 0.8);
        t.string = [[model objectAtIndex:i] objectForKey:@"title"];
        t.foregroundColor = i == cat ? LMDeskGold() : LMGrey(0.82, 1);
        t.frame = CGRectMake(32, H - DK_BAR_H - 52 - i * CAT_ROW - 22, CAT_W - 40, 22);
        t.zPosition = 2;
        [root addSublayer:t];
        [catLayers addObject:t];
    }
    totalH = TOP_PAD + 30;
    titleL.string = cat < (int)[model count] ? [[model objectAtIndex:cat] objectForKey:@"title"] : @"";
    for (i = 0; i < (int)[rs count]; i++)
        totalH += [self heightOfRow:[rs objectAtIndex:i]];
    ct.bounds = CGRectMake(0, 0, W, totalH);
    titleL.frame = CGRectMake(PANE_X, totalH - 24 - 34, pw, 34);
    for (i = 0; i < (int)[rs count]; i++) {
        NSDictionary *r = [rs objectAtIndex:i];
        BOOL live = [r objectForKey:@"key"] || [r objectForKey:@"action"];
        double top = [self rowTop:i], rh = [self heightOfRow:r] - (ROW_PAD - 14);
        CALayer *bg = [CALayer layer];
        CATextLayer *t = LMDeskLabel(15, NO, live ? 0.96 : 0.6), *n = nil, *v = LMDeskLabel(15, NO, live ? 0.96 : 0.7);
        bg.anchorPoint = CGPointMake(0, 0);
        bg.frame = CGRectMake(PANE_X, totalH - top - rh, pw, rh);
        bg.backgroundColor = LMGrey(1, 0.035);
        bg.cornerRadius = 3;
        [ct addSublayer:bg];
        t.string = [r objectForKey:@"title"];
        t.frame = CGRectMake(PANE_X + 18, totalH - top - 28, pw - 300, 20);
        [ct addSublayer:t];
        if ([[r objectForKey:@"note"] length]) {
            n = LMDeskLabel(12, NO, 0.55);
            n.string = [r objectForKey:@"note"];
            n.wrapped = YES;
            n.frame = CGRectMake(PANE_X + 18, totalH - top - rh + 6, pw - 280, rh - 34);
            [ct addSublayer:n];
        }
        v.string = [r objectForKey:@"value"] ? [r objectForKey:@"value"] : ([r objectForKey:@"action"] ? @"\u203a" : @"");
        v.alignmentMode = kCAAlignmentRight;
        if ([r objectForKey:@"key"])
            v.foregroundColor = LMDeskGold();
        v.frame = CGRectMake(PANE_X + pw - 18 - 250, totalH - top - 28, 250, 20);
        [ct addSublayer:v];
        [rowLayers addObject:[NSArray arrayWithObjects:bg, t, n ? (id)n : (id)[NSNull null], v, nil]];
    }
    [CATransaction commit];
    scrollY = MIN(scrollY, [self maxScroll]);
    [self applyScroll];
    [self showHover];
}

- (void)applyScroll
{
    double H = [self bounds].size.height, W = [self bounds].size.width, vp = [self viewportH], mx = [self maxScroll];
    scrollY = MAX(0, MIN(mx, scrollY));
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    ct.position = CGPointMake(0, H - DK_BAR_H - totalH + scrollY);
    if (mx > 0) {
        double th = MAX(36, vp * vp / totalH), travel = vp - th - 8;
        vTrack.frame = CGRectMake(W - 12, H - DK_BAR_H - vp + 4, 8, vp - 8);
        vTrack.hidden = NO;
        thumb.frame = CGRectMake(W - 12, H - DK_BAR_H - 4 - th - travel * scrollY / mx, 8, th);
        thumb.hidden = NO;
    } else
        thumb.hidden = vTrack.hidden = YES;
    [CATransaction commit];
}

- (void)showHover
{
    double H = [self bounds].size.height;
    int r = hotRow >= 0 ? hotRow : focusRow;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    if (hotCat >= 0 && hotCat != cat) {
        catHi.frame = CGRectMake(14, H - DK_BAR_H - 52 - hotCat * CAT_ROW - 30, CAT_W - 28, CAT_ROW - 4);
        catHi.hidden = NO;
    } else
        catHi.hidden = YES;
    if (r >= 0 && r < (int)[[self rowsOfCat] count] && ([[[self rowsOfCat] objectAtIndex:r] objectForKey:@"key"] || [[[self rowsOfCat] objectAtIndex:r] objectForKey:@"action"])) {
        double top = [self rowTop:r], rh = [self heightOfRow:[[self rowsOfCat] objectAtIndex:r]] - (ROW_PAD - 14);
        hi.frame = CGRectMake(PANE_X, totalH - top - rh, [self paneW], rh);
        hi.backgroundColor = LMGrey(1, hotRow >= 0 ? 0.1 : 0.14);
        hi.hidden = NO;
    } else
        hi.hidden = YES;
    [CATransaction commit];
}

/* ---- the mouse ---- */

- (int)kindAt:(NSPoint)p index:(int *)idx
{
    double H = [self bounds].size.height, yTop = H - p.y, W = [self bounds].size.width;
    int i, n = (int)[[self rowsOfCat] count];
    *idx = -1;
    if (p.x < 72 && yTop < 72)
        return KBack;
    if (yTop < DK_BAR_H)
        return KNone;
    if (p.x >= W - 18 && [self maxScroll] > 0)
        return KThumb;
    if (p.x < CAT_W) {
        for (i = 0; i < (int)[model count]; i++) {
            double top = DK_BAR_H + 30 + i * CAT_ROW;
            if (yTop >= top && yTop < top + CAT_ROW) {
                *idx = i;
                return KCat;
            }
        }
        return KNone;
    }
    if (p.x >= PANE_X && p.x <= PANE_X + [self paneW]) {
        double cy = yTop - DK_BAR_H + scrollY;
        for (i = 0; i < n; i++) {
            double top = [self rowTop:i], rh = [self heightOfRow:[[self rowsOfCat] objectAtIndex:i]];
            if (cy >= top && cy < top + rh) {
                *idx = i;
                return KRow;
            }
        }
    }
    return KNone;
}

- (void)mouseMoved:(NSEvent *)e
{
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    int idx, k = [self kindAt:p index:&idx], nr = k == KRow ? idx : -1, nc = k == KCat ? idx : -1;
    LMDeskTip(self, k == KBack ? @"Back" : nil, NSRectFromCGRect(backBtn.frame), 0);
    if (nr != hotRow || nc != hotCat) {
        hotRow = nr;
        hotCat = nc;
        if (nr >= 0)
            focusRow = -1;
        [self showHover];
    }
}

- (void)mouseExited:(NSEvent *)e
{
    LMDeskTip(self, nil, NSZeroRect, 0);
    hotRow = hotCat = -1;
    [self showHover];
}

- (void)mouseDown:(NSEvent *)e
{
    LMDeskTip(self, nil, NSZeroRect, 0);
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    int idx, k = [self kindAt:p index:&idx];
    downKind = k;
    downIndex = idx;
    if (k == KThumb) {
        double th = thumb.frame.size.height, ty = thumb.frame.origin.y;
        if (p.y >= ty && p.y <= ty + th) {
            dragging = YES;
            dragOffset = p.y - ty;
        } else {
            scrollY += (p.y > ty ? -1 : 1) * [self viewportH] * 0.85;
            [self applyScroll];
        }
    }
}

- (void)mouseDragged:(NSEvent *)e
{
    if (dragging) {
        NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
        double H = [self bounds].size.height, vp = [self viewportH], th = thumb.frame.size.height, travel = vp - th - 8;
        double top = H - DK_BAR_H - 4 - th, y = p.y - dragOffset;
        if (travel > 0)
            scrollY = (top - y) / travel * [self maxScroll];
        [self applyScroll];
    }
}

- (void)mouseUp:(NSEvent *)e
{
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    int idx, k = [self kindAt:p index:&idx];
    if (dragging) {
        dragging = NO;
        return;
    }
    if (k != downKind || idx != downIndex)
        return;
    if (k == KBack) {
        [self performAction:LMActBack];
        return;
    }
    if (k == KCat && idx != cat) {
        cat = idx;
        scrollY = 0;
        hotRow = focusRow = -1;
        [self build];
    } else if (k == KRow)
        [self activateRow:idx];
}

- (void)scrollWheel:(NSEvent *)e
{
    scrollY -= [e deltaY] * 38;
    [self applyScroll];
}

- (void)scrollBy:(double)px
{
    scrollY += px;
    [self applyScroll];
}

- (void)activateRow:(int)i
{
    NSDictionary *r = i >= 0 && i < (int)[[self rowsOfCat] count] ? [[self rowsOfCat] objectAtIndex:i] : nil;
    if (!([r objectForKey:@"key"] || [r objectForKey:@"action"]))
        return;
    [delegate settingsChose:r];
    if (![self isHidden])
        [self reload];                             /* the value changed: read the model again */
}

/* ---- keys ---- */

- (BOOL)performAction:(LMAction)a
{
    NSArray *rs = [self rowsOfCat];
    int n = (int)[rs count];
    if (a == LMActBack || a == LMActMenu) {
        [self setHidden:YES];
        if ([delegate respondsToSelector:@selector(settingsClosed)])
            [delegate settingsClosed];
        return YES;
    }
    hotRow = -1;
    if (a == LMActDown && focusRow < n - 1) focusRow++;
    else if (a == LMActUp && focusRow > 0) focusRow--;
    else if (a == LMActLeft && cat > 0) { cat--; focusRow = -1; scrollY = 0; [self build]; return YES; }
    else if (a == LMActRight && cat < (int)[model count] - 1) { cat++; focusRow = -1; scrollY = 0; [self build]; return YES; }
    else if (a == LMActSelect && focusRow >= 0) { [self activateRow:focusRow]; return YES; }
    if (focusRow >= 0) {                           /* keep the focused row in view */
        double top = [self rowTop:focusRow], rh = [self heightOfRow:[rs objectAtIndex:focusRow]], vp = [self viewportH];
        if (top < scrollY + 20) scrollY = MAX(0, top - 20);
        else if (top + rh > scrollY + vp) scrollY = top + rh - vp + 20;
        [self applyScroll];
    }
    [self showHover];
    return YES;
}

- (void)keyDown:(NSEvent *)e
{
    [self performAction:LMActionForKey(e)];
}

@end
