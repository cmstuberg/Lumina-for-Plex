#import "LMDeskGrid.h"
#import "LMDeskStyle.h"
#import "LMDeskMenu.h"
#import "LMLibrary.h"
#import "LMArt.h"
#import "LMDraw.h"
#import "PKItem.h"

#define PAGE      60
#define GAP       28.0
#define TEXT_H    62.0
#define TABS_H    62.0
#define HDR_PAD   16.0          /* air between the top bar and the header */
#define TOOL_H    48.0
#define ROW_EXTRA 26.0
#define AZ_W      34.0
#define CORNER    4.0
#define MIN_ZOOM  104.0
#define MAX_ZOOM  230.0
#define DEF_ZOOM  146.0
#define ZOOM_W    96.0

enum { KNone = 0, KCard, KTab, KPill, KZoom, KLetter, KThumb, KBack };

static NSArray *tabNames(void) { return [NSArray arrayWithObjects:@"Recommended", @"Library", @"Categories", nil]; }

/* one pooled card: its layers and what it shows now */
@interface LMDeskSlot : NSObject {
@public
    CALayer     *group, *poster, *track, *fill, *badge;
    CATextLayer *l1, *l2, *l3;
    id           loader;
    int          index;
}
@end
@implementation LMDeskSlot
- (void)dealloc { [group release]; [poster release]; [track release]; [fill release]; [badge release]; [l1 release]; [l2 release]; [l3 release]; [loader release]; [super dealloc]; }
@end

/* puts a delivered picture on a pooled card, if the card still shows that item */
@interface LMDeskSlotLoader : NSObject {
@public
    CALayer  *layer;
    NSString *key;                    /* for the cut-picture cache */
    int       index, w, h;
}
- (void)got:(NSImage *)img;
@end
static NSMutableDictionary *gridCut;     /* key -> CGImage (as id): posters already cut, reused by every rebind */

@implementation LMDeskSlotLoader
- (void)got:(NSImage *)img
{
    CGImageRef cg;
    if (index < 0)
        return;
    cg = LMCardImage(img, w, h, CORNER);
    if (!cg)
        return;
    if (key) {
        if (!gridCut)
            gridCut = [[NSMutableDictionary alloc] init];
        if ([gridCut count] > 900)
            [gridCut removeAllObjects];
        [gridCut setObject:(id)cg forKey:key];
    }
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    layer.contents = (id)cg;
    [CATransaction commit];
    CGImageRelease(cg);
}
- (void)dealloc { [layer release]; [key release]; [super dealloc]; }
@end

/* muted tile colours for the Categories tab (Plex Web gives each genre its own) */
static CGColorRef tileColor(int i)
{
    static const double c[][3] = { {0.22,0.50,0.58}, {0.48,0.25,0.56}, {0.45,0.45,0.17}, {0.27,0.55,0.30}, {0.20,0.40,0.30},
                                   {0.55,0.22,0.27}, {0.40,0.25,0.45}, {0.28,0.30,0.52}, {0.60,0.34,0.15}, {0.50,0.48,0.32},
                                   {0.56,0.22,0.30}, {0.46,0.30,0.55}, {0.58,0.38,0.36}, {0.40,0.42,0.15}, {0.30,0.30,0.58} };
    return LMDeskColor(c[i % 15][0], c[i % 15][1], c[i % 15][2], 1);
}

@interface LMDeskGrid (Private)
- (void)reload;
- (void)push:(NSString *)title path:(NSString *)path query:(NSDictionary *)q server:(LMServer *)srv section:(LMEntry *)sec;
- (void)layoutAll;
- (void)rebind;
- (void)applyScroll;
- (void)showHot;
- (void)showHeader;
- (void)switchTab:(int)t;
- (void)openMenuFor:(int)c at:(NSPoint)p;
- (void)openIndex:(int)i;
- (void)hideNote;
- (void)gotLetters:(NSDictionary *)r;
- (void)ensureVisibleIndex:(int)i;
- (void)setZoomFromX:(double)x;
- (void)showMenuOptions:(NSArray *)opts at:(NSPoint)p;
- (void)gotGenres:(NSDictionary *)r;
- (void)menuChose:(NSNumber *)n;
- (void)applyZoom;
@end

@implementation LMDeskGrid

- (id)initWithFrame:(NSRect)f
{
    if ((self = [super initWithFrame:f])) {
        int i;
        stack = [[NSMutableArray alloc] init];
        items = [[NSMutableArray alloc] init];
        pagesAsked = [[NSMutableSet alloc] init];
        slots = [[NSMutableArray alloc] init];
        tabLayers = [[NSMutableArray alloc] init];
        pills = [[NSMutableArray alloc] init];
        azLabels = [[NSMutableArray alloc] init];
        letterStart = [[NSMutableDictionary alloc] init];
        cardW = [[NSUserDefaults standardUserDefaults] doubleForKey:@"LMDeskZoom"];
        if (cardW < MIN_ZOOM || cardW > MAX_ZOOM)
            cardW = DEF_ZOOM;
        hot = hotPill = hotTab = hotLetter = -1;
        zoomKeep = -1;
        total = -1;
        root = [[CALayer layer] retain];
        root.frame = CGRectMake(0, 0, f.size.width, f.size.height);
        root.backgroundColor = LMDeskPage();
        gridL = [CALayer layer];
        gridL.anchorPoint = CGPointMake(0, 0);
        [root addSublayer:gridL];
        tabBg = [CALayer layer];
        tabBg.anchorPoint = CGPointMake(0, 0);
        tabBg.backgroundColor = LMDeskPage();
        tabBg.zPosition = 3;
        [root addSublayer:tabBg];
        tabUnder = [CALayer layer];
        tabUnder.anchorPoint = CGPointMake(0, 0);
        tabUnder.backgroundColor = LMDeskGold();
        tabUnder.zPosition = 4;
        tabUnder.hidden = YES;
        [root addSublayer:tabUnder];
        titleL = LMDeskLabel(18, YES, 0.97);
        titleL.zPosition = 4;
        [root addSublayer:titleL];
        subL = LMDeskLabel(12, NO, 0.6);
        subL.zPosition = 4;
        [root addSublayer:subL];
        backL = [CALayer layer];                               /* a round "<" button */
        backL.anchorPoint = CGPointMake(0, 0);
        {
            CGImageRef bi = LMDeskArrowButton(32, NO, 0.16);
            backL.contents = (id)bi;
            if (bi) CGImageRelease(bi);
        }
        backL.zPosition = 4;
        backL.hidden = YES;
        [root addSublayer:backL];
        countL = LMDeskLabel(14, NO, 0.6);
        countL.zPosition = 4;
        [root addSublayer:countL];
        for (i = 0; i < 3; i++) {
            CATextLayer *p = LMPillText(14, NO, 0.95);          /* its line is centred in the pill, both ways */
            p.cornerRadius = 4;
            p.backgroundColor = LMGrey(1, 0.12);
            p.zPosition = 4;
            [root addSublayer:p];
            [pills addObject:p];
        }
        zoomTrack = [CALayer layer];
        zoomTrack.anchorPoint = CGPointMake(0, 0);
        zoomTrack.backgroundColor = LMGrey(1, 0.25);
        zoomTrack.zPosition = 4;
        [root addSublayer:zoomTrack];
        zoomKnob = [CALayer layer];
        zoomKnob.anchorPoint = CGPointMake(0, 0);
        zoomKnob.backgroundColor = LMGrey(0.95, 1);
        zoomKnob.cornerRadius = 7;
        zoomKnob.zPosition = 5;
        [root addSublayer:zoomKnob];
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
        azHi = [CALayer layer];
        azHi.anchorPoint = CGPointMake(0, 0);
        azHi.backgroundColor = LMGrey(1, 0.12);
        azHi.zPosition = 4;
        azHi.hidden = YES;
        [root addSublayer:azHi];
        hotDim = [[CALayer layer] retain];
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
            if (p) {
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
        menu = [[LMDeskMenu alloc] initWithFrame:f];
        [self setLayer:root];
        [self setWantsLayer:YES];
    }
    return self;
}

- (void)dealloc
{
    [hotDim release]; [hotRing release]; [hotPlay release]; [menu release];
    [root release]; [stack release]; [items release]; [pagesAsked release]; [slots release];
    [tabLayers release]; [pills release]; [azLabels release]; [letterStart release]; [menuOptions release]; [tracking release];
    [library release];
    [super dealloc];
}

- (void)setDelegate:(id)d { delegate = d; }
- (void)setLibrary:(LMLibrary *)lib { [library autorelease]; library = [lib retain]; }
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
    if ([stack count])
        [self layoutAll];
}

