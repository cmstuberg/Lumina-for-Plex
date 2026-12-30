#import "LMDeskNav.h"
#import "LMDeskStyle.h"
#import "LMDraw.h"

/* hover codes beside an item's index */
enum { HNone = -1, HBurger = -2, HSearch = -3, HGear = -4, HAvatar = -5 };

#define ICON       26
#define RAIL_ROW   52.0
#define PANEL_ROW  46.0
#define LIST_TOP   14.0
#define AVATAR_D   36
#define SEARCH_X   196.0
#define SEARCH_W   440.0
#define SEARCH_H   34.0

static BOOL inRailKind(NSString *kind)
{
    return [kind isEqual:@"home"] || [kind isEqual:@"library"];
}

@interface LMDeskNav (Private)
- (void)layoutAll;
- (void)layoutPanel;
- (void)showHover;
- (void)chooseKind:(NSString *)kind;
- (void)chooseItem:(NSDictionary *)it;
- (void)showQuery;
- (void)queryChanged;
@end

@implementation LMDeskNav

+ (NSString *)idOf:(NSDictionary *)item
{
    return [LMSidebar idOf:item];
}

- (id)initWithFrame:(NSRect)f
{
    if ((self = [super initWithFrame:f])) {
        int i;
        hover = HNone;
        railLayers = [[NSMutableArray alloc] init];
        panelLayers = [[NSMutableArray alloc] init];
        railMap = [[NSMutableArray alloc] init];
        root = [[CALayer layer] retain];
        root.frame = CGRectMake(0, 0, f.size.width, f.size.height);
        railBg = [CALayer layer];
        railBg.anchorPoint = CGPointMake(0, 0);
        railBg.backgroundColor = LMDeskPage();
        [root addSublayer:railBg];
        railHi = [CALayer layer];
        railHi.anchorPoint = CGPointMake(0, 0);
        railHi.backgroundColor = LMGrey(1, 0.09);
        railHi.hidden = YES;
        [root addSublayer:railHi];
        railBar = [CALayer layer];
        railBar.anchorPoint = CGPointMake(0, 0);
        railBar.backgroundColor = LMDeskGold();
        railBar.hidden = YES;
        [root addSublayer:railBar];
        panelBg = [CALayer layer];
        panelBg.anchorPoint = CGPointMake(0, 0);
        panelBg.backgroundColor = LMDeskPanel();
        panelBg.hidden = YES;
        [root addSublayer:panelBg];
        panelHi = [CALayer layer];
        panelHi.anchorPoint = CGPointMake(0, 0);
        panelHi.backgroundColor = LMGrey(1, 0.08);
        panelHi.hidden = YES;
        [root addSublayer:panelHi];
        barBg = [CALayer layer];
        barBg.anchorPoint = CGPointMake(0, 0);
        barBg.backgroundColor = LMDeskBar();
        barBg.zPosition = 10;
        [root addSublayer:barBg];
        for (i = 0; i < 3; i++) {
            burger[i] = [CALayer layer];
            burger[i].anchorPoint = CGPointMake(0, 0);
            burger[i].backgroundColor = LMGrey(0.95, 1);
            burger[i].zPosition = 11;
            [root addSublayer:burger[i]];
        }
        logoL = LMDeskLabel(24, YES, 0.97);
        logoL.string = @"lumina";
        logoL.zPosition = 11;
        [root addSublayer:logoL];
        searchPill = [CALayer layer];
        searchPill.anchorPoint = CGPointMake(0, 0);
        searchPill.backgroundColor = LMDeskField();
        searchPill.cornerRadius = SEARCH_H / 2;
        searchPill.zPosition = 11;
        [root addSublayer:searchPill];
        searchIcon = [CALayer layer];
        searchIcon.anchorPoint = CGPointMake(0, 0);
        searchIcon.zPosition = 12;
        {
            CGImageRef ic = LMIconImage(@"search", 18, 0.75, 0.75, 0.75, 1);
            searchIcon.contents = (id)ic;
            if (ic) CGImageRelease(ic);
        }
        [root addSublayer:searchIcon];
        query = [[NSMutableString alloc] init];
        caret = [CALayer layer];
        caret.anchorPoint = CGPointMake(0, 0);
        caret.backgroundColor = LMGrey(1, 0.9);
        caret.zPosition = 13;
        caret.hidden = YES;
        [root addSublayer:caret];
        searchText = LMDeskLabel(15, NO, 0.55);
        searchText.string = @"Search";
        searchText.zPosition = 12;
        [root addSublayer:searchText];
        avatarL = [CALayer layer];
        avatarL.anchorPoint = CGPointMake(0, 0);
        avatarL.zPosition = 11;
        [root addSublayer:avatarL];
        [self setLayer:root];
        [self setWantsLayer:YES];
        [self layoutAll];
    }
    return self;
}

