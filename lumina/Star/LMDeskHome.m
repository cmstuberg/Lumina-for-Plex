#import "LMDeskHome.h"
#import "LMDeskStyle.h"
#import "LMLibrary.h"
#import "LMArt.h"
#import "LMDraw.h"
#import "PKItem.h"

#define CARD_W   146.0
#define CARD_H   219.0
#define GAP      28.0
#define STEP     (CARD_W + GAP)
#define HEAD_H   46.0            /* a row's heading band */
#define TEXT_H   62.0            /* three lines under a poster */
#define ROW_PAD  30.0
#define ROW_H    (ROW_PAD + TEXT_H + CARD_H + HEAD_H)
#define TABS_H   46.0
#define CORNER   4.0
#define ARROW    28.0

enum { DownNone = 0, DownCard, DownArrow, DownTab, DownThumb, DownHBar };

/* ---- pictures arriving ---- */

@interface LMDeskLoader : NSObject {
@public
    CALayer  *layer;
    NSString *key;
    int       w, h;
}
- (void)got:(NSImage *)img;
@end

static NSMutableDictionary *cutCache;     /* key -> CGImage: posters already cut */

@implementation LMDeskLoader
- (void)got:(NSImage *)img
{
    CGImageRef cg = key ? (CGImageRef)[cutCache objectForKey:key] : NULL;
    if (cg)
        CGImageRetain(cg);
    else {
        cg = LMCardImage(img, w, h, CORNER);
        if (!cg)
            return;
        if (key) {
            if (!cutCache)
                cutCache = [[NSMutableDictionary alloc] init];
            if ([cutCache count] > 700)
                [cutCache removeAllObjects];
            [cutCache setObject:(id)cg forKey:key];
        }
    }
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    layer.contents = (id)cg;
    [CATransaction commit];
    CGImageRelease(cg);
}
- (void)dealloc { [layer release]; [key release]; [super dealloc]; }
@end

/* the three lines under a card, as Plex Web writes them */
static void cardLines(LMEntry *en, NSString **a, NSString **b, NSString **c)
{
    PKItem *it = [en item];
    NSString *t = [it typeName];
    long long seasons = [it integer:@"childCount"], unwatched = [it integer:@"leafCount"] - [it integer:@"viewedLeafCount"];
    *a = [en title];
    *b = nil;
    *c = nil;
    if ([t isEqual:@"episode"]) {
        *b = [it title];
        if ([it parentIndex] > 0 && [it index] > 0)
            *c = [NSString stringWithFormat:@"S%d \u00b7 E%d", [it parentIndex], [it index]];
    } else if ([t isEqual:@"movie"]) {
        if ([it year] > 0)
            *b = [NSString stringWithFormat:@"%d", [it year]];
    } else if ([t isEqual:@"show"]) {
        if (seasons > 0)
            *b = [NSString stringWithFormat:@"%lld season%@", seasons, seasons == 1 ? @"" : @"s"];
        else if ([it year] > 0)
            *b = [NSString stringWithFormat:@"%d", [it year]];
        if (unwatched > 0 && [it integer:@"leafCount"] > 0)
            *c = [NSString stringWithFormat:@"%lld unwatched", unwatched];
    } else if ([t isEqual:@"season"]) {
        *b = [it title];
        if ([it integer:@"leafCount"] > 0)
            *c = [NSString stringWithFormat:@"%lld episode%@", [it integer:@"leafCount"], [it integer:@"leafCount"] == 1 ? @"" : @"s"];
    } else
        *b = [en subtitle];
}

@interface LMDeskHome (Private)
- (void)build;
- (void)layoutAll;
- (void)applyScroll;
- (void)showTabs;
- (void)hideNote;
- (void)scrollRow:(int)ri by:(int)dir;
- (void)openFocused;
- (void)ensureVisible;
- (void)showHot;
- (void)applyRow:(int)ri;
@end

@implementation LMDeskHome

