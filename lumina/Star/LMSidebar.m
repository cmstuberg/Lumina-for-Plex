#import "LMSidebar.h"
#import "LMLibrary.h"
#import "LMDraw.h"

#define RAIL_X      44.0        /* icon centres, in 1080-high points */
#define ICON        34.0
#define ROW_H       62.0
#define FIRST_TOP   200.0       /* the first item's top (below the account) */
#define PANEL_W     430.0
#define RAIL_W      88.0        /* the closed rail: a solid strip, the shadow beyond it */

@implementation LMSidebar

+ (NSString *)idOf:(NSDictionary *)item
{
    if ([[item objectForKey:@"kind"] isEqual:@"library"]) {
        LMEntry *e = [item objectForKey:@"entry"];
        return [NSString stringWithFormat:@"library:%@@%@", [[e item] string:@"key"], [[e server] name]];
    }
    return [item objectForKey:@"kind"];
}

- (CATextLayer *)text:(double)size bold:(BOOL)bold white:(double)w
{
    CATextLayer *t = [CATextLayer layer];
    t.font = (CFTypeRef)(bold ? [NSFont boldSystemFontOfSize:size] : [NSFont systemFontOfSize:size]);
    t.fontSize = size;
    t.foregroundColor = LMGrey(w, 1);
    t.anchorPoint = CGPointMake(0, 0);
    t.truncationMode = kCATruncationEnd;
    return t;
}

- (id)initWithFrame:(NSRect)f
{
    if ((self = [super initWithFrame:f])) {
        k = f.size.height / 1080.0;
        root = [[CALayer layer] retain];
        root.frame = CGRectMake(0, 0, f.size.width, f.size.height);
        {   /* the closed rail: a solid strip (cards scroll under it, out of sight; user
               2026-12-14), then a soft shadow beyond its edge */
            CALayer *strip = [CALayer layer], *fade = [CALayer layer];
            NSImage *g = [[[NSImage alloc] initWithSize:NSMakeSize(120 * k, 4)] autorelease];
            NSGradient *gr = [[[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedRed:0.13 green:0.135 blue:0.16 alpha:0.95]
                                                           endingColor:[NSColor colorWithCalibratedRed:0.13 green:0.135 blue:0.16 alpha:0]] autorelease];
            CGImageRef gi;
            [g lockFocus];
            [gr drawInRect:NSMakeRect(0, 0, 120 * k, 4) angle:0];
            [g unlockFocus];
            gi = LMCardImage(g, (int)(120 * k), 4, 0);
            strip.anchorPoint = CGPointMake(0, 0);
            strip.frame = CGRectMake(0, 0, RAIL_W * k, f.size.height);
            strip.backgroundColor = (CGColorRef)[(id)CGColorCreateGenericRGB(0.13, 0.135, 0.16, 1) autorelease];
            [root addSublayer:strip];
            fade.anchorPoint = CGPointMake(0, 0);
            fade.frame = CGRectMake(RAIL_W * k, 0, 70 * k, f.size.height);
            fade.contents = (id)gi;
            CGImageRelease(gi);
            [root addSublayer:fade];
        }
        panel = [CALayer layer];                 /* the opened panel: a plain colour, no picture */
        panel.anchorPoint = CGPointMake(0, 0);
        panel.frame = CGRectMake(0, 0, PANEL_W * k, f.size.height);
        panel.backgroundColor = (CGColorRef)[(id)CGColorCreateGenericRGB(0.15, 0.155, 0.18, 0.98) autorelease];
        panel.hidden = YES;
        [root addSublayer:panel];
        highlight = [CALayer layer];
        highlight.anchorPoint = CGPointMake(0, 0);
        highlight.backgroundColor = LMGrey(1, 1);
        highlight.cornerRadius = 8 * k;
        highlight.hidden = YES;
        [root addSublayer:highlight];
        {   /* the "more options" handle beside a focused library (Plex HTPC's) */
            handle = [CALayer layer];
            handle.bounds = CGRectMake(0, 0, 44 * k, 20 * k);
            handle.cornerRadius = 4 * k;
            handle.contentsGravity = kCAGravityCenter;
            [handle setTransform:CATransform3DMakeRotation(M_PI / 2, 0, 0, 1)];
            handle.hidden = YES;
            [root addSublayer:handle];
        }
        avatar = [CALayer layer];
        avatar.bounds = CGRectMake(0, 0, 44 * k, 44 * k);
        avatar.position = CGPointMake(RAIL_X * k, f.size.height - 110 * k);
        avatar.cornerRadius = 22 * k;            /* a colour, not a picture: allowed */
        avatar.backgroundColor = LMAccent();
        [root addSublayer:avatar];
        nameLayer = [self text:28 * k bold:NO white:0.95];
        nameLayer.frame = CGRectMake(92 * k, f.size.height - 128 * k, (PANEL_W - 110) * k, 38 * k);
        nameLayer.hidden = YES;
        [root addSublayer:nameLayer];
        icons = [[NSMutableArray alloc] init];
        labels = [[NSMutableArray alloc] init];
        subs = [[NSMutableArray alloc] init];
        [self setLayer:root];
        [self setWantsLayer:YES];
    }
    return self;
}