/* ---- the state (the HTPC grid's logic) ---- */

- (NSMutableDictionary *)state { return [stack lastObject]; }
- (BOOL)isLibrary { return [[self state] objectForKey:@"section"] != nil; }
- (int)tabIndex { return [[[self state] objectForKey:@"tab"] intValue]; }

- (void)push:(NSString *)title path:(NSString *)path query:(NSDictionary *)q server:(LMServer *)srv
{
    [self push:title path:path query:q server:srv section:nil];
}

- (void)push:(NSString *)title path:(NSString *)path query:(NSDictionary *)q server:(LMServer *)srv section:(LMEntry *)sec
{
    if ([self state])
        [[self state] setObject:[NSNumber numberWithInt:focus] forKey:@"focus"];
    [stack addObject:[NSMutableDictionary dictionaryWithObjectsAndKeys:title, @"title", path, @"path",
                      q ? [NSMutableDictionary dictionaryWithDictionary:q] : [NSMutableDictionary dictionary], @"query",
                      srv, @"server", [NSNumber numberWithInt:0], @"focus", [NSNumber numberWithInt:1], @"tab", nil]];
    if (sec) {
        [[self state] setObject:sec forKey:@"section"];
        [[self state] setObject:@"Title" forKey:@"sortName"];
    }
    focus = 0;
    scrollY = 0;
    [self reload];
}

- (NSDictionary *)libraryQueryFor:(LMEntry *)section
{
    NSString *type = [[section item] typeName];
    NSMutableDictionary *q = [NSMutableDictionary dictionaryWithObject:@"titleSort" forKey:@"sort"];
    if ([type isEqual:@"movie"])
        [q setObject:@"1" forKey:@"type"];
    else if ([type isEqual:@"show"])
        [q setObject:@"2" forKey:@"type"];
    return q;
}

- (void)showLibrary:(LMEntry *)section
{
    [stack removeAllObjects];
    [self push:[section title] path:[NSString stringWithFormat:@"/library/sections/%@/all", [[section item] string:@"key"]]
         query:[self libraryQueryFor:section] server:[section server] section:section];
}

- (void)showList:(NSString *)title path:(NSString *)path query:(NSDictionary *)q server:(LMServer *)srv
{
    [stack removeAllObjects];
    [self push:title path:path query:q server:srv];
}

- (void)switchTab:(int)t
{
    NSMutableDictionary *st = [self state];
    LMEntry *sec = [st objectForKey:@"section"];
    NSString *key = [[sec item] string:@"key"];
    if (!sec || t == [self tabIndex])
        return;
    if (t == 0) {
        if ([delegate respondsToSelector:@selector(gridRecommended:)])
            [delegate gridRecommended:sec];
        return;
    }
    [st setObject:[NSNumber numberWithInt:t] forKey:@"tab"];
    [st removeObjectForKey:@"filterName"];
    if (t == 1) {
        [st setObject:[NSString stringWithFormat:@"/library/sections/%@/all", key] forKey:@"path"];
        [st setObject:[NSMutableDictionary dictionaryWithDictionary:[self libraryQueryFor:sec]] forKey:@"query"];
        [st setObject:@"Title" forKey:@"sortName"];
    } else {
        [st setObject:[NSString stringWithFormat:@"/library/sections/%@/genre", key] forKey:@"path"];
        [st setObject:[NSMutableDictionary dictionary] forKey:@"query"];
        [st removeObjectForKey:@"sortName"];
    }
    [st setObject:[NSNumber numberWithInt:0] forKey:@"focus"];
    focus = 0;
    scrollY = 0;
    [self reload];
}

- (void)showLibrary:(LMEntry *)section tab:(int)t
{
    [self showLibrary:section];
    if (t == 2)
        [self switchTab:2];
}

- (LMEntry *)currentLibrary
{
    return [stack count] ? [[stack objectAtIndex:0] objectForKey:@"section"] : nil;
}

- (void)reload
{
    NSDictionary *st = [self state];
    int i;
    generation++;
    [items removeAllObjects];
    [pagesAsked removeAllObjects];
    [letterStart removeAllObjects];
    total = -1;
    for (i = 0; i < (int)[slots count]; i++) {
        LMDeskSlot *s = [slots objectAtIndex:i];
        s->index = -1;
        s->group.hidden = YES;
    }
    countL.string = @"Loading\u2026";
    [self layoutAll];
    [library loadPage:[st objectForKey:@"path"] query:[st objectForKey:@"query"] server:[st objectForKey:@"server"]
                start:0 count:PAGE tag:[NSNumber numberWithInt:generation] for:self selector:@selector(gotPage:)];
    [pagesAsked addObject:[NSNumber numberWithInt:0]];
    if ([self isLibrary] && [self tabIndex] == 1) {        /* the A-Z rail's jump points */
        LMEntry *sec = [st objectForKey:@"section"];
        NSMutableDictionary *q = [NSMutableDictionary dictionaryWithDictionary:[self libraryQueryFor:sec]];
        [q removeObjectForKey:@"sort"];
        [library loadPage:[NSString stringWithFormat:@"/library/sections/%@/firstCharacter", [[sec item] string:@"key"]]
                    query:q server:[st objectForKey:@"server"] start:0 count:100 tag:[NSNumber numberWithInt:generation]
                      for:self selector:@selector(gotLetters:)];
    }
}