- (id)initWithFrame:(NSRect)f
{
    if ((self = [super initWithFrame:f])) {
        rowViews = [[NSMutableArray alloc] init];
        loaders = [[NSMutableArray alloc] init];
        tabLayers = [[NSMutableArray alloc] init];
        hotRow = hotCol = focusRow = focusCol = -1;
        hotTab = -1;
        focusRow = focusCol = 0;
        root = [[CALayer layer] retain];
        root.frame = CGRectMake(0, 0, f.size.width, f.size.height);
        root.backgroundColor = LMDeskPage();
        ct = [CALayer layer];
        ct.anchorPoint = CGPointMake(0, 0);
        [root addSublayer:ct];
        tabBg = [CALayer layer];
        tabBg.anchorPoint = CGPointMake(0, 0);
        tabBg.backgroundColor = LMDeskPage();
        tabBg.zPosition = 3;
        tabBg.hidden = YES;
        [root addSublayer:tabBg];
        tabUnder = [CALayer layer];
        tabUnder.anchorPoint = CGPointMake(0, 0);
        tabUnder.backgroundColor = LMDeskGold();
        tabUnder.hidden = YES;
        tabUnder.zPosition = 4;
        [root addSublayer:tabUnder];
        dragRow = -1;
        openSel = @selector(homeOpen:);
        backSel = @selector(homeBack);
        vTrack = [CALayer layer];
        vTrack.anchorPoint = CGPointMake(0, 0);
        vTrack.backgroundColor = LMGrey(1, 0.07);
        vTrack.cornerRadius = 4;
        vTrack.zPosition = 5;
        vTrack.hidden = YES;
        [root addSublayer:vTrack];
        thumb = [CALayer layer];
        thumb.anchorPoint = CGPointMake(0, 0);
        thumb.backgroundColor = LMGrey(1, 0.3);
        thumb.cornerRadius = 3;
        thumb.zPosition = 6;
        thumb.hidden = YES;
        [root addSublayer:thumb];
        hotDim = [[CALayer layer] retain];          /* these three come and go: kept by us */
        hotDim.anchorPoint = CGPointMake(0, 0);
        hotDim.backgroundColor = LMGrey(0, 0.42);
        hotRing = [[CALayer layer] retain];
        hotRing.anchorPoint = CGPointMake(0, 0);
        hotRing.borderColor = LMDeskGold();
        hotRing.borderWidth = 2;
        hotPlay = [[CALayer layer] retain];
        hotPlay.anchorPoint = CGPointMake(0, 0);
        {
            CGImageRef c = LMDeskCircle(60, 0, 0, 0, 0.35, 3, 1, 1, 1), p = LMIconImage(@"play", 26, 1, 1, 1, 1);
            hotPlay.bounds = CGRectMake(0, 0, 60, 60);
            hotPlay.contents = (id)c;
            if (c) CGImageRelease(c);
            if (p) {                              /* the triangle, in the circle */
                CALayer *tri = [CALayer layer];
                tri.frame = CGRectMake(17, 17, 26, 26);
                tri.contents = (id)p;
                [hotPlay addSublayer:tri];
                CGImageRelease(p);
            }
        }
        noteL = LMDeskLabel(17, NO, 0.95);
        noteL.alignmentMode = kCAAlignmentCenter;
        noteL.backgroundColor = LMGrey(0.12, 0.95);
        noteL.hidden = YES;
        noteL.zPosition = 8;
        [root addSublayer:noteL];
        [self setLayer:root];
        [self setWantsLayer:YES];
        [self setHidden:NO];
    }
    return self;
}

- (void)dealloc
{
    [hotDim release]; [hotRing release]; [hotPlay release];
    [root release]; [rows release]; [rowViews release]; [loaders release]; [tabLayers release];
    [tabNames release]; [rowsSignature release]; [tracking release];
    [super dealloc];
}

- (void)setDelegate:(id)d { delegate = d; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)isOpaque { return YES; }
- (BOOL)isFlipped { return NO; }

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
    if (rows)
        [self layoutAll];
}

/* ---- geometry ---- */

- (double)contentTop { return DK_BAR_H + (tabNames ? TABS_H : 0); }
- (double)viewportH { return [self bounds].size.height - [self contentTop]; }
- (double)maxScroll { return MAX(0, totalH - [self viewportH]); }
- (int)visibleCols { return MAX(1, (int)floor(([self bounds].size.width - DK_LEFT - DK_RIGHT + GAP) / STEP)); }

/* ---- the rows ---- */