- (void)dealloc
{
    [root release]; [items release]; [icons release]; [labels release]; [subs release]; [current release];
    [super dealloc];
}

- (void)setDelegate:(id)d { delegate = d; }
- (BOOL)isOpen { return open; }
- (BOOL)acceptsFirstResponder { return open; }

/* clicks fall through to whatever is under the rail */
- (NSView *)hitTest:(NSPoint)p { return nil; }

- (void)setAvatar:(NSImage *)img
{
    CGImageRef c = img ? LMCardImage(img, (int)(44 * k), (int)(44 * k), 22 * k) : NULL;
    if (!c)
        return;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    avatar.contents = (id)c;                 /* cut round on the CPU: no layer clipping */
    avatar.backgroundColor = NULL;
    [CATransaction commit];
    CGImageRelease(c);
}

- (void)setAccountName:(NSString *)name
{
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    nameLayer.string = name ? name : @"";
    [CATransaction commit];
}

- (double)rowTop:(int)i
{
    return FIRST_TOP + (i - offset) * ROW_H;
}

- (void)layoutItems
{
    double H = [self bounds].size.height;
    int i, n = (int)[items count];
    BOOL anyCurrent = NO;
    [CATransaction begin];
    [CATransaction setValue:[NSNumber numberWithFloat:0.15f] forKey:kCATransactionAnimationDuration];
    panel.hidden = !open;
    nameLayer.hidden = !open;
    for (i = 0; i < n; i++) {
        NSDictionary *it = [items objectAtIndex:i];
        CALayer *ic = [icons objectAtIndex:i];
        CATextLayer *lab = [labels objectAtIndex:i], *sub = [subs objectAtIndex:i];
        double top = [self rowTop:i], y = H - (top + ROW_H / 2) * k;
        BOOL cur = [[LMSidebar idOf:it] isEqual:current], foc = open && i == focus, dark = foc && !onHandle;
        BOOL visible = top >= FIRST_TOP - 1 && top + ROW_H <= H / k - 20;
        CGImageRef img;
        anyCurrent |= cur;
        /* icon colour: dark on the focused pill, amber for where you are, else grey */
        img = LMIconImage([it objectForKey:@"icon"], (int)(ICON * k),
                          dark ? 0.1 : (cur ? 0.96 : 0.72), dark ? 0.1 : (cur ? 0.67 : 0.72), dark ? 0.12 : (cur ? 0.16 : 0.75), 1);
        ic.contents = (id)img;
        CGImageRelease(img);
        ic.position = CGPointMake(RAIL_X * k, y);
        ic.hidden = !visible;
        lab.hidden = !open || !visible;
        lab.foregroundColor = foc ? LMGrey(0.08, 1) : LMGrey(0.95, 1);
        sub.hidden = !open || !visible || ![it objectForKey:@"sub"];
        sub.foregroundColor = foc ? LMGrey(0.3, 1) : LMGrey(0.6, 1);
        if ([it objectForKey:@"sub"]) {
            lab.frame = CGRectMake(92 * k, y - 2 * k, (PANEL_W - 120) * k, 34 * k);
            sub.frame = CGRectMake(92 * k, y - 26 * k, (PANEL_W - 120) * k, 24 * k);
        } else {
            lab.frame = CGRectMake(92 * k, y - 17 * k, (PANEL_W - 120) * k, 34 * k);
        }
        if (foc) {
            highlight.frame = CGRectMake(20 * k, y - (ROW_H / 2 - 4) * k, (PANEL_W - 40) * k, (ROW_H - 8) * k);
            handle.position = CGPointMake(10 * k, y);
            handle.hidden = ![[it objectForKey:@"kind"] isEqual:@"library"] || reordering;
            {   /* the dots: faint beside a focused library; white when Left has chosen them */
                CGImageRef dots = LMIconImage(@"dots", (int)(24 * k), onHandle ? 0.1 : 0.6, onHandle ? 0.1 : 0.6, onHandle ? 0.12 : 0.62, 1);
                handle.contents = (id)dots;
                CGImageRelease(dots);
                handle.backgroundColor = onHandle ? LMGrey(1, 1) : LMGrey(1, 0);
            }
            highlight.backgroundColor = onHandle ? LMGrey(1, 0.25) : LMGrey(1, 1);
            lab.foregroundColor = onHandle ? LMGrey(0.95, 1) : LMGrey(0.08, 1);
            highlight.borderWidth = reordering ? 4 * k : 0;           /* reordering: an amber outline */
            highlight.borderColor = LMAccent();
        }
    }
    if (!open)
        handle.hidden = YES;
    highlight.hidden = !open || n == 0;
    [CATransaction commit];
}