- (void)gotLetters:(NSDictionary *)r
{
    NSEnumerator *e = [[r objectForKey:@"entries"] objectEnumerator];
    LMEntry *l;
    int start = 0;
    if ([[r objectForKey:@"tag"] intValue] != generation)
        return;
    [letterStart removeAllObjects];
    while ((l = [e nextObject])) {
        NSString *k = [[[l item] string:@"key"] uppercaseString];
        if ([k length]) {
            if (![letterStart objectForKey:k])
                [letterStart setObject:[NSNumber numberWithInt:start] forKey:k];
            start += (int)[[l item] integer:@"size"];
        }
    }
    [self layoutAll];
}

- (void)gotPage:(NSDictionary *)r
{
    int start = [[r objectForKey:@"start"] intValue], i;
    NSArray *en = [r objectForKey:@"entries"];
    if ([[r objectForKey:@"tag"] intValue] != generation)
        return;                               /* an older list's page */
    if (total < 0) {
        total = [[r objectForKey:@"total"] intValue];
        if (total < 0) {
            countL.string = @"Can't load this list";
            return;
        }
        for (i = 0; i < total; i++)
            [items addObject:[NSNull null]];
        focus = MIN([[[self state] objectForKey:@"focus"] intValue], MAX(0, total - 1));
    }
    for (i = 0; i < (int)[en count] && start + i < (int)[items count]; i++)
        [items replaceObjectAtIndex:start + i withObject:[en objectAtIndex:i]];
    [self layoutAll];
}

/* ---- the photo viewer's source ---- */

- (int)photoCount { return total; }

- (LMEntry *)photoAt:(int)i
{
    id e = i >= 0 && i < (int)[items count] ? [items objectAtIndex:i] : nil;
    if ([e isKindOfClass:[LMEntry class]])
        return e;
    if (i >= 0 && i < total) {
        NSNumber *p = [NSNumber numberWithInt:i / PAGE * PAGE];
        NSDictionary *st = [self state];
        if (![pagesAsked containsObject:p]) {
            [pagesAsked addObject:p];
            [library loadPage:[st objectForKey:@"path"] query:[st objectForKey:@"query"] server:[st objectForKey:@"server"]
                        start:[p intValue] count:PAGE tag:[NSNumber numberWithInt:generation] for:self selector:@selector(gotPage:)];
        }
    }
    return nil;
}

- (void)focusIndex:(int)i
{
    if (i >= 0 && i < total) {
        focus = i;
        kbFocus = YES;
        [self ensureVisibleIndex:i];
    }
}

/* ---- geometry ---- */

- (BOOL)tilesMode { return [self isLibrary] && [self tabIndex] == 2; }
- (BOOL)toolbar { return [self isLibrary] && [self tabIndex] == 1; }
- (BOOL)azShown
{
    NSDictionary *st = [self state];
    return [self toolbar] && [[st objectForKey:@"sortName"] isEqual:@"Title"] && ![st objectForKey:@"filterName"] && [letterStart count] > 0;
}
- (double)contentTop { return DK_BAR_H + TABS_H + ([self toolbar] ? TOOL_H : 0) + ([self isLibrary] ? 0 : 22); }
- (double)viewportH { return [self bounds].size.height - [self contentTop]; }
- (double)tileW { return 260.0; }
- (double)itemW { return [self tilesMode] ? [self tileW] : cardW; }
- (double)itemH { return [self tilesMode] ? 146.0 : cardW * 1.5; }
- (double)rowH { return [self itemH] + ([self tilesMode] ? 0 : TEXT_H) + ROW_EXTRA; }
- (double)rightMargin { return ([self azShown] ? AZ_W : 0) + 26; }
- (int)columns
{
    return MAX(1, (int)floor(([self bounds].size.width - DK_LEFT - [self rightMargin] + GAP) / ([self itemW] + GAP)));
}
- (double)totalH
{
    int c = [self columns];
    return total > 0 ? ceil((double)total / c) * [self rowH] + 24 : 0;
}
- (double)maxScroll { return MAX(0, [self totalH] - [self viewportH]); }

/* ---- laying out ---- */

- (LMDeskSlot *)makeSlot
{
    LMDeskSlot *s = [[[LMDeskSlot alloc] init] autorelease];
    s->group = [[CALayer layer] retain];
    s->group.anchorPoint = CGPointMake(0, 0);
    s->poster = [[CALayer layer] retain];
    s->poster.anchorPoint = CGPointMake(0, 0);
    s->track = [[CALayer layer] retain];
    s->track.anchorPoint = CGPointMake(0, 0);
    s->track.backgroundColor = LMGrey(0, 0.55);
    s->fill = [[CALayer layer] retain];
    s->fill.anchorPoint = CGPointMake(0, 0);
    s->fill.backgroundColor = LMDeskGold();
    s->badge = [[CALayer layer] retain];
    s->badge.anchorPoint = CGPointMake(1, 1);
    s->l1 = [LMDeskLabel(14, NO, 0.95) retain];
    s->l2 = [LMDeskLabel(13, NO, 0.6) retain];
    s->l3 = [LMDeskLabel(13, NO, 0.6) retain];
    [s->group addSublayer:s->poster];
    [s->group addSublayer:s->track];
    [s->group addSublayer:s->fill];
    [s->group addSublayer:s->badge];
    [s->group addSublayer:s->l1];
    [s->group addSublayer:s->l2];
    [s->group addSublayer:s->l3];
    s->index = -1;
    [gridL addSublayer:s->group];
    return s;
}

- (void)layoutAll
{
    double W = [self bounds].size.width, H = [self bounds].size.height, vp = [self viewportH], rowH = [self rowH];
    int c = [self columns], need, i;
    cols = c;
    scrollY = MAX(0, MIN([self maxScroll], scrollY));
    need = ((int)ceil(vp / rowH) + 2) * c;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    while ((int)[slots count] < need)
        [slots addObject:[self makeSlot]];
    while ((int)[slots count] > need) {                 /* a taller window than before: fewer cards */
        LMDeskSlot *s = [slots lastObject];
        [s->group removeFromSuperlayer];
        [slots removeLastObject];
    }
    tabBg.frame = CGRectMake(0, H - [self contentTop], W, [self contentTop] - DK_BAR_H);
    tabBg.hidden = NO;
    [self showHeader];
    [CATransaction commit];
    for (i = 0; i < (int)[slots count]; i++)
        ((LMDeskSlot *)[slots objectAtIndex:i])->index = -2;     /* sizes may have changed: rebind everything */
    [self rebind];
    [self applyScroll];
}