- (void)setRows:(NSArray *)r
{
    NSString *keep = focusRow >= 0 && focusRow < (int)[rows count] ? [[rows objectAtIndex:focusRow] identifier] : nil;
    NSMutableArray *shown = [NSMutableArray array];
    NSEnumerator *e = [r objectEnumerator];
    LMRow *row;
    int i;
    if ([r count])
        [self hideNote];                          /* rows came: a "Loading" or "No ..." message is done */
    while ((row = [e nextObject]))            /* libraries live in the panel and the rail, not in a row */
        if (![[row identifier] isEqual:@"lumina.libraries"] && [[row entries] count])
            [shown addObject:row];
    {   /* the same rows with the same items and progress: nothing to rebuild */
        NSMutableString *sig = [NSMutableString string];
        NSEnumerator *re = [shown objectEnumerator];
        LMRow *x;
        while ((x = [re nextObject])) {
            NSEnumerator *ee = [[x entries] objectEnumerator];
            LMEntry *en;
            [sig appendFormat:@"|%@:", [x identifier]];
            while ((en = [ee nextObject]))
                [sig appendFormat:@"%@/%lld/%d,", [[en item] ratingKey], [[en item] integer:@"viewOffset"], [[en item] viewCount]];
        }
        if ([sig isEqual:rowsSignature]) {
            [rows autorelease];
            rows = [shown retain];
            return;
        }
        [rowsSignature autorelease];
        rowsSignature = [sig copy];
    }
    [rows autorelease];
    rows = [shown retain];
    if (keep)
        for (i = 0; i < (int)[rows count]; i++)
            if ([[[rows objectAtIndex:i] identifier] isEqual:keep])
                focusRow = i;
    if (focusRow >= (int)[rows count])
        focusRow = MAX(0, (int)[rows count] - 1);
    scrollY = MIN(scrollY, [self maxScroll]);
    [self build];
}