- (void)setItems:(NSArray *)list
{
    int i;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    for (i = 0; i < (int)[icons count]; i++) {
        [[icons objectAtIndex:i] removeFromSuperlayer];
        [[labels objectAtIndex:i] removeFromSuperlayer];
        [[subs objectAtIndex:i] removeFromSuperlayer];
    }
    [icons removeAllObjects];
    [labels removeAllObjects];
    [subs removeAllObjects];
    [items autorelease];
    items = [list retain];
    for (i = 0; i < (int)[items count]; i++) {
        NSDictionary *it = [items objectAtIndex:i];
        CALayer *ic = [CALayer layer];
        CATextLayer *lab = [self text:28 * k bold:NO white:0.95], *sub = [self text:19 * k bold:NO white:0.6];
        ic.bounds = CGRectMake(0, 0, ICON * k, ICON * k);
        lab.string = [it objectForKey:@"title"];
        sub.string = [it objectForKey:@"sub"] ? [it objectForKey:@"sub"] : @"";
        [root addSublayer:ic];
        [root addSublayer:lab];
        [root addSublayer:sub];
        [icons addObject:ic];
        [labels addObject:lab];
        [subs addObject:sub];
    }
    [CATransaction commit];
    if (focus >= (int)[items count])
        focus = 0;
    [self layoutItems];
}

- (void)setCurrent:(NSString *)idOfItem
{
    [current autorelease];
    current = [idOfItem copy];
    [self layoutItems];
}

- (void)openPanel
{
    openedAt = [NSDate timeIntervalSinceReferenceDate];
    int i;
    open = YES;
    for (i = 0; i < (int)[items count]; i++)          /* start on where you are */
        if ([[LMSidebar idOf:[items objectAtIndex:i]] isEqual:current])
            focus = i;
    [self layoutItems];
}

- (void)closePanel
{
    open = NO;
    onHandle = NO;
    [self layoutItems];
}

- (void)moveFocus:(int)d
{
    int n = (int)[items count], shown = (int)(([self bounds].size.height / k - FIRST_TOP - 40) / ROW_H);
    focus = MAX(0, MIN(n - 1, focus + d));
    if (focus < offset)
        offset = focus;                                /* the list scrolls when it's long */
    else if (focus >= offset + shown)
        offset = focus - shown + 1;
    [self layoutItems];
}

- (void)startReorder
{
    reordering = YES;
    onHandle = NO;
    if (!open) {                       /* keep the focus on the library chosen */
        int keep = focus;
        [self openPanel];
        focus = keep;
    }
    [self layoutItems];
}