- (void)showHeader
{
    double W = [self bounds].size.width, H = [self bounds].size.height;
    NSDictionary *st = [self state];
    BOOL lib = [self isLibrary], tb = [self toolbar];
    int i, t = [self tabIndex];
    CALayer *l;
    while ((l = [tabLayers lastObject])) {
        [l removeFromSuperlayer];
        [tabLayers removeLastObject];
    }
    tabUnder.hidden = YES;
    backL.hidden = [stack count] < 2;
    titleL.string = [st objectForKey:@"title"];
    titleL.frame = CGRectMake(DK_LEFT + ([stack count] > 1 ? 44 : 0), H - DK_BAR_H - (lib ? HDR_PAD + 24 : 36), 420, 24);
    backL.frame = CGRectMake(DK_LEFT - 2, H - DK_BAR_H - 40, 32, 32);
    subL.hidden = !lib;
    subL.string = [[st objectForKey:@"server"] respondsToSelector:@selector(name)] ? [[st objectForKey:@"server"] name] : @"";
    subL.frame = CGRectMake(DK_LEFT, H - DK_BAR_H - HDR_PAD - 42, 300, 16);
    if (lib) {
        double total_w = 0, x;
        NSArray *names = tabNames();
        for (i = 0; i < (int)[names count]; i++)
            total_w += LMTextWidth([names objectAtIndex:i], 16, NO) + (i ? 44 : 0);
        x = (W - total_w) / 2;
        for (i = 0; i < (int)[names count]; i++) {
            NSString *s = [names objectAtIndex:i];
            double w = LMTextWidth(s, 16, i == t);
            CATextLayer *tl = LMDeskLabel(16, i == t, i == t || i == hotTab ? 1 : 0.62);
            tl.string = s;
            tl.frame = CGRectMake(x, H - DK_BAR_H - HDR_PAD - 32, w + 4, 22);
            tl.zPosition = 4;
            [root addSublayer:tl];
            [tabLayers addObject:tl];
            if (i == t) {
                tabUnder.frame = CGRectMake(x - 8, H - DK_BAR_H - TABS_H + 6, w + 16, 2);
                tabUnder.hidden = NO;
            }
            x += w + 44;
        }
    }
    /* the zoom slider at the right of the tabs row */
    zoomTrack.hidden = zoomKnob.hidden = [self tilesMode];
    zoomTrack.frame = CGRectMake(W - 26 - 40 - ZOOM_W - 12, H - DK_BAR_H - HDR_PAD - 26, ZOOM_W, 2);
    {
        double f = (cardW - MIN_ZOOM) / (MAX_ZOOM - MIN_ZOOM);
        zoomKnob.frame = CGRectMake(zoomTrack.frame.origin.x + f * (ZOOM_W - 14), H - DK_BAR_H - HDR_PAD - 32, 14, 14);
    }
    /* the toolbar: Sort, Filter, Collections and the count */
    for (i = 0; i < 3; i++)
        ((CALayer *)[pills objectAtIndex:i]).hidden = !tb;
    if (tb) {
        NSString *sort = [NSString stringWithFormat:@"By %@ \u25be", [st objectForKey:@"sortName"] ? [st objectForKey:@"sortName"] : @"Title"];
        NSString *fil = [NSString stringWithFormat:@"%@ \u25be", [st objectForKey:@"filterName"] ? [st objectForKey:@"filterName"] : @"Everything"];
        NSArray *txt = [NSArray arrayWithObjects:sort, fil, @"Collections", nil];
        double x = DK_LEFT, y = H - DK_BAR_H - TABS_H - 36;
        for (i = 0; i < 3; i++) {
            CATextLayer *p = [pills objectAtIndex:i];
            double w = LMTextWidth([txt objectAtIndex:i], 14, NO) + 30;
            p.string = [txt objectAtIndex:i];
            p.frame = CGRectMake(x, y, w, 30);
            p.backgroundColor = LMGrey(1, i == hotPill ? 0.22 : 0.12);
            x += w + 10;
        }
        countL.frame = CGRectMake(x + 6, y + 4, 600, 22);
    } else if (!lib) {
        countL.frame = CGRectMake(DK_LEFT, H - DK_BAR_H - TABS_H - 4, 600, 20);
    } else
        countL.frame = CGRectMake(DK_LEFT, H - DK_BAR_H - TABS_H - 32, 600, 22);
    {   /* what the count line says */
        NSString *noun = t == 2 && lib ? @"categor" : @"item";
        NSMutableArray *bits = [NSMutableArray array];
        if (total >= 0) {
            if (total)
                [bits addObject:[NSString stringWithFormat:@"%d %@%s", total, noun, t == 2 && lib ? (total == 1 ? "y" : "ies") : (total == 1 ? "" : "s")]];
            else
                [bits addObject:t == 2 && lib ? @"No categories in this library" : @"Nothing here"];
        } else
            [bits addObject:@"Loading\u2026"];
        countL.string = [bits componentsJoinedByString:@"  \u00b7  "];
        countL.hidden = !(tb || !lib);
    }
    /* the A-Z rail */
    {
        NSArray *letters = [@"# A B C D E F G H I J K L M N O P Q R S T U V W X Y Z" componentsSeparatedByString:@" "];
        BOOL az = [self azShown];
        double top = H - [self contentTop] - 8, bottom = 20, step = (top - bottom) / [letters count];
        while ((l = [azLabels lastObject])) {
            [l removeFromSuperlayer];
            [azLabels removeLastObject];
        }
        azHi.hidden = YES;
        if (az)
            for (i = 0; i < (int)[letters count]; i++) {
                CATextLayer *a = LMDeskLabel(11, NO, i == hotLetter ? 1 : 0.7);
                double y = top - (i + 1) * step;
                a.string = [letters objectAtIndex:i];
                a.alignmentMode = kCAAlignmentCenter;
                a.frame = CGRectMake(W - 12 - 24, y + (step - 14) / 2, 24, 14);
                a.zPosition = 4;
                [root addSublayer:a];
                [azLabels addObject:a];
                if (i == hotLetter) {
                    azHi.frame = CGRectMake(W - 12 - 26, y, 26, step);
                    azHi.hidden = NO;
                }
            }
    }
}