- (void)build
{
    double W = [self bounds].size.width;
    int ri, cw = (int)CARD_W, ch = (int)CARD_H;
    NSMutableArray *wanted = [NSMutableArray array];
    generation++;
    [hotDim removeFromSuperlayer];
    [hotRing removeFromSuperlayer];
    [hotPlay removeFromSuperlayer];
    hotRow = hotCol = -1;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    ct.sublayers = nil;
    [rowViews removeAllObjects];
    [loaders removeAllObjects];
    totalH = [rows count] * ROW_H + 24;
    for (ri = 0; ri < (int)[rows count]; ri++) {
        LMRow *r = [rows objectAtIndex:ri];
        CALayer *rl = [CALayer layer], *strip = [CALayer layer];
        CATextLayer *head = LMDeskLabel(22, YES, 0.97);
        NSMutableArray *groups = [NSMutableArray array];
        CALayer *aL = [CALayer layer], *aR = [CALayer layer];
        int ci;
        rl.anchorPoint = CGPointMake(0, 0);
        rl.frame = CGRectMake(0, totalH - (ri + 1) * ROW_H, W, ROW_H);
        head.string = [r title];
        head.frame = CGRectMake(DK_LEFT, ROW_H - 38, W - DK_LEFT - 140, 30);
        [rl addSublayer:head];
        strip.anchorPoint = CGPointMake(0, 0);
        strip.frame = CGRectMake(DK_LEFT, ROW_PAD, 1, TEXT_H + CARD_H);
        [rl addSublayer:strip];
        for (ci = 0; ci < (int)[[r entries] count]; ci++) {
            LMEntry *en = [[r entries] objectAtIndex:ci];
            PKItem *it = [en item];
            NSString *t = [it typeName], *l1, *l2, *l3;
            CALayer *g = [CALayer layer], *poster = [CALayer layer];
            LMDeskLoader *ld = [[[LMDeskLoader alloc] init] autorelease];
            NSImage *img = [[LMArt shared] cached:[en posterPath] client:[[en server] client] width:cw height:ch];
            BOOL provider = [[it dictionary] objectForKey:@"luminaProvider"] != nil;
            double prog = [en progress];
            long long unwatched = !provider && ([t isEqual:@"show"] || [t isEqual:@"season"]) ? [it integer:@"leafCount"] - [it integer:@"viewedLeafCount"] : 0;
            BOOL watched = provider ? NO : ([t isEqual:@"movie"] || [t isEqual:@"episode"]) ? [it viewCount] > 0 && prog <= 0.01
                         : (([t isEqual:@"show"] || [t isEqual:@"season"]) && [it integer:@"leafCount"] > 0 && unwatched == 0);
            g.anchorPoint = CGPointMake(0, 0);
            g.frame = CGRectMake(ci * STEP, 0, CARD_W, TEXT_H + CARD_H);
            poster.anchorPoint = CGPointMake(0, 0);
            poster.frame = CGRectMake(0, TEXT_H, CARD_W, CARD_H);
            if (!img) {
                CGImageRef ph = LMPlaceholderImage([en title], cw, ch, CORNER, 1.0);
                poster.contents = (id)ph;
                if (ph) CGImageRelease(ph);
            }
            [g addSublayer:poster];
            if (prog > 0.01) {                    /* the watched part, along the bottom of the poster */
                CALayer *track = [CALayer layer], *bar = [CALayer layer];
                track.anchorPoint = CGPointMake(0, 0);
                track.frame = CGRectMake(0, TEXT_H, CARD_W, 4);
                track.backgroundColor = LMGrey(0, 0.55);
                bar.anchorPoint = CGPointMake(0, 0);
                bar.frame = CGRectMake(0, TEXT_H, CARD_W * MIN(1, prog), 4);
                bar.backgroundColor = LMDeskGold();
                [g addSublayer:track];
                [g addSublayer:bar];
            }
            if (unwatched > 0 || watched) {
                static NSMutableDictionary *badges;
                NSString *bk = unwatched > 0 ? [NSString stringWithFormat:@"%lld", unwatched] : @"\u2713";
                CGImageRef bi = (CGImageRef)[badges objectForKey:bk];
                CALayer *badge = [CALayer layer];
                if (!bi) {
                    bi = LMBadgeImage(unwatched > 0 ? bk : nil, 26, 1.0);
                    if (!badges)
                        badges = [[NSMutableDictionary alloc] init];
                    [badges setObject:(id)bi forKey:bk];
                    CGImageRelease(bi);
                    bi = (CGImageRef)[badges objectForKey:bk];
                }
                badge.anchorPoint = CGPointMake(1, 1);
                badge.bounds = CGRectMake(0, 0, CGImageGetWidth(bi), CGImageGetHeight(bi));
                badge.position = CGPointMake(CARD_W, TEXT_H + CARD_H);
                badge.contents = (id)bi;
                [g addSublayer:badge];
            }
            cardLines(en, &l1, &l2, &l3);
            if ([l1 length]) {
                CATextLayer *x = LMDeskLabel(14, NO, 0.95);
                x.string = l1;
                x.frame = CGRectMake(0, TEXT_H - 21, CARD_W, 19);
                [g addSublayer:x];
            }
            if ([l2 length]) {
                CATextLayer *x = LMDeskLabel(13, NO, 0.6);
                x.string = l2;
                x.frame = CGRectMake(0, TEXT_H - 39, CARD_W, 17);
                [g addSublayer:x];
            }
            if ([l3 length]) {
                CATextLayer *x = LMDeskLabel(13, NO, 0.6);
                x.string = l3;
                x.frame = CGRectMake(0, TEXT_H - 57, CARD_W, 17);
                [g addSublayer:x];
            }
            [strip addSublayer:g];
            [groups addObject:g];
            ld->layer = [poster retain];
            ld->w = cw;
            ld->h = ch;
            if ([en posterPath])
                ld->key = [[NSString alloc] initWithFormat:@"%@%@@%dx%d", [[[en server] client] baseURL], [en posterPath], cw, ch];
            [loaders addObject:ld];
            if (img)
                [ld got:img];
            else
                [wanted addObject:[NSArray arrayWithObjects:ld, en, nil]];
        }
        {   /* the row's < and > buttons at the end of its heading line */
            CGImageRef il = LMArrowImage(24, NO), ir = LMArrowImage(24, YES);
            aL.anchorPoint = CGPointMake(0, 0);
            aL.frame = CGRectMake(W - DK_RIGHT - 68, ROW_H - 40, 30, 30);
            aL.contents = (id)il;
            aR.anchorPoint = CGPointMake(0, 0);
            aR.frame = CGRectMake(W - DK_RIGHT - 34, ROW_H - 40, 30, 30);
            aR.contents = (id)ir;
            aL.hidden = aR.hidden = YES;
            if (il) CGImageRelease(il);
            if (ir) CGImageRelease(ir);
            [rl addSublayer:aL];
            [rl addSublayer:aR];
        }
        {   /* the row's own bar under its posters, like Sonora's shelves: a mouse with one button and no wheel needs it */
            CALayer *tr = [CALayer layer], *th = [CALayer layer];
            tr.anchorPoint = CGPointMake(0, 0);
            tr.backgroundColor = LMGrey(1, 0.10);
            tr.cornerRadius = 4;
            th.anchorPoint = CGPointMake(0, 0);
            th.backgroundColor = LMGrey(1, 0.34);
            th.cornerRadius = 4;
            tr.hidden = th.hidden = YES;
            [rl addSublayer:tr];
            [rl addSublayer:th];
            [ct addSublayer:rl];
            [rowViews addObject:[NSMutableDictionary dictionaryWithObjectsAndKeys:rl, @"layer", strip, @"strip", groups, @"groups",
                                 [NSNumber numberWithInt:0], @"first", aL, @"arrowL", aR, @"arrowR", tr, @"hTrack", th, @"hThumb", nil]];
        }
    }
    [CATransaction commit];
    [self layoutAll];
    {   /* pictures not on hand: the last row first (the art loader serves the newest request first) */
        NSEnumerator *we = [wanted reverseObjectEnumerator];
        NSArray *w;
        while ((w = [we nextObject])) {
            LMEntry *en = [w objectAtIndex:1];
            NSImage *img = [[LMArt shared] image:[en posterPath] client:[[en server] client] width:cw height:ch
                                             for:[w objectAtIndex:0] selector:@selector(got:)];
            if (img)
                [[w objectAtIndex:0] got:img];
        }
    }
}