/* reordering moves the focused library among the libraries */
- (void)moveItem:(int)d
{
    NSMutableArray *a = [NSMutableArray arrayWithArray:items];
    int to = focus + d;
    if (focus < 0 || focus >= (int)[a count] || ![[[a objectAtIndex:focus] objectForKey:@"kind"] isEqual:@"library"] ||
        to < 0 || to >= (int)[a count] || ![[[a objectAtIndex:to] objectForKey:@"kind"] isEqual:@"library"])
        return;
    [a exchangeObjectAtIndex:focus withObjectAtIndex:to];
    [items autorelease];
    items = [a retain];
    {   /* the layers follow the items */
        id l;
        l = [[icons objectAtIndex:focus] retain]; [icons replaceObjectAtIndex:focus withObject:[icons objectAtIndex:to]]; [icons replaceObjectAtIndex:to withObject:l]; [l release];
        l = [[labels objectAtIndex:focus] retain]; [labels replaceObjectAtIndex:focus withObject:[labels objectAtIndex:to]]; [labels replaceObjectAtIndex:to withObject:l]; [l release];
        l = [[subs objectAtIndex:focus] retain]; [subs replaceObjectAtIndex:focus withObject:[subs objectAtIndex:to]]; [subs replaceObjectAtIndex:to withObject:l]; [l release];
    }
    focus = to;
    [self layoutItems];
}

- (BOOL)performAction:(LMAction)a
{
    if (!open)
        return NO;
    if (reordering) {
        if (a == LMActUp) [self moveItem:-1];
        else if (a == LMActDown) [self moveItem:1];
        else if (a == LMActSelect || a == LMActBack || a == LMActRight) {
            reordering = NO;
            [self layoutItems];
            if ([delegate respondsToSelector:@selector(sidebarReordered:)])
                [delegate sidebarReordered:items];
        }
        return YES;
    }
    if (a == LMActLeft && [NSDate timeIntervalSinceReferenceDate] - openedAt < 0.8)
        return YES;              /* still arriving from the page: a repeat Left, not a request */
    if (onHandle) {
        if (a == LMActSelect || a == LMActMenu) {
            onHandle = NO;
            [self layoutItems];
            if ([delegate respondsToSelector:@selector(sidebarOptions:)])
                [delegate sidebarOptions:[items objectAtIndex:focus]];
            return YES;
        }
        onHandle = NO;                 /* any other key leaves the dots */
        [self layoutItems];
        if (a == LMActRight || a == LMActBack || a == LMActLeft)
            return YES;
    }
    if (a == LMActLeft && focus < (int)[items count] &&
        [[[items objectAtIndex:focus] objectForKey:@"kind"] isEqual:@"library"]) {
        onHandle = YES;                /* Left: onto the dots; Return then opens Options */
        [self layoutItems];
        return YES;
    }
    if (a == LMActMenu && focus < (int)[items count] &&
        [[[items objectAtIndex:focus] objectForKey:@"kind"] isEqual:@"library"]) {
        if ([delegate respondsToSelector:@selector(sidebarOptions:)])
            [delegate sidebarOptions:[items objectAtIndex:focus]];
        return YES;
    }
    switch (a) {
    case LMActUp:
        if (focus == 0 && [delegate respondsToSelector:@selector(sidebarAccount)] &&
            [[NSUserDefaults standardUserDefaults] boolForKey:@"LMRailUserPicker"]) {
            [self closePanel];                 /* the name at the top: who's watching */
            [delegate sidebarAccount];
            return YES;
        }
        [self moveFocus:-1];
        return YES;
    case LMActDown: [self moveFocus:1]; return YES;
    case LMActSelect:
        if (focus < (int)[items count]) {
            NSDictionary *it = [items objectAtIndex:focus];
            [self closePanel];
            if ([delegate respondsToSelector:@selector(sidebarChose:)])
                [delegate sidebarChose:it];
        }
        return YES;
    case LMActRight:
    case LMActBack:
        [self closePanel];
        if ([delegate respondsToSelector:@selector(sidebarClosed)])
            [delegate sidebarClosed];
        return YES;
    default:
        return YES;            /* the panel keeps the keyboard while it's open */
    }
}

- (void)keyDown:(NSEvent *)e
{
    [self performAction:LMActionForKey(e)];
}
@end