/* the pooled cards for the rows now on screen */
- (void)rebind
{
    double rowH = [self rowH], iw = [self itemW], ih = [self itemH];
    BOOL tiles = [self tilesMode];
    int c = cols, i, first;
    NSMutableSet *want = [NSMutableSet set];
    if (c < 1)
        return;
    firstRow = (int)floor(scrollY / rowH);
    first = firstRow * c;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    for (i = 0; i < (int)[slots count]; i++) {
        LMDeskSlot *s = [slots objectAtIndex:i];
        int idx = first + i;
        id en = idx < (int)[items count] ? [items objectAtIndex:idx] : nil;
        double gx = DK_LEFT + (i % c) * (iw + GAP), gy = -(i / c + 1) * rowH + ROW_EXTRA;     /* in gridL, whose top is the content top */
        if (!en) {
            s->group.hidden = YES;
            s->index = -1;
            continue;
        }
        s->group.frame = CGRectMake(gx, gy, iw, ih + (tiles ? 0 : TEXT_H));
        s->group.hidden = NO;
        if (en == [NSNull null]) {                      /* its page hasn't come yet */
            [want addObject:[NSNumber numberWithInt:idx / PAGE * PAGE]];
            s->poster.frame = CGRectMake(0, tiles ? 0 : TEXT_H, iw, ih);
            s->poster.contents = nil;
            s->poster.backgroundColor = LMGrey(0.2, 1);
            s->l1.hidden = s->l2.hidden = s->l3.hidden = s->badge.hidden = s->track.hidden = s->fill.hidden = YES;
            if (s->loader)
                ((LMDeskSlotLoader *)s->loader)->index = -1;
            s->index = -3;
            continue;
        }
        if (s->index != idx) {
            LMEntry *e = en;
            PKItem *it = [e item];
            NSString *t = [it typeName], *a = nil, *b = nil, *cc = nil;
            double prog = [e progress];
            BOOL provider = [[it dictionary] objectForKey:@"luminaProvider"] != nil;
            long long unwatched = !provider && ([t isEqual:@"show"] || [t isEqual:@"season"]) ? [it integer:@"leafCount"] - [it integer:@"viewedLeafCount"] : 0;
            BOOL watched = provider ? NO : ([t isEqual:@"movie"] || [t isEqual:@"episode"]) ? [it viewCount] > 0 && prog <= 0.01
                         : (([t isEqual:@"show"] || [t isEqual:@"season"]) && [it integer:@"leafCount"] > 0 && unwatched == 0);
            LMDeskSlotLoader *fresh = [[[LMDeskSlotLoader alloc] init] autorelease];
            if (s->loader)
                ((LMDeskSlotLoader *)s->loader)->index = -1;               /* the old one's late picture is dropped */
            s->index = idx;
            if (tiles) {                                  /* a genre tile: colour and a centred name */
                s->poster.frame = CGRectMake(0, 0, iw, ih);
                s->poster.contents = nil;
                s->poster.backgroundColor = tileColor(idx);
                s->l1.string = [e title];
                s->l1.fontSize = 20;
                s->l1.font = (CFTypeRef)[NSFont boldSystemFontOfSize:20];
                s->l1.alignmentMode = kCAAlignmentCenter;
                s->l1.foregroundColor = LMGrey(1, 1);
                s->l1.frame = CGRectMake(0, ih / 2 - 13, iw, 28);
                s->l1.hidden = NO;
                s->l2.hidden = s->l3.hidden = s->badge.hidden = s->track.hidden = s->fill.hidden = YES;
                s->loader = nil;
                continue;
            }
            s->l1.fontSize = 14;
            s->l1.font = (CFTypeRef)[NSFont systemFontOfSize:14];
            s->l1.alignmentMode = kCAAlignmentNatural;
            s->l1.foregroundColor = LMGrey(0.95, 1);
            s->poster.frame = CGRectMake(0, TEXT_H, iw, ih);
            s->poster.backgroundColor = NULL;
            {   /* pictures come in two fixed sizes (the layer scales them), so zooming re-fetches nothing */
                int aw = cardW <= 150 ? 146 : 230, ah = (int)(aw * 1.5);
                NSString *ck = [e posterPath] ? [NSString stringWithFormat:@"%@%@@%dx%d", [[[e server] client] baseURL], [e posterPath], aw, ah] : nil;
                CGImageRef have = ck ? (CGImageRef)[gridCut objectForKey:ck] : NULL;
                [s->loader release];
                s->loader = nil;
                if (have) {
                    s->poster.contents = (id)have;
                } else {
                    CGImageRef ph = LMPlaceholderImage([e title], aw, ah, CORNER, 1.0);
                    NSImage *img;
                    s->poster.contents = (id)ph;
                    if (ph) CGImageRelease(ph);
                    fresh->layer = [s->poster retain];
                    fresh->key = [ck copy];
                    fresh->index = idx;
                    fresh->w = aw;
                    fresh->h = ah;
                    s->loader = [fresh retain];
                    img = [[LMArt shared] image:[e posterPath] client:[[e server] client] width:aw height:ah for:fresh selector:@selector(got:)];
                    if (img)
                        [fresh got:img];
                }
            }
            a = [e title];
            if ([t isEqual:@"movie"]) {
                if ([it year] > 0) b = [NSString stringWithFormat:@"%d", [it year]];
            } else if ([t isEqual:@"show"]) {
                long long seasons = [it integer:@"childCount"];
                if (seasons > 0) b = [NSString stringWithFormat:@"%lld season%@", seasons, seasons == 1 ? @"" : @"s"];
                if (unwatched > 0 && [it integer:@"leafCount"] > 0) cc = [NSString stringWithFormat:@"%lld unwatched", unwatched];
            } else if ([t isEqual:@"episode"]) {
                b = [it title];
                if ([it parentIndex] > 0 && [it index] > 0) cc = [NSString stringWithFormat:@"S%d \u00b7 E%d", [it parentIndex], [it index]];
            } else if ([t isEqual:@"photo"]) {
                b = nil;
            } else
                b = [e subtitle];
            s->l1.string = a;
            s->l1.frame = CGRectMake(0, TEXT_H - 21, iw, 19);
            s->l1.hidden = ![a length];
            s->l2.string = b;
            s->l2.frame = CGRectMake(0, TEXT_H - 39, iw, 17);
            s->l2.hidden = ![b length];
            s->l3.string = cc;
            s->l3.frame = CGRectMake(0, TEXT_H - 57, iw, 17);
            s->l3.hidden = ![cc length];
            s->track.hidden = s->fill.hidden = prog <= 0.01;
            if (prog > 0.01) {
                s->track.frame = CGRectMake(0, TEXT_H, iw, 4);
                s->fill.frame = CGRectMake(0, TEXT_H, iw * MIN(1, prog), 4);
            }
            if (unwatched > 0 || watched) {
                static NSMutableDictionary *badges;
                NSString *bk = unwatched > 0 ? [NSString stringWithFormat:@"%lld", unwatched] : @"\u2713";
                CGImageRef bi = (CGImageRef)[badges objectForKey:bk];
                if (!bi) {
                    bi = LMBadgeImage(unwatched > 0 ? bk : nil, 26, 1.0);
                    if (!badges)
                        badges = [[NSMutableDictionary alloc] init];
                    [badges setObject:(id)bi forKey:bk];
                    CGImageRelease(bi);
                    bi = (CGImageRef)[badges objectForKey:bk];
                }
                s->badge.bounds = CGRectMake(0, 0, CGImageGetWidth(bi), CGImageGetHeight(bi));
                s->badge.position = CGPointMake(iw, TEXT_H + ih);
                s->badge.contents = (id)bi;
                s->badge.hidden = NO;
            } else
                s->badge.hidden = YES;
        }
    }
    [CATransaction commit];
    {
        NSEnumerator *e = [want objectEnumerator];
        NSNumber *p;
        NSDictionary *st = [self state];
        while ((p = [e nextObject]))
            if (![pagesAsked containsObject:p]) {
                [pagesAsked addObject:p];
                [library loadPage:[st objectForKey:@"path"] query:[st objectForKey:@"query"] server:[st objectForKey:@"server"]
                            start:[p intValue] count:PAGE tag:[NSNumber numberWithInt:generation] for:self selector:@selector(gotPage:)];
            }
    }
    [self showHot];
}