/* positions that follow the window's size and the scroll */
- (void)layoutAll
{
    double W = [self bounds].size.width;
    int ri, vis = [self visibleCols];
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    for (ri = 0; ri < (int)[rowViews count]; ri++) {
        NSDictionary *rv = [rowViews objectAtIndex:ri];
        [(CALayer *)[rv objectForKey:@"layer"] setFrame:CGRectMake(0, totalH - (ri + 1) * ROW_H, W, ROW_H)];
        [(CALayer *)[rv objectForKey:@"arrowL"] setFrame:CGRectMake(W - DK_RIGHT - 68, ROW_H - 40, 30, 30)];
        [(CALayer *)[rv objectForKey:@"arrowR"] setFrame:CGRectMake(W - DK_RIGHT - 34, ROW_H - 40, 30, 30)];
        [self applyRow:ri];
        (void)vis;
    }
    [self applyScroll];
    [self showTabs];
    [CATransaction commit];
}

/* a row's posters, its bar and its buttons for its current first poster */
- (void)applyRow:(int)ri
{
    NSDictionary *rv = [rowViews objectAtIndex:ri];
    CALayer *strip = [rv objectForKey:@"strip"], *tr = [rv objectForKey:@"hTrack"], *th = [rv objectForKey:@"hThumb"];
    NSArray *groups = [rv objectForKey:@"groups"];
    double W = [self bounds].size.width, trackW = W - DK_LEFT - DK_RIGHT;
    int n = (int)[groups count], vis = [self visibleCols], first = [[rv objectForKey:@"first"] intValue], gi;
    BOOL scrolls = n > vis;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    strip.position = CGPointMake(DK_LEFT - first * STEP, ROW_PAD);
    for (gi = 0; gi < n; gi++)
        [[groups objectAtIndex:gi] setHidden:gi < first];
    tr.hidden = th.hidden = !scrolls;
    if (scrolls) {
        double tw = MAX(48, trackW * vis / n), tx = DK_LEFT + (trackW - tw) * (n - vis > 0 ? (double)first / (n - vis) : 0);
        tr.frame = CGRectMake(DK_LEFT, 7, trackW, 8);
        th.frame = CGRectMake(tx, 7, tw, 8);
        th.backgroundColor = LMGrey(1, dragRow == ri ? 0.6 : 0.34);
    }
    [[rv objectForKey:@"arrowL"] setHidden:!scrolls];
    [[rv objectForKey:@"arrowR"] setHidden:!scrolls];
    [[rv objectForKey:@"arrowL"] setOpacity:first > 0 ? 1 : 0.3];
    [[rv objectForKey:@"arrowR"] setOpacity:first + vis < n ? 1 : 0.3];
    [CATransaction commit];
}

- (void)applyScroll
{
    double H = [self bounds].size.height, W = [self bounds].size.width, vp = [self viewportH], mx = [self maxScroll];
    scrollY = MAX(0, MIN(mx, scrollY));
    ct.bounds = CGRectMake(0, 0, W, totalH);
    ct.position = CGPointMake(0, H - [self contentTop] - totalH + scrollY);
    if (mx > 0) {                                  /* the scroll bar: a track and a thumb along the right edge */
        double th = MAX(36, vp * vp / totalH), travel = vp - th - 8;
        vTrack.frame = CGRectMake(W - 12, H - [self contentTop] - vp + 4, 8, vp - 8);
        vTrack.hidden = NO;
        thumb.frame = CGRectMake(W - 12, H - [self contentTop] - 4 - th - travel * scrollY / mx, 8, th);
        thumb.backgroundColor = LMGrey(1, thumbHot || dragging ? 0.62 : 0.36);
        thumb.hidden = NO;
    } else
        thumb.hidden = vTrack.hidden = YES;
}

/* ---- tabs ---- */

- (void)setTabs:(NSArray *)names active:(int)i
{
    [tabNames autorelease];
    tabNames = [names count] ? [names copy] : nil;
    tabActive = i;
    [self showTabs];
    if (rows)
        [self layoutAll];
}

- (double)tabX:(int)i
{
    double W = [self bounds].size.width, total = 0, x;
    int j;
    for (j = 0; j < (int)[tabNames count]; j++)
        total += LMTextWidth([tabNames objectAtIndex:j], 16, NO) + (j ? 44 : 0);
    x = (W - total) / 2;
    for (j = 0; j < i; j++)
        x += LMTextWidth([tabNames objectAtIndex:j], 16, NO) + 44;
    return x;
}