- (void)dealloc
{
    if (avatarImg) CGImageRelease(avatarImg);
    [root release]; [items release]; [railLayers release]; [panelLayers release]; [railMap release];
    [current release]; [accountName release]; [tracking release]; [query release];
    [super dealloc];
}

- (void)setDelegate:(id)d { delegate = d; }
- (BOOL)isOpen { return open; }
- (BOOL)isFlipped { return NO; }
- (BOOL)acceptsFirstResponder { return YES; }

- (void)viewDidMoveToSuperview
{
    if ([self superview])
        [self setFrame:[[self superview] bounds]];          /* the whole window, whatever frame we were made with */
}

- (void)setFrameSize:(NSSize)s
{
    [super setFrameSize:s];
    root.frame = CGRectMake(0, 0, s.width, s.height);
    [self layoutAll];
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

/* ---- the model ---- */

- (void)setItems:(NSArray *)list
{
    [items autorelease];
    items = [list retain];
    [self layoutAll];
}

- (void)setAccountName:(NSString *)name
{
    [accountName autorelease];
    accountName = [name copy];
}

- (void)setAvatar:(NSImage *)img
{
    if (avatarImg) CGImageRelease(avatarImg);
    avatarImg = img ? LMCardImage(img, AVATAR_D, AVATAR_D, AVATAR_D / 2.0) : NULL;
    avatarL.contents = (id)avatarImg;
}

- (void)setCurrent:(NSString *)idOfItem
{
    if ([idOfItem isEqual:current])
        return;
    [current autorelease];
    current = [idOfItem copy];
    [self layoutAll];
}

- (NSDictionary *)itemNamed:(NSString *)kind
{
    NSEnumerator *e = [items objectEnumerator];
    NSDictionary *d;
    while ((d = [e nextObject]))
        if ([[d objectForKey:@"kind"] isEqual:kind])
            return d;
    return nil;
}

/* ---- layout ---- */

- (CGRect)railSlot:(int)slot
{
    double H = [self bounds].size.height;
    return CGRectMake(0, H - DK_BAR_H - LIST_TOP - (slot + 1) * RAIL_ROW, DK_RAIL_W, RAIL_ROW);
}

- (CGRect)panelRow:(int)i
{
    double H = [self bounds].size.height;
    return CGRectMake(0, H - DK_BAR_H - LIST_TOP - (i + 1) * PANEL_ROW, DK_PANEL_W, PANEL_ROW);
}

- (CGRect)burgerRect { return CGRectMake(8, [self bounds].size.height - DK_BAR_H, 48, DK_BAR_H); }
- (CGRect)searchRect { return CGRectMake(SEARCH_X, [self bounds].size.height - DK_BAR_H + (DK_BAR_H - SEARCH_H) / 2, SEARCH_W, SEARCH_H); }
- (CGRect)avatarRect { return CGRectMake([self bounds].size.width - 22 - AVATAR_D, [self bounds].size.height - DK_BAR_H + (DK_BAR_H - AVATAR_D) / 2, AVATAR_D, AVATAR_D); }
- (CGRect)gearRect { CGRect a = [self avatarRect]; return CGRectMake(a.origin.x - 64, a.origin.y - 2, 40, AVATAR_D + 4); }

- (void)layoutAll
{
    double W = [self bounds].size.width, H = [self bounds].size.height;
    int i, slot = 0;
    CALayer *l;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    barBg.frame = CGRectMake(0, H - DK_BAR_H, W, DK_BAR_H);
    railBg.frame = CGRectMake(0, 0, DK_RAIL_W, H - DK_BAR_H);
    for (i = 0; i < 3; i++)
        burger[i].frame = CGRectMake(22, H - DK_BAR_H / 2 + 8 - i * 8 - 1, 22, 2.4);
    logoL.frame = CGRectMake(76, H - DK_BAR_H + 13, 112, 32);
    searchPill.frame = [self searchRect];
    searchIcon.frame = CGRectMake(SEARCH_X + 14, [self searchRect].origin.y + (SEARCH_H - 18) / 2, 18, 18);
    searchText.frame = CGRectMake(SEARCH_X + 42, [self searchRect].origin.y + 6, SEARCH_W - 60, 22);
    avatarL.frame = [self avatarRect];
    /* the rail: Home and the libraries (the panel has everything), Settings at the foot */
    while ((l = [railLayers lastObject])) {
        [l removeFromSuperlayer];
        [railLayers removeLastObject];
    }
    [railMap removeAllObjects];
    for (i = 0; i < (int)[items count]; i++) {
        NSDictionary *it = [items objectAtIndex:i];
        if (!inRailKind([it objectForKey:@"kind"]) || slot >= 8)
            continue;
        {
            BOOL cur = [[LMDeskNav idOf:it] isEqual:current];
            CGImageRef ic = LMIconImage([it objectForKey:@"icon"] ? [it objectForKey:@"icon"] : @"film", ICON,
                                        cur ? 0.898 : 0.8, cur ? 0.627 : 0.8, cur ? 0.051 : 0.8, 1);
            CGRect r = [self railSlot:slot];
            CALayer *il = [CALayer layer];
            il.anchorPoint = CGPointMake(0, 0);
            il.frame = CGRectMake((DK_RAIL_W - ICON) / 2, r.origin.y + (RAIL_ROW - ICON) / 2, ICON, ICON);
            il.contents = (id)ic;
            if (ic) CGImageRelease(ic);
            [root addSublayer:il];
            [railLayers addObject:il];
            [railMap addObject:[NSNumber numberWithInt:i]];
            if (cur) {
                railBar.frame = CGRectMake(0, r.origin.y + 8, 3, RAIL_ROW - 16);
                railBar.hidden = NO;
            }
        }
        slot++;
    }
    {   /* no current rail item (a page from the panel): no bar */
        BOOL any = NO;
        for (i = 0; i < (int)[railMap count]; i++)
            if ([[LMDeskNav idOf:[items objectAtIndex:[[railMap objectAtIndex:i] intValue]]] isEqual:current])
                any = YES;
        if (!any)
            railBar.hidden = YES;
    }
    [self layoutPanel];
    [CATransaction commit];
}

- (void)layoutPanel
{
    double H = [self bounds].size.height;
    CALayer *l;
    int i;
    while ((l = [panelLayers lastObject])) {
        [l removeFromSuperlayer];
        [panelLayers removeLastObject];
    }
    panelBg.hidden = !open;
    panelBg.frame = CGRectMake(0, 0, DK_PANEL_W, H - DK_BAR_H);
    panelBg.zPosition = 5;
    panelHi.zPosition = 6;
    if (!open) {
        panelHi.hidden = YES;
        return;
    }
    for (i = 0; i < (int)[items count]; i++) {
        NSDictionary *it = [items objectAtIndex:i];
        NSString *kind = [it objectForKey:@"kind"];
        BOOL cur = [[LMDeskNav idOf:it] isEqual:current];
        CGRect r = [self panelRow:i];
        CGImageRef ic = LMIconImage([it objectForKey:@"icon"] ? [it objectForKey:@"icon"] : @"film", ICON - 4,
                                    cur ? 0.898 : 0.85, cur ? 0.627 : 0.85, cur ? 0.051 : 0.85, 1);
        CALayer *il = [CALayer layer];
        CATextLayer *t = LMDeskLabel(16, NO, cur ? 1 : 0.92), *sub = nil;
        il.anchorPoint = CGPointMake(0, 0);
        il.frame = CGRectMake(21, r.origin.y + (PANEL_ROW - (ICON - 4)) / 2, ICON - 4, ICON - 4);
        il.contents = (id)ic;
        il.zPosition = 7;
        if (ic) CGImageRelease(ic);
        t.string = [it objectForKey:@"title"];
        t.foregroundColor = cur ? LMDeskGold() : LMGrey(0.92, 1);
        t.zPosition = 7;
        if ([[it objectForKey:@"sub"] length]) {
            sub = LMDeskLabel(12, NO, 0.6);
            sub.string = [it objectForKey:@"sub"];
            sub.frame = CGRectMake(66, r.origin.y + 6, DK_PANEL_W - 80, 16);
            sub.zPosition = 7;
            t.frame = CGRectMake(66, r.origin.y + 22, DK_PANEL_W - 80, 20);
        } else
            t.frame = CGRectMake(66, r.origin.y + 13, DK_PANEL_W - 80, 20);
        (void)kind;
        [root addSublayer:il];
        [root addSublayer:t];
        [panelLayers addObject:il];
        [panelLayers addObject:t];
        if (sub) {
            [root addSublayer:sub];
            [panelLayers addObject:sub];
        }
    }
    [self showHover];
}

- (void)showHover
{
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    if (open && (hover >= 0 || focus >= 0) && MAX(hover, focus) < (int)[items count]) {
        panelHi.frame = [self panelRow:hover >= 0 ? hover : focus];
        panelHi.hidden = NO;
    } else
        panelHi.hidden = YES;
    if (!open && hover >= 0) {                  /* a rail slot */
        int s = [railMap indexOfObject:[NSNumber numberWithInt:hover]];
        if (s != (int)NSNotFound) {
            CGRect r = [self railSlot:s];
            railHi.frame = CGRectMake(6, r.origin.y + 4, DK_RAIL_W - 12, RAIL_ROW - 8);
            railHi.hidden = NO;
        } else
            railHi.hidden = YES;
    } else
        railHi.hidden = YES;
    searchPill.backgroundColor = hover == HSearch ? LMGrey(0.25, 1) : LMDeskField();
    [CATransaction commit];
}

/* ---- hit testing ---- */

/* which item (or special) is under a point, in this view's coordinates; HNone if none */
- (int)targetAt:(NSPoint)p
{
    double H = [self bounds].size.height;
    int i;
    if (p.y >= H - DK_BAR_H) {
        if (NSPointInRect(p, NSRectFromCGRect([self burgerRect]))) return HBurger;
        if (NSPointInRect(p, NSRectFromCGRect([self searchRect]))) return HSearch;
        if (NSPointInRect(p, NSRectFromCGRect([self avatarRect]))) return HAvatar;
        if (NSPointInRect(p, NSRectFromCGRect([self gearRect]))) return HGear;
        return HNone;
    }
    if (open) {
        if (p.x > DK_PANEL_W)
            return HNone;
        for (i = 0; i < (int)[items count]; i++)
            if (NSPointInRect(p, NSRectFromCGRect([self panelRow:i])))
                return i;
        return HNone;
    }
    if (p.x < DK_RAIL_W)
        for (i = 0; i < (int)[railMap count]; i++)
            if (NSPointInRect(p, NSRectFromCGRect([self railSlot:i])))
                return [[railMap objectAtIndex:i] intValue];
    return HNone;
}

/* a point over our bars is ours; elsewhere it passes to the screen below (but while the
   panel is open any click closes it) */
- (NSView *)hitTest:(NSPoint)aPoint
{
    NSPoint p = [self convertPoint:aPoint fromView:[self superview]];
    double H = [self bounds].size.height;
    if (!NSPointInRect(p, [self bounds]))
        return nil;
    if (p.y >= H - DK_BAR_H || p.x < DK_RAIL_W || open)
        return self;
    return nil;
}

- (void)mouseMoved:(NSEvent *)e
{
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    int t = [self targetAt:p];
    if (t != hover) {
        hover = t;
        [self showHover];
    }
    {   /* the tooltip of what's under the mouse */
        NSString *tip = nil;
        NSRect a = NSZeroRect;
        int side = 0;
        if (t == HBurger) { tip = @"Menu"; a = NSRectFromCGRect([self burgerRect]); }
        else if (t == HGear) { tip = @"Settings"; a = NSRectFromCGRect([self gearRect]); }
        else if (t == HAvatar) { tip = @"Switch user"; a = NSRectFromCGRect([self avatarRect]); }
        else if (t >= 0 && !open) {
            int i;
            for (i = 0; i < (int)[railMap count]; i++)
                if ([[railMap objectAtIndex:i] intValue] == t) {
                    tip = [[items objectAtIndex:t] objectForKey:@"title"];
                    a = NSRectFromCGRect([self railSlot:i]);
                    side = 1;
                }
        }
        LMDeskTip(self, tip, a, side);
    }
}

- (void)mouseExited:(NSEvent *)e
{
    hover = HNone;
    [self showHover];
    LMDeskTip(self, nil, NSZeroRect, 0);
}

- (void)mouseDown:(NSEvent *)e
{
    LMDeskTip(self, nil, NSZeroRect, 0);
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    int t = [self targetAt:p];
    if (t == HBurger) {
        if (open) [self closePanel]; else [self openPanel];
    } else if (t == HSearch) {
        if (searching)
            [[self window] makeFirstResponder:self];
        else
            [self chooseKind:@"search"];
    } else if (t == HGear) {
        [self chooseKind:@"settings"];
    } else if (t == HAvatar) {
        if ([delegate respondsToSelector:@selector(sidebarAccount)])
            [delegate sidebarAccount];
    } else if (t >= 0 && t < (int)[items count]) {
        [self chooseItem:[items objectAtIndex:t]];
    } else if (open) {
        [self closePanel];
    }
}

- (void)chooseKind:(NSString *)kind
{
    NSDictionary *it = [self itemNamed:kind];
    if (it)
        [self chooseItem:it];
}

- (void)chooseItem:(NSDictionary *)it
{
    if (open)
        [self closePanel];
    if ([delegate respondsToSelector:@selector(sidebarChose:)])
        [delegate sidebarChose:it];
}

/* ---- open and close ---- */

- (void)openPanel
{
    int i;
    open = YES;
    focus = 0;
    for (i = 0; i < (int)[items count]; i++)
        if ([[LMDeskNav idOf:[items objectAtIndex:i]] isEqual:current])
            focus = i;
    [self layoutAll];
    [[self window] makeFirstResponder:self];
}

- (void)closePanel
{
    if (!open)
        return;
    open = NO;
    focus = -1;
    [self layoutAll];
    if ([delegate respondsToSelector:@selector(sidebarClosed)])
        [delegate sidebarClosed];
}

- (BOOL)performAction:(LMAction)a
{
    int n = (int)[items count];
    if (!open)
        return NO;
    if (a == LMActUp && focus > 0) focus--;
    else if (a == LMActDown && focus < n - 1) focus++;
    else if (a == LMActSelect && focus >= 0 && focus < n) {
        [self chooseItem:[items objectAtIndex:focus]];
        return YES;
    } else if (a == LMActBack || a == LMActMenu || a == LMActRight || a == LMActLeft) {
        [self closePanel];
        return YES;
    }
    hover = HNone;
    [self showHover];
    return YES;
}

- (void)keyDown:(NSEvent *)e
{
    if (searching && !open) {
        unsigned short kc = [e keyCode];
        NSString *c = [e characters];
        if (kc == 53) {                                          /* Esc: leave Search */
            if ([delegate respondsToSelector:@selector(sidebarSearchCancelled)])
                [delegate sidebarSearchCancelled];
            return;
        }
        if (kc == 36 || kc == 76 || kc == 125) {                 /* Return or Down: on to the results */
            if ([delegate respondsToSelector:@selector(sidebarSearchDone)])
                [delegate sidebarSearchDone];
            return;
        }
        if (kc == 51 || kc == 117) {                             /* Delete */
            if ([query length]) {
                [query deleteCharactersInRange:NSMakeRange([query length] - 1, 1)];
                [self queryChanged];
            }
            return;
        }
        if ([c length] && !([e modifierFlags] & NSCommandKeyMask) && [c characterAtIndex:0] >= 32 && [c characterAtIndex:0] < 0xF700) {
            [self typeText:c];
            return;
        }
    }
    [self performAction:LMActionForKey(e)];
}

/* ---- the search box ---- */

- (void)showQuery
{
    double W = [self bounds].size.width, H = [self bounds].size.height, x = SEARCH_X + 42, tw;
    (void)W;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    if ([query length]) {
        searchText.string = query;
        searchText.foregroundColor = LMGrey(0.97, 1);
    } else {
        searchText.string = searching ? @"" : @"Search";
        searchText.foregroundColor = LMGrey(0.55, 1);
    }
    tw = MIN(SEARCH_W - 70, LMTextWidth([query length] ? query : @"", 15, NO));
    caret.frame = CGRectMake(x + tw + 1, H - DK_BAR_H + (DK_BAR_H - 18) / 2, 1.5, 18);
    caret.hidden = !searching;
    [CATransaction commit];
}

- (void)queryChanged
{
    [self showQuery];
    if ([delegate respondsToSelector:@selector(sidebarSearchChanged:)])
        [delegate sidebarSearchChanged:[[query copy] autorelease]];
}

- (void)typeText:(NSString *)s
{
    [query appendString:s];
    [self queryChanged];
}

- (void)beginSearch
{
    searching = YES;
    [query setString:@""];
    [self queryChanged];                          /* the page empties too */
    [[self window] makeFirstResponder:self];
}

/* coming back to the results page (from an item): show what was searched, keys go to the results */
- (void)resumeSearch:(NSString *)q
{
    searching = NO;
    [query setString:q ? q : @""];
    [self showQuery];
}

- (void)endSearch
{
    if (!searching && ![query length])
        return;
    searching = NO;
    [query setString:@""];
    [self showQuery];
}

- (void)startReorder { }

@end