- (void)applyScroll
{
    double H = [self bounds].size.height, W = [self bounds].size.width, vp = [self viewportH], mx = [self maxScroll], rowH = [self rowH];
    int fr;
    scrollY = MAX(0, MIN(mx, scrollY));
    fr = (int)floor(scrollY / rowH);
    if (fr != firstRow) {
        [self rebind];
    }
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    /* gridL's origin is the content top; the first pooled row is `firstRow`, scrolled by the remainder */
    gridL.position = CGPointMake(0, H - [self contentTop] + (scrollY - firstRow * rowH));
    if (mx > 0) {
        double th = MAX(36, vp * vp / [self totalH]), travel = vp - th - 8;
        vTrack.frame = CGRectMake(W - 12, H - [self contentTop] - vp + 4, 8, vp - 8);
        vTrack.hidden = NO;
        thumb.frame = CGRectMake(W - 12, H - [self contentTop] - 4 - th - travel * scrollY / mx, 8, th);
        thumb.backgroundColor = LMGrey(1, thumbHot || dragging ? 0.62 : 0.36);
        thumb.hidden = NO;
    } else
        thumb.hidden = vTrack.hidden = YES;
    [CATransaction commit];
}

/* ---- hot card ---- */

- (void)showHot
{
    int idx = hot >= 0 ? hot : (kbFocus ? focus : -1);
    BOOL mouse = hot >= 0;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    [hotDim removeFromSuperlayer];
    [hotRing removeFromSuperlayer];
    [hotPlay removeFromSuperlayer];
    if (idx >= 0 && idx < total && ![self tilesMode]) {
        int s = idx - firstRow * cols;
        if (s >= 0 && s < (int)[slots count]) {
            LMDeskSlot *sl = [slots objectAtIndex:s];
            if (sl->index == idx && !sl->group.hidden) {
                double iw = [self itemW], ih = [self itemH];
                hotRing.frame = CGRectMake(0, TEXT_H, iw, ih);
                [sl->group addSublayer:hotRing];
                if (mouse) {
                    hotDim.frame = CGRectMake(0, TEXT_H, iw, ih);
                    hotPlay.position = CGPointMake((iw - 60) / 2, TEXT_H + (ih - 60) / 2);
                    [sl->group insertSublayer:hotDim below:hotRing];
                    [sl->group addSublayer:hotPlay];
                }
            }
        }
    } else if (idx >= 0 && idx < total) {                    /* a tile: just the ring */
        int s = idx - firstRow * cols;
        if (s >= 0 && s < (int)[slots count]) {
            LMDeskSlot *sl = [slots objectAtIndex:s];
            hotRing.frame = CGRectMake(0, 0, [self itemW], [self itemH]);
            [sl->group addSublayer:hotRing];
        }
    }
    [CATransaction commit];
}

- (void)ensureVisibleIndex:(int)i
{
    double rowH = [self rowH], top = (i / MAX(1, cols)) * rowH, bottom = top + rowH, vp = [self viewportH];
    if (top < scrollY)
        scrollY = top;
    else if (bottom > scrollY + vp)
        scrollY = bottom - vp;
    [self applyScroll];
}

/* ---- hit testing ---- */

/* what's under a point: a card (index), a tab, a pill, the zoom slider, a letter, the bar, the back button */
- (int)kindAt:(NSPoint)p index:(int *)index
{
    double W = [self bounds].size.width, H = [self bounds].size.height, yTop = H - p.y, top = [self contentTop], cy, rowH = [self rowH], iw = [self itemW];
    int i;
    *index = -1;
    if (yTop < DK_BAR_H)
        return KNone;
    if ([self isLibrary] && yTop < DK_BAR_H + TABS_H) {
        NSArray *names = tabNames();
        double total_w = 0, x;
        for (i = 0; i < (int)[names count]; i++)
            total_w += LMTextWidth([names objectAtIndex:i], 16, NO) + (i ? 44 : 0);
        x = (W - total_w) / 2;
        for (i = 0; i < (int)[names count]; i++) {
            double w = LMTextWidth([names objectAtIndex:i], 16, i == [self tabIndex]);
            if (p.x >= x - 14 && p.x <= x + w + 14) {
                *index = i;
                return KTab;
            }
            x += w + 44;
        }
    }
    if (yTop < DK_BAR_H + TABS_H) {
        if ([stack count] > 1 && p.x >= DK_LEFT - 8 && p.x <= DK_LEFT + 260 && yTop > DK_BAR_H + 6 && yTop < DK_BAR_H + 46) {
            return KBack;
        }
        if (![self tilesMode] && p.x >= zoomTrack.frame.origin.x - 12 && p.x <= zoomTrack.frame.origin.x + ZOOM_W + 12 && yTop > DK_BAR_H + 8)
            return KZoom;
        return KNone;
    }
    if ([self toolbar] && yTop < top) {
        for (i = 0; i < 3; i++) {
            CGRect r = ((CALayer *)[pills objectAtIndex:i]).frame;
            if (NSPointInRect(p, NSRectFromCGRect(CGRectInset(r, -2, -4)))) {
                *index = i;
                return KPill;
            }
        }
        return KNone;
    }
    if ([self azShown] && p.x >= W - 42 && p.x <= W - 10) {
        NSArray *letters = [@"# A B C D E F G H I J K L M N O P Q R S T U V W X Y Z" componentsSeparatedByString:@" "];
        double topY = [self contentTop] + 8, bottomY = H - 20, step = (bottomY - topY) / [letters count];
        int li = (int)floor((yTop - topY) / step);
        if (li >= 0 && li < (int)[letters count]) {
            *index = li;
            return KLetter;
        }
    }
    if (p.x >= W - 18 && [self maxScroll] > 0)
        return KThumb;
    cy = yTop - top + scrollY;
    if (cy >= 0 && total > 0) {
        int row = (int)floor(cy / rowH), col, idx;
        double local = cy - row * rowH, sx = p.x - DK_LEFT;
        if (sx >= 0 && local <= rowH - ROW_EXTRA) {
            col = (int)floor(sx / (iw + GAP));
            if (col < cols && sx - col * (iw + GAP) <= iw) {
                idx = row * cols + col;
                if (idx < total) {
                    *index = idx;
                    return KCard;
                }
            }
        }
    }
    return KNone;
}