- (void)showTabs
{
    double H = [self bounds].size.height;
    int i;
    CALayer *l;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    while ((l = [tabLayers lastObject])) {
        [l removeFromSuperlayer];
        [tabLayers removeLastObject];
    }
    tabUnder.hidden = YES;
    for (i = 0; i < (int)[tabNames count]; i++) {
        NSString *s = [tabNames objectAtIndex:i];
        CATextLayer *t = LMDeskLabel(16, i == tabActive, i == tabActive || i == hotTab ? 1 : 0.62);
        double x = [self tabX:i], w = LMTextWidth(s, 16, i == tabActive);
        t.string = s;
        t.frame = CGRectMake(x, H - DK_BAR_H - 32, w + 4, 22);
        t.zPosition = 4;
        [root addSublayer:t];
        [tabLayers addObject:t];
        if (i == tabActive) {
            tabUnder.frame = CGRectMake(x - 8, H - DK_BAR_H - TABS_H + 4, w + 16, 2);
            tabUnder.hidden = NO;
        }
    }
    tabBg.hidden = !tabNames;                       /* a solid strip behind the tabs: rows scroll under it */
    tabBg.frame = CGRectMake(0, H - DK_BAR_H - TABS_H, [self bounds].size.width, TABS_H);
    [CATransaction commit];
}

/* ---- hit testing ---- */

/* what's under a point: a card (row, col), an arrow (row, +-1), a tab (index) or nothing */
- (int)kindAt:(NSPoint)p row:(int *)row col:(int *)col
{
    double H = [self bounds].size.height, W = [self bounds].size.width, yTop = H - p.y, cy;
    int ri;
    *row = *col = -1;
    if (yTop < DK_BAR_H)
        return DownNone;
    if (tabNames && yTop < DK_BAR_H + TABS_H) {
        int i;
        for (i = 0; i < (int)[tabNames count]; i++) {
            double x = [self tabX:i], w = LMTextWidth([tabNames objectAtIndex:i], 16, i == tabActive);
            if (p.x >= x - 14 && p.x <= x + w + 14) {
                *col = i;
                return DownTab;
            }
        }
        return DownNone;
    }
    if (p.x >= W - 18 && [self maxScroll] > 0) {
        *col = 0;
        return DownThumb;
    }
    cy = yTop - [self contentTop] + scrollY;
    ri = (int)floor(cy / ROW_H);
    if (ri < 0 || ri >= (int)[rows count])
        return DownNone;
    {
        double local = cy - ri * ROW_H;
        NSDictionary *rv = [rowViews objectAtIndex:ri];
        int first = [[rv objectForKey:@"first"] intValue], n = (int)[[[rows objectAtIndex:ri] entries] count], vis = [self visibleCols];
        *row = ri;
        if (local < HEAD_H) {                       /* the heading band: the row's arrows */
            if (n > vis && p.x >= W - DK_RIGHT - 68 && p.x <= W - DK_RIGHT - 38 && first > 0) { *col = -1; return DownArrow; }
            if (n > vis && p.x >= W - DK_RIGHT - 34 && p.x <= W - DK_RIGHT - 4 && first + vis < n) { *col = 1; return DownArrow; }
            return DownNone;
        }
        if (n > vis && local >= ROW_H - 26 && local <= ROW_H - 2 && p.x >= DK_LEFT && p.x <= W - DK_RIGHT) {
            *col = 0;
            return DownHBar;
        }
        if (local < HEAD_H + CARD_H + TEXT_H - 14) {
            double sx = p.x - DK_LEFT + first * STEP;
            int c;
            if (sx < 0)
                return DownNone;
            c = (int)floor(sx / STEP);
            if (c < n && sx - c * STEP <= CARD_W) {
                *col = c;
                return DownCard;
            }
        }
    }
    return DownNone;
}

/* the overlay on the hot (mouse) or focused (keyboard) card */
- (void)showHot
{
    int r = hotRow >= 0 ? hotRow : (kbFocus ? focusRow : -1), c = hotRow >= 0 ? hotCol : (kbFocus ? focusCol : -1);
    BOOL mouse = hotRow >= 0;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    [hotDim removeFromSuperlayer];
    [hotRing removeFromSuperlayer];
    [hotPlay removeFromSuperlayer];
    if (r >= 0 && r < (int)[rowViews count]) {
        NSArray *groups = [[rowViews objectAtIndex:r] objectForKey:@"groups"];
        if (c >= 0 && c < (int)[groups count]) {
            CALayer *g = [groups objectAtIndex:c];
            hotRing.frame = CGRectMake(0, TEXT_H, CARD_W, CARD_H);
            [g addSublayer:hotRing];
            if (mouse) {
                hotDim.frame = CGRectMake(0, TEXT_H, CARD_W, CARD_H);
                hotPlay.position = CGPointMake((CARD_W - 60) / 2, TEXT_H + (CARD_H - 60) / 2);
                [g insertSublayer:hotDim below:hotRing];
                [g addSublayer:hotPlay];
            }
        }
    }
    [CATransaction commit];
}

- (void)mouseMoved:(NSEvent *)e
{
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    int row, col, k = [self kindAt:p row:&row col:&col], nr = -1, nc = -1, ht = -1;
    BOOL th = k == DownThumb;
    if (k == DownCard || k == DownArrow) {
        nr = row;
        nc = k == DownCard ? col : -1;
    } else if (row >= 0) {                      /* in a row's band but not on a card */
        nr = row;
    }
    if (k == DownTab)
        ht = col;
    if (nr != hotRow || nc != hotCol || ht != hotTab || th != thumbHot) {
        BOOL tabs = ht != hotTab;
        hotRow = nr;
        hotCol = nc;
        hotTab = ht;
        thumbHot = th;
        [self showHot];
        if (tabs)
            [self showTabs];
        [self applyScroll];
    }
    [[NSCursor arrowCursor] set];
    LMDeskTip(self, k == DownArrow ? (col < 0 ? @"Scroll left" : @"Scroll right") : nil, NSMakeRect(p.x - 1, p.y - 6, 2, 2), 0);
}

- (void)mouseExited:(NSEvent *)e
{
    LMDeskTip(self, nil, NSZeroRect, 0);
    hotRow = hotCol = -1;
    hotTab = -1;
    thumbHot = NO;
    [self showHot];
    [self showTabs];
    [self applyScroll];
}