- (void)mouseMoved:(NSEvent *)e
{
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    int idx, k = [self kindAt:p index:&idx], nh = k == KCard ? idx : -1, np = k == KPill ? idx : -1, nt = k == KTab ? idx : -1, nl = k == KLetter ? idx : -1;
    BOOL th = k == KThumb;
    if (k == KBack)
        LMDeskTip(self, @"Back", NSRectFromCGRect(backL.frame), 0);
    else if (k == KZoom)
        LMDeskTip(self, @"Poster size", NSMakeRect(p.x - 1, p.y - 6, 2, 2), 0);
    else
        LMDeskTip(self, nil, NSZeroRect, 0);
    if (nh != hot || np != hotPill || nt != hotTab || nl != hotLetter || th != thumbHot) {
        BOOL header = np != hotPill || nt != hotTab || nl != hotLetter;
        hot = nh;
        hotPill = np;
        hotTab = nt;
        hotLetter = nl;
        thumbHot = th;
        [self showHot];
        if (header) {
            [CATransaction begin];
            [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
            [self showHeader];
            [CATransaction commit];
        }
        [self applyScroll];
    }
}

- (void)mouseExited:(NSEvent *)e
{
    LMDeskTip(self, nil, NSZeroRect, 0);
    hot = hotPill = hotTab = hotLetter = -1;
    thumbHot = NO;
    [self showHot];
    [self showHeader];
    [self applyScroll];
}

- (void)setZoomFromX:(double)x
{
    double f = (x - zoomTrack.frame.origin.x - 7) / (ZOOM_W - 14), old = cardW;
    f = MAX(0, MIN(1, f));
    cardW = floor(MIN_ZOOM + f * (MAX_ZOOM - MIN_ZOOM));
    if (cardW != old) {
        double fr = (cardW - MIN_ZOOM) / (MAX_ZOOM - MIN_ZOOM);
        if (zoomKeep < 0)
            zoomKeep = firstRow * cols;              /* the first card in view stays in view */
        [CATransaction begin];
        [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
        zoomKnob.frame = CGRectMake(zoomTrack.frame.origin.x + fr * (ZOOM_W - 14), zoomKnob.frame.origin.y, 14, 14);
        [CATransaction commit];
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(applyZoom) object:nil];
        [self performSelector:@selector(applyZoom) withObject:nil afterDelay:0.12];      /* once the slider has settled */
    }
}

- (void)applyZoom
{
    int keep = zoomKeep;
    zoomKeep = -1;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(applyZoom) object:nil];
    [[NSUserDefaults standardUserDefaults] setDouble:cardW forKey:@"LMDeskZoom"];
    cols = [self columns];
    if (keep >= 0)
        scrollY = (keep / MAX(1, cols)) * [self rowH];
    [self layoutAll];
}