- (void)mouseDown:(NSEvent *)e
{
    LMDeskTip(self, nil, NSZeroRect, 0);
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    int row, col, k = [self kindAt:p row:&row col:&col];
    downKind = k;
    downRow = row;
    downCol = col;
    kbFocus = NO;
    if (k == DownHBar) {                        /* a drag on the row's thumb, or a page left/right in its track */
        CALayer *th = [[rowViews objectAtIndex:row] objectForKey:@"hThumb"];
        if (p.x >= th.frame.origin.x && p.x <= th.frame.origin.x + th.frame.size.width) {
            dragRow = row;
            dragOffset = p.x - th.frame.origin.x;
            [self applyRow:row];
        } else
            [self scrollRow:row by:p.x > th.frame.origin.x ? 1 : -1];
        return;
    }
    if (k == DownThumb) {                       /* a drag on the thumb, or a page up/down in the track */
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
    if (dragRow >= 0 && dragRow < (int)[rowViews count]) {
        NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
        NSMutableDictionary *rv = [rowViews objectAtIndex:dragRow];
        CALayer *th = [rv objectForKey:@"hThumb"];
        double trackW = [self bounds].size.width - DK_LEFT - DK_RIGHT, tw = th.frame.size.width;
        int n = (int)[[[rows objectAtIndex:dragRow] entries] count], vis = [self visibleCols], first;
        if (trackW - tw > 0 && n > vis) {
            first = (int)floor((p.x - dragOffset - DK_LEFT) / (trackW - tw) * (n - vis) + 0.5);
            first = MAX(0, MIN(n - vis, first));
            [rv setObject:[NSNumber numberWithInt:first] forKey:@"first"];
            [self applyRow:dragRow];
        }
        return;
    }
    if (dragging) {
        NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
        double H = [self bounds].size.height, vp = [self viewportH], th = thumb.frame.size.height, travel = vp - th - 8;
        double top = H - [self contentTop] - 4 - th;                 /* the thumb's y when scrolled to the top */
        double y = p.y - dragOffset;
        if (travel > 0)
            scrollY = (top - y) / travel * [self maxScroll];
        [self applyScroll];
    }
}

- (void)mouseUp:(NSEvent *)e
{
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    int row, col, k = [self kindAt:p row:&row col:&col];
    if (dragRow >= 0) {
        int r = dragRow;
        dragRow = -1;
        [self applyRow:r];
        return;
    }
    if (dragging) {
        dragging = NO;
        [self applyScroll];
        return;
    }
    if (k != downKind || row != downRow || col != downCol)
        return;
    if (k == DownTab) {
        if (col != tabActive && [delegate respondsToSelector:@selector(home:tab:)])
            [delegate home:self tab:col];
    } else if (k == DownArrow) {
        [self scrollRow:row by:col];
    } else if (k == DownCard) {
        focusRow = row;
        focusCol = col;
        [self openFocused];
    }
}

- (void)scrollRow:(int)ri by:(int)dir
{
    NSMutableDictionary *rv = [rowViews objectAtIndex:ri];
    int n = (int)[[[rows objectAtIndex:ri] entries] count], vis = [self visibleCols], first = [[rv objectForKey:@"first"] intValue];
    first += dir * MAX(1, vis - 1);
    first = MAX(0, MIN(MAX(0, n - vis), first));
    [rv setObject:[NSNumber numberWithInt:first] forKey:@"first"];
    [self applyRow:ri];
    [self showHot];
}

- (void)scrollBy:(double)px
{
    scrollY += px;
    [self applyScroll];
}

- (void)scrollWheel:(NSEvent *)e
{
    scrollY -= [e deltaY] * 38;
    [self applyScroll];
}

/* ---- keyboard ---- */

- (void)keyDown:(NSEvent *)e
{
    [self performAction:LMActionForKey(e)];
}

- (void)openFocused
{
    LMEntry *en = [self focused];
    if (en && [delegate respondsToSelector:openSel])
        [delegate performSelector:openSel withObject:en];
}

- (void)ensureVisible
{
    double vp = [self viewportH], top = focusRow * ROW_H, bottom = top + ROW_H;
    if (top < scrollY)
        scrollY = top;
    else if (bottom > scrollY + vp)
        scrollY = bottom - vp;
    if (focusRow >= 0 && focusRow < (int)[rowViews count]) {
        NSMutableDictionary *rv = [rowViews objectAtIndex:focusRow];
        int first = [[rv objectForKey:@"first"] intValue], vis = [self visibleCols];
        if (focusCol < first)
            first = focusCol;
        else if (focusCol >= first + vis)
            first = focusCol - vis + 1;
        [rv setObject:[NSNumber numberWithInt:first] forKey:@"first"];
    }
    [self layoutAll];
}

- (BOOL)performAction:(LMAction)a
{
    int n = (int)[rows count];
    if (a == LMActBack || a == LMActMenu) {
        if ([delegate respondsToSelector:backSel])
            [delegate performSelector:backSel];
        return YES;
    }
    if (!n)
        return YES;
    kbFocus = YES;
    hotRow = hotCol = -1;
    focusRow = MAX(0, MIN(n - 1, focusRow));
    if (a == LMActUp && focusRow > 0) focusRow--;
    else if (a == LMActDown && focusRow < n - 1) focusRow++;
    else if (a == LMActLeft) {
        if (focusCol > 0) focusCol--;
        else if ([delegate respondsToSelector:@selector(edgeLeft)]) {
            [delegate edgeLeft];
            return YES;
        }
    } else if (a == LMActRight && focusCol < (int)[[[rows objectAtIndex:focusRow] entries] count] - 1) focusCol++;
    else if (a == LMActSelect) {
        [self openFocused];
        return YES;
    }
    focusCol = MIN(focusCol, MAX(0, (int)[[[rows objectAtIndex:focusRow] entries] count] - 1));
    [self ensureVisible];
    [self showHot];
    return YES;
}

/* ---- what the controller asks ---- */

- (LMEntry *)focused
{
    if (focusRow < 0 || focusRow >= (int)[rows count])
        return nil;
    {
        NSArray *es = [[rows objectAtIndex:focusRow] entries];
        return focusCol >= 0 && focusCol < (int)[es count] ? [es objectAtIndex:focusCol] : nil;
    }
}

- (NSArray *)focusedRowEntries { return focusRow >= 0 && focusRow < (int)[rows count] ? [[rows objectAtIndex:focusRow] entries] : nil; }
- (NSArray *)allRows { return rows; }
- (int)focusedColumn { return focusCol; }
- (void)moveRow:(int)d { focusRow = MAX(0, MIN((int)[rows count] - 1, focusRow + d)); [self ensureVisible]; [self showHot]; }
- (void)moveCol:(int)d { focusCol = MAX(0, focusCol + d); [self ensureVisible]; [self showHot]; }

- (void)note:(NSString *)text
{
    double W = [self bounds].size.width, w = MIN(W - 200, LMTextWidth(text, 17, NO) + 48);
    BOOL empty = ![rows count];                    /* an empty page keeps its message; a full one shows it briefly */
    noteL.string = text;
    noteL.frame = empty ? CGRectMake((W - w) / 2, [self bounds].size.height - DK_BAR_H - 150, w, 32) : CGRectMake((W - w) / 2, 28, w, 32);
    noteL.hidden = NO;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideNote) object:nil];
    if (!empty)
        [self performSelector:@selector(hideNote) withObject:nil afterDelay:3.5];
}

- (void)hideNote { noteL.hidden = YES; }

@end