- (void)mouseDown:(NSEvent *)e
{
    LMDeskTip(self, nil, NSZeroRect, 0);
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    int idx, k = [self kindAt:p index:&idx];
    downKind = k;
    downIndex = idx;
    kbFocus = NO;
    if (k == KZoom) {
        draggingZoom = YES;
        [self setZoomFromX:p.x];
    } else if (k == KThumb) {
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
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    if (draggingZoom) {
        [self setZoomFromX:p.x];
    } else if (dragging) {
        double H = [self bounds].size.height, vp = [self viewportH], th = thumb.frame.size.height, travel = vp - th - 8;
        double top = H - [self contentTop] - 4 - th, y = p.y - dragOffset;
        if (travel > 0)
            scrollY = (top - y) / travel * [self maxScroll];
        [self applyScroll];
    }
}

- (void)mouseUp:(NSEvent *)e
{
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    int idx, k = [self kindAt:p index:&idx];
    if (draggingZoom || dragging) {
        if (draggingZoom && zoomKeep >= 0)
            [self applyZoom];
        draggingZoom = dragging = NO;
        [self applyScroll];
        return;
    }
    if (k != downKind || idx != downIndex)
        return;
    if (k == KTab)
        [self switchTab:idx];
    else if (k == KBack)
        [self performAction:LMActBack];
    else if (k == KPill) {
        if (idx == 2) {
            LMEntry *sec = [[self state] objectForKey:@"section"];
            [self push:[NSString stringWithFormat:@"%@: Collections", [sec title]]
                  path:[NSString stringWithFormat:@"/library/sections/%@/collections", [[sec item] string:@"key"]]
                 query:nil server:[[self state] objectForKey:@"server"]];
        } else {
            CGRect r = ((CALayer *)[pills objectAtIndex:idx]).frame;
            [self openMenuFor:idx at:NSMakePoint(r.origin.x, [self bounds].size.height - (r.origin.y - 4))];
        }
    } else if (k == KLetter) {
        NSArray *letters = [@"# A B C D E F G H I J K L M N O P Q R S T U V W X Y Z" componentsSeparatedByString:@" "];
        int li, start = -1;
        for (li = idx; li < (int)[letters count] && start < 0; li++) {      /* this letter, or the next one the library has */
            NSNumber *n = [letterStart objectForKey:[letters objectAtIndex:li]];
            if (n) start = [n intValue];
        }
        if (start >= 0) {
            scrollY = (start / MAX(1, cols)) * [self rowH];
            [self applyScroll];
        }
    } else if (k == KCard) {
        focus = idx;
        [self openIndex:idx];
    }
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

/* ---- menus ---- */

- (NSDictionary *)opt:(NSString *)title key:(NSString *)key value:(NSString *)v name:(NSString *)name
{
    return [NSDictionary dictionaryWithObjectsAndKeys:title, @"title", key, @"key", v ? (id)v : (id)[NSNull null], @"value",
            name ? (id)name : (id)[NSNull null], @"name", nil];
}

- (void)showMenuOptions:(NSArray *)opts at:(NSPoint)p
{
    NSMutableArray *titles = [NSMutableArray array];
    int i;
    [menuOptions autorelease];
    menuOptions = [opts retain];
    for (i = 0; i < (int)[opts count] && i < 24; i++)
        [titles addObject:[[opts objectAtIndex:i] objectForKey:@"title"]];
    [menu showTitles:titles at:p in:self target:self selector:@selector(menuChose:)];
}

- (void)openMenuFor:(int)c at:(NSPoint)p
{
    LMEntry *sec = [[self state] objectForKey:@"section"];
    BOOL movies = [[[sec item] typeName] isEqual:@"movie"];
    NSMutableArray *o = [NSMutableArray array];
    if (c == 0) {
        [o addObject:[self opt:@"Title" key:@"sort" value:@"titleSort" name:@"Title"]];
        [o addObject:[self opt:@"Year (newest)" key:@"sort" value:@"year:desc" name:@"Year"]];
        [o addObject:[self opt:@"Date Added" key:@"sort" value:@"addedAt:desc" name:@"Date Added"]];
        [o addObject:[self opt:@"Rating" key:@"sort" value:@"audienceRating:desc" name:@"Rating"]];
        [o addObject:[self opt:@"Last Watched" key:@"sort" value:@"lastViewedAt:desc" name:@"Last Watched"]];
    } else {
        [o addObject:[self opt:@"Everything" key:@"filter" value:nil name:nil]];
        [o addObject:[self opt:@"Unwatched" key:@"unwatched" value:@"1" name:@"Unwatched"]];
        if (movies) {
            [o addObject:[self opt:@"In Progress" key:@"inProgress" value:@"1" name:@"In Progress"]];
            [o addObject:[self opt:@"4K" key:@"resolution" value:@"4k" name:@"4K"]];
            [o addObject:[self opt:@"1080p" key:@"resolution" value:@"1080" name:@"1080p"]];
            [o addObject:[self opt:@"720p" key:@"resolution" value:@"720" name:@"720p"]];
            [o addObject:[self opt:@"SD" key:@"resolution" value:@"sd" name:@"SD"]];
        }
        [o addObject:[self opt:@"Genre\u2026" key:@"genres" value:nil name:nil]];
    }
    menuForGenres = NO;
    [self showMenuOptions:o at:p];
}

- (void)gotGenres:(NSDictionary *)r
{
    NSMutableArray *o = [NSMutableArray array];
    NSEnumerator *e = [[r objectForKey:@"entries"] objectEnumerator];
    LMEntry *g;
    while ((g = [e nextObject]) && [o count] < 24)
        [o addObject:[self opt:[[g item] title] key:@"genre" value:[[g item] string:@"key"] name:[[g item] title]]];
    if ([o count]) {
        CGRect pr = ((CALayer *)[pills objectAtIndex:1]).frame;
        menuForGenres = YES;
        [self showMenuOptions:o at:NSMakePoint(pr.origin.x, [self bounds].size.height - (pr.origin.y - 4))];
    }
}

- (void)menuChose:(NSNumber *)n
{
    NSDictionary *o = [menuOptions objectAtIndex:[n intValue]];
    NSMutableDictionary *st = [self state], *q = [st objectForKey:@"query"];
    NSString *key = [o objectForKey:@"key"];
    id v = [o objectForKey:@"value"];
    if ([key isEqual:@"genres"]) {
        LMEntry *sec = [st objectForKey:@"section"];
        [library loadPage:[NSString stringWithFormat:@"/library/sections/%@/genre", [[sec item] string:@"key"]]
                    query:nil server:[st objectForKey:@"server"] start:0 count:200 tag:nil for:self selector:@selector(gotGenres:)];
        return;
    }
    if ([key isEqual:@"sort"]) {
        [q setObject:v forKey:@"sort"];
        [st setObject:[o objectForKey:@"name"] forKey:@"sortName"];
    } else {
        [q removeObjectForKey:@"unwatched"];      /* one filter at a time */
        [q removeObjectForKey:@"inProgress"];
        [q removeObjectForKey:@"resolution"];
        [q removeObjectForKey:@"genre"];
        [st removeObjectForKey:@"filterName"];
        if (v != [NSNull null]) {
            [q setObject:v forKey:key];
            [st setObject:[o objectForKey:@"name"] forKey:@"filterName"];
        }
    }
    [st setObject:[NSNumber numberWithInt:0] forKey:@"focus"];
    focus = 0;
    scrollY = 0;
    [self reload];
}

/* ---- opening things ---- */

- (void)openIndex:(int)i
{
    id f = i >= 0 && i < (int)[items count] ? [items objectAtIndex:i] : nil;
    NSDictionary *st = [self state];
    BOOL lib = [self isLibrary];
    if (![f isKindOfClass:[LMEntry class]])
        return;
    if (lib && [self tabIndex] == 2) {              /* a genre: that genre's titles */
        LMEntry *sec = [st objectForKey:@"section"];
        NSMutableDictionary *q = [NSMutableDictionary dictionaryWithDictionary:[self libraryQueryFor:sec]];
        [q setObject:[[f item] string:@"key"] forKey:@"genre"];
        [self push:[f title] path:[NSString stringWithFormat:@"/library/sections/%@/all", [[sec item] string:@"key"]]
             query:q server:[(LMEntry *)f server]];
        return;
    }
    if ([[[f item] typeName] isEqual:@"collection"] || [[[f item] typeName] isEqual:@"playlist"]) {
        NSString *path = [[f item] key];
        if (path)
            [self push:[f title] path:path query:nil server:[(LMEntry *)f server]];
    } else if ([[[f item] typeName] isEqual:@"photo"] && [delegate respondsToSelector:@selector(gridPhotos:index:)])
        [delegate gridPhotos:self index:i];
    else if ([delegate respondsToSelector:@selector(gridOpen:)])
        [delegate gridOpen:f];
}

/* ---- keys ---- */

- (BOOL)performAction:(LMAction)a
{
    if ([menu isOpen])
        return [menu performAction:a];
    if (a == LMActBack) {
        if ([stack count] > 1) {
            [stack removeLastObject];
            focus = [[[self state] objectForKey:@"focus"] intValue];
            scrollY = MAX(0, (focus / MAX(1, cols)) * [self rowH] - [self viewportH] / 3);
            [self reload];
        } else if ([delegate respondsToSelector:@selector(gridBack)])
            [delegate gridBack];
        return YES;
    }
    if (total <= 0)
        return a == LMActMenu;
    kbFocus = YES;
    hot = -1;
    focus = MAX(0, MIN(total - 1, focus));
    switch (a) {
    case LMActLeft:
        if (focus % cols == 0)
            return NO;                          /* the edge: the panel */
        focus--;
        break;
    case LMActRight: if (focus % cols < cols - 1 && focus < total - 1) focus++; break;
    case LMActDown: focus = MIN(total - 1, focus + cols); break;
    case LMActUp: if (focus >= cols) focus -= cols; break;
    case LMActSelect:
        [self openIndex:focus];
        return YES;
    default:
        return NO;
    }
    [self ensureVisibleIndex:focus];
    [self showHot];
    return YES;
}

- (void)keyDown:(NSEvent *)e
{
    LMAction a = LMActionForKey(e);
    if (![self performAction:a] && a == LMActLeft && [delegate respondsToSelector:@selector(edgeLeft)])
        [delegate edgeLeft];
}

- (void)note:(NSString *)text
{
    double W = [self bounds].size.width, w = MIN(W - 200, LMTextWidth(text, 17, NO) + 48);
    noteL.string = text;
    noteL.frame = CGRectMake((W - w) / 2, 28, w, 32);
    noteL.hidden = NO;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideNote) object:nil];
    [self performSelector:@selector(hideNote) withObject:nil afterDelay:3.5];
}

- (void)hideNote { noteL.hidden = YES; }

@end
