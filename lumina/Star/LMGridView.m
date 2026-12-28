#import "LMGridView.h"
#import "LMLibrary.h"
#import "LMArt.h"
#import "LMDraw.h"

/* 1080-high points, times k */
#define LEFT       150.0          /* right of the rail */
#define RIGHT      80.0
#define POSTER_H   290.0          /* 2:3 */
#define GAP_X      30.0
#define CAPTION_H  64.0           /* title and year under a poster */
#define GAP_Y      34.0
#define GRID_TOP   252.0          /* the first row's top, below the header */
#define FOCUS_Y    0.40           /* the focused row's top stays about here once scrolling */
#define PAGE       60
#define CORNER     4.0
#define FOCUS_SCALE 1.06
#define MENU_MAX   14

static NSArray *tabNames(void) { return [NSArray arrayWithObjects:@"Recommended", @"Library", @"Categories", nil]; }

/* puts a delivered picture on a pooled card, if the card still shows that item */
@interface LMGridLoader : NSObject {
@public
    CALayer *layer;
    int      index;           /* which item the card shows now (-1: none) */
    int      w, h;
    double   radius;
}
- (void)got:(NSImage *)img;
@end

@implementation LMGridLoader
- (void)got:(NSImage *)img
{
    CGImageRef cg;
    if (index < 0)
        return;
    cg = LMCardImage(img, w, h, radius);
    if (!cg)
        return;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    layer.contents = (id)cg;
    [CATransaction commit];
    CGImageRelease(cg);
}
- (void)dealloc { [layer release]; [super dealloc]; }
@end

@interface LMGridView (Private)
- (void)layout;
- (void)reload;
- (void)push:(NSString *)title path:(NSString *)path query:(NSDictionary *)q server:(LMServer *)srv section:(LMEntry *)sec;
- (void)showFocus:(BOOL)animate;
- (void)place;
- (void)openMenuFor:(int)c;
- (void)closeMenu;
- (void)loadBackdrop;
- (void)hideNote;
- (void)gotHero:(NSImage *)img;
- (void)moveMenu:(int)d;
- (void)tickClock;
- (void)layoutHeader;
- (void)switchTab:(int)t;
@end

@implementation LMGridView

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
        CGRect b = CGRectMake(0, 0, f.size.width, f.size.height);
        NSArray *names = tabNames();
        CGImageRef slate;
        int i;
        k = f.size.height / 1080.0;
        gridTop = GRID_TOP * k;
        root = [[CALayer layer] retain];
        root.frame = b;
        slate = LMSlateImage((int)f.size.width, (int)f.size.height);
        root.contents = (id)slate;
        CGImageRelease(slate);
        root.masksToBounds = YES;
        backA = [CALayer layer];
        backB = [CALayer layer];
        backA.frame = b;
        backB.frame = b;
        backA.opacity = 0;
        backB.opacity = 0;
        [root addSublayer:backA];
        [root addSublayer:backB];
        gridLayer = [CALayer layer];
        gridLayer.anchorPoint = CGPointMake(0, 0);
        gridLayer.frame = b;
        [root addSublayer:gridLayer];
        headerBar = [CALayer layer];              /* the header stays readable over posters scrolling under it */
        headerBar.anchorPoint = CGPointMake(0, 0);
        headerBar.frame = CGRectMake(0, f.size.height - (GRID_TOP - 22) * k, f.size.width, (GRID_TOP - 22) * k);
        headerBar.backgroundColor = (CGColorRef)[(id)CGColorCreateGenericRGB(0.17, 0.175, 0.205, 0.96) autorelease];
        [root addSublayer:headerBar];
        /* tabs across the top, the active one underlined (Plex HTPC) */
        tabs = [[NSMutableArray alloc] init];
        {
            double x = LEFT * k;
            for (i = 0; i < (int)[names count]; i++) {
                CATextLayer *t = LMPillText(28 * k, NO, 0.7);
                NSString *n = [names objectAtIndex:i];
                double w = (LMTextWidth(n, 28, NO) + 30) * k;
                t.string = n;
                t.alignmentMode = kCAAlignmentCenter;
                t.frame = CGRectMake(x, f.size.height - 92 * k, w, 38 * k);
                [root addSublayer:t];
                [tabs addObject:t];
                x += w + 30 * k;
            }
        }
        underline = [CALayer layer];
        underline.anchorPoint = CGPointMake(0, 0);
        underline.backgroundColor = LMAccent();
        [root addSublayer:underline];
        titleLayer = [self text:44 * k bold:YES white:1];
        titleLayer.frame = CGRectMake(LEFT * k, f.size.height - 170 * k, f.size.width * 0.5, 56 * k);
        countLayer = [self text:24 * k bold:NO white:0.62];
        countLayer.frame = CGRectMake(LEFT * k, f.size.height - 206 * k, f.size.width * 0.5, 32 * k);
        [root addSublayer:titleLayer];
        [root addSublayer:countLayer];
        pills = [[NSMutableArray alloc] init];
        {
            NSArray *pn = [NSArray arrayWithObjects:@"Sort", @"Filter", @"Collections", nil];
            double x = f.size.width - RIGHT * k;
            for (i = (int)[pn count] - 1; i >= 0; i--) {
                CATextLayer *p = LMPillText(24 * k, NO, 0.95);
                double w = (LMTextWidth([pn objectAtIndex:i], 24, NO) + 56) * k;
                x -= w;
                p.string = [pn objectAtIndex:i];
                p.alignmentMode = kCAAlignmentCenter;
                p.frame = CGRectMake(x, f.size.height - 170 * k, w, 44 * k);
                p.cornerRadius = 22 * k;           /* a rounded colour, no picture: allowed */
                p.backgroundColor = LMGrey(1, 0.12);
                [root addSublayer:p];
                [pills insertObject:p atIndex:0];
                x -= 16 * k;
            }
        }
        clockLayer = [self text:28 * k bold:NO white:0.9];
        clockLayer.alignmentMode = kCAAlignmentRight;
        clockLayer.frame = CGRectMake(f.size.width - 360 * k, f.size.height - 92 * k, 280 * k, 38 * k);
        [root addSublayer:clockLayer];
        noteLayer = [self text:26 * k bold:NO white:0.9];
        noteLayer.frame = CGRectMake(LEFT * k, 26 * k, f.size.width - 2 * LEFT * k, 40 * k);
        noteLayer.opacity = 0;
        [root addSublayer:noteLayer];
        /* one menu, made once, shown and hidden */
        menuPanel = [CALayer layer];
        menuPanel.anchorPoint = CGPointMake(1, 1);
        menuPanel.backgroundColor = (CGColorRef)[(id)CGColorCreateGenericRGB(0.12, 0.125, 0.15, 0.98) autorelease];
        menuPanel.cornerRadius = 10 * k;
        menuPanel.hidden = YES;
        menuHighlight = [CALayer layer];
        menuHighlight.anchorPoint = CGPointMake(0, 0);
        menuHighlight.backgroundColor = LMGrey(1, 1);
        menuHighlight.cornerRadius = 6 * k;
        [menuPanel addSublayer:menuHighlight];
        menuItems = [[NSMutableArray alloc] init];
        for (i = 0; i < MENU_MAX; i++) {
            CATextLayer *t = [self text:26 * k bold:NO white:1];
            [menuPanel addSublayer:t];
            [menuItems addObject:t];
        }
        [root addSublayer:menuPanel];
        pool = [[NSMutableArray alloc] init];
        captions = [[NSMutableArray alloc] init];
        poolLoaders = [[NSMutableArray alloc] init];
        stack = [[NSMutableArray alloc] init];
        items = [[NSMutableArray alloc] init];
        pagesAsked = [[NSMutableSet alloc] init];
        [self layout];
        [self setLayer:root];
        [self setWantsLayer:YES];
        [self tickClock];
    }
    return self;
}

- (void)dealloc
{
    [root release]; [tabs release]; [pills release]; [pool release]; [captions release]; [poolLoaders release];
    [menuItems release]; [stack release]; [items release]; [pagesAsked release]; [menuOptions release];
    [library release]; [backdropFor release];
    [super dealloc];
}

- (void)setDelegate:(id)d { delegate = d; }
- (void)setLibrary:(LMLibrary *)lib { [library autorelease]; library = [lib retain]; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)isOpaque { return YES; }

- (void)tickClock
{
    NSCalendarDate *d = [NSCalendarDate calendarDate];
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    clockLayer.string = LMClockString();
    [CATransaction commit];
    [self performSelector:@selector(tickClock) withObject:nil afterDelay:60 - [d secondOfMinute] + 0.2];
}

/* columns and the card pool (enough cards for the screen plus two rows each way) */
- (void)layout
{
    double W = [self bounds].size.width, H = [self bounds].size.height;
    int rowsShown, n, i;
    cardH = POSTER_H * k;
    cardW = cardH * 2 / 3;
    stepX = cardW + GAP_X * k;
    stepY = cardH + (CAPTION_H + GAP_Y) * k;
    cols = MAX(1, (int)((W - (LEFT + RIGHT) * k + GAP_X * k) / stepX));
    gridLeft = LEFT * k;
    rowsShown = (int)(H / stepY) + 5;
    n = rowsShown * cols;
    for (i = (int)[pool count]; i < n; i++) {
        CALayer *c = [CALayer layer];
        CATextLayer *cap = [self text:22 * k bold:NO white:0.92];
        LMGridLoader *ld = [[[LMGridLoader alloc] init] autorelease];
        c.bounds = CGRectMake(0, 0, cardW, cardH);
        c.hidden = YES;
        cap.anchorPoint = CGPointMake(0, 1);
        cap.bounds = CGRectMake(0, 0, cardW, (CAPTION_H - 6) * k);
        cap.wrapped = NO;            /* one line for the title (cut short), one for the year */
        cap.hidden = YES;
        [gridLayer addSublayer:c];
        [gridLayer addSublayer:cap];
        ld->layer = [c retain];
        ld->index = -1;
        [pool addObject:c];
        [captions addObject:cap];
        [poolLoaders addObject:ld];
    }
}

/* ---- what's shown ---- */

- (NSMutableDictionary *)state { return [stack lastObject]; }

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
    area = LMGridArea;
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

/* the tabs: Recommended is the library's home (the app shows it); Library and Categories
   swap what this page lists (no new Back step) */
- (void)switchTab:(int)t
{
    NSMutableDictionary *st = [self state];
    LMEntry *sec = [st objectForKey:@"section"];
    NSString *key = [[sec item] string:@"key"];
    if (!sec || t == [[st objectForKey:@"tab"] intValue])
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
    [self reload];
}

/* open on a given tab (from the Recommended page's tabs) */
- (void)showLibrary:(LMEntry *)section tab:(int)t
{
    [self showLibrary:section];
    if (t == 2)
        [self switchTab:2];
}

- (void)layoutHeader
{
    NSDictionary *st = [self state];
    BOOL lib = [st objectForKey:@"section"] != nil;
    int t = [[st objectForKey:@"tab"] intValue], i;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    for (i = 0; i < (int)[tabs count]; i++) {
        CATextLayer *tl = [tabs objectAtIndex:i];
        BOOL on = area == LMTabArea && i == tab;
        tl.hidden = !lib;
        tl.foregroundColor = i == t ? LMGrey(1, 1) : LMGrey(0.7, 1);
        tl.backgroundColor = on ? LMGrey(1, 0.16) : NULL;
        tl.cornerRadius = 6 * k;
        if (i == t) {
            CGRect fr = tl.frame;
            underline.frame = CGRectMake(fr.origin.x + 8 * k, fr.origin.y - 8 * k, fr.size.width - 16 * k, 4 * k);
        }
    }
    underline.hidden = !lib;
    for (i = 0; i < (int)[pills count]; i++) {
        CATextLayer *p = [pills objectAtIndex:i];
        BOOL on = area == LMPillArea && i == pill;
        p.hidden = !lib || t != 1;
        p.backgroundColor = on ? LMGrey(1, 1) : LMGrey(1, 0.12);
        p.foregroundColor = on ? LMGrey(0.08, 1) : LMGrey(1, 0.95);
    }
    [CATransaction commit];
}

- (void)reload
{
    NSDictionary *st = [self state];
    int i;
    generation++;
    [items removeAllObjects];
    [pagesAsked removeAllObjects];
    total = -1;
    for (i = 0; i < (int)[poolLoaders count]; i++) {
        LMGridLoader *ld = [poolLoaders objectAtIndex:i];
        ld->index = -1;
        ((CALayer *)[pool objectAtIndex:i]).hidden = YES;
        ((CALayer *)[captions objectAtIndex:i]).hidden = YES;
    }
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    titleLayer.string = [st objectForKey:@"title"];
    countLayer.string = @"Loading…";
    [CATransaction commit];
    [self layoutHeader];
    [library loadPage:[st objectForKey:@"path"] query:[st objectForKey:@"query"] server:[st objectForKey:@"server"]
                start:0 count:PAGE tag:[NSNumber numberWithInt:generation] for:self selector:@selector(gotPage:)];
    [pagesAsked addObject:[NSNumber numberWithInt:0]];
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
            countLayer.string = @"Can't load this list";
            return;
        }
        for (i = 0; i < total; i++)
            [items addObject:[NSNull null]];
        focus = MIN([[[self state] objectForKey:@"focus"] intValue], MAX(0, total - 1));
    }
    for (i = 0; i < (int)[en count] && start + i < (int)[items count]; i++)
        [items replaceObjectAtIndex:start + i withObject:[en objectAtIndex:i]];
    {
        NSDictionary *st = [self state];
        int t = [[st objectForKey:@"tab"] intValue];
        NSString *noun = t == 2 ? @"categor" : @"item";
        NSMutableArray *bits = [NSMutableArray arrayWithObject:total ? [NSString stringWithFormat:@"%d %@%s", total, noun,
                                                                                   t == 2 ? (total == 1 ? "y" : "ies") : (total == 1 ? "" : "s")]
                                                                       : (t == 2 && [st objectForKey:@"section"] ? @"No categories in this library" : @"Nothing here")];
        if ([st objectForKey:@"sortName"])
            [bits addObject:[NSString stringWithFormat:@"by %@", [st objectForKey:@"sortName"]]];
        if ([st objectForKey:@"filterName"])
            [bits addObject:[st objectForKey:@"filterName"]];
        [CATransaction begin];
        [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
        countLayer.string = [bits componentsJoinedByString:@"  ·  "];
        [CATransaction commit];
    }
    if (!total && area == LMGridArea)
        area = [[self state] objectForKey:@"section"] ? LMTabArea : LMGridArea;
    [self showFocus:NO];
}

/* ---- the wall ---- */

- (int)firstVisibleRow
{
    return MAX(0, focus / cols - (int)(([self bounds].size.height * FOCUS_Y - gridTop) / stepY) - 2);
}

/* put pooled cards (and their captions) on the items around the focus; ask for pages
   that aren't here yet */
- (void)place
{
    int first = [self firstVisibleRow] * cols, n = (int)[pool count], i;
    double H = [self bounds].size.height;
    NSMutableSet *want = [NSMutableSet set];
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    for (i = 0; i < n; i++) {
        int idx = first + i, slot = idx % n;
        CALayer *c = [pool objectAtIndex:slot];
        CATextLayer *cap = [captions objectAtIndex:slot];
        LMGridLoader *ld = [poolLoaders objectAtIndex:slot];
        id en = idx < (int)[items count] ? [items objectAtIndex:idx] : nil;
        double cx = gridLeft + (idx % cols) * stepX, cy = H - gridTop - (idx / cols) * stepY;
        if (!en) {
            c.hidden = YES;
            cap.hidden = YES;
            ld->index = -1;
            continue;
        }
        c.position = CGPointMake(cx + cardW / 2, cy - cardH / 2);
        c.hidden = NO;
        cap.position = CGPointMake(cx, cy - cardH - 10 * k);
        if (en == [NSNull null]) {
            [want addObject:[NSNumber numberWithInt:idx / PAGE * PAGE]];
            cap.hidden = YES;
            if (ld->index != idx) {
                c.contents = nil;
                c.backgroundColor = LMGrey(0.2, 1);
                ld->index = -2;           /* waiting for its page */
            }
            continue;
        }
        if (ld->index != idx) {
            LMEntry *e = en;
            LMGridLoader *fresh = [[[LMGridLoader alloc] init] autorelease];
            CGImageRef ph = LMPlaceholderImage([e title], (int)cardW, (int)cardH, CORNER * k, k);
            NSImage *img;
            NSString *t = [[e item] typeName];
            ld->index = -1;               /* the old loader's late picture is dropped */
            fresh->layer = [c retain];
            fresh->index = idx;
            fresh->w = (int)cardW;
            fresh->h = (int)cardH;
            fresh->radius = CORNER * k;
            [poolLoaders replaceObjectAtIndex:slot withObject:fresh];
            c.backgroundColor = NULL;
            c.contents = (id)ph;
            CGImageRelease(ph);
            cap.string = [e title] && [[e item] year] && ([t isEqual:@"movie"] || [t isEqual:@"show"])
                ? [NSString stringWithFormat:@"%@\n%d", [e title], [[e item] year]] : [e title];
            img = [[LMArt shared] image:[e posterPath] client:[[e server] client]
                                  width:(int)cardW height:(int)cardH for:fresh selector:@selector(got:)];
            if (img)
                [fresh got:img];
        }
        cap.hidden = NO;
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
}

/* the photo viewer's source: this wall's items, loading pages as it asks */
- (int)photoCount
{
    return total;
}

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
        [self showFocus:NO];
    }
}

- (id)focusedItem
{
    return focus < (int)[items count] ? [items objectAtIndex:focus] : nil;
}

- (void)showFocus:(BOOL)animate
{
    double H = [self bounds].size.height, rowTop = gridTop + (focus / cols) * stepY, want = H * FOCUS_Y;
    int i, n = (int)[pool count];
    [self place];
    [CATransaction begin];
    [CATransaction setValue:[NSNumber numberWithFloat:animate ? 0.2f : 0] forKey:kCATransactionAnimationDuration];
    if (!animate)
        [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    /* scroll so the focused row stays near FOCUS_Y (the first rows stay where they are) */
    gridLayer.position = CGPointMake(0, MAX(0, rowTop - want));
    for (i = 0; i < n; i++) {
        CALayer *c = [pool objectAtIndex:i];
        LMGridLoader *ld = [poolLoaders objectAtIndex:i];
        BOOL on = area == LMGridArea && ld->index == focus;
        if (on)
            [c setTransform:CATransform3DMakeScale(FOCUS_SCALE, FOCUS_SCALE, 1)];
        else
            [c setTransform:CATransform3DIdentity];
        c.borderWidth = on ? 6 * k : 0;
        c.borderColor = LMGrey(1, 1);
        c.zPosition = on ? 1 : 0;
    }
    [CATransaction commit];
    [self layoutHeader];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(loadBackdrop) object:nil];
    [self performSelector:@selector(loadBackdrop) withObject:nil afterDelay:0.4];
}

/* the focused item's art, faintly, on the right of the slate */
- (void)loadBackdrop
{
    id f = [self focusedItem];
    NSImage *img;
    if (![f isKindOfClass:[LMEntry class]] || f == backdropFor || ![f fanartPath])
        return;
    [backdropFor release];
    backdropFor = [f retain];
    img = [[LMArt shared] hero:[f fanartPath] client:[[(LMEntry *)f server] client] for:self selector:@selector(gotHero:)];
    if (img)
        [self gotHero:img];
}

- (void)gotHero:(NSImage *)img
{
    CALayer *to = frontIsA ? backB : backA, *from = frontIsA ? backA : backB;
    CGImageRef cg;
    if (backdropFor != [self focusedItem])
        return;
    cg = LMCardImage(img, (int)[img size].width, (int)[img size].height, 0);
    if (!cg)
        return;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    to.contents = (id)cg;
    [CATransaction commit];
    CGImageRelease(cg);
    [CATransaction begin];
    [CATransaction setValue:[NSNumber numberWithFloat:0.6f] forKey:kCATransactionAnimationDuration];
    to.opacity = 0.5f;           /* faint: the posters are the point here */
    from.opacity = 0;
    [CATransaction commit];
    frontIsA = !frontIsA;
}

/* ---- the menus: Sort, Filter (genres come from the server) ---- */

- (NSDictionary *)opt:(NSString *)title key:(NSString *)key value:(NSString *)v name:(NSString *)name
{
    return [NSDictionary dictionaryWithObjectsAndKeys:title, @"title", key, @"key", v ? (id)v : (id)[NSNull null], @"value",
            name, @"name", nil];
}

- (void)showMenu:(NSArray *)opts
{
    double W = 0, H, rowH = 48 * k;
    int i, n = MIN(MENU_MAX, (int)[opts count]);
    CALayer *p = [pills objectAtIndex:pill];
    [menuOptions autorelease];
    menuOptions = [opts retain];
    for (i = 0; i < n; i++)
        W = MAX(W, ([[[opts objectAtIndex:i] objectForKey:@"title"] length] * 15 + 60) * k);
    W = MAX(W, 280 * k);
    H = n * rowH + 20 * k;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    menuPanel.bounds = CGRectMake(0, 0, W, H);
    menuPanel.position = CGPointMake(p.frame.origin.x + p.frame.size.width, p.frame.origin.y - 12 * k);
    for (i = 0; i < MENU_MAX; i++) {
        CATextLayer *t = [menuItems objectAtIndex:i];
        t.hidden = i >= n;
        if (i < n) {
            t.string = [[opts objectAtIndex:i] objectForKey:@"title"];
            t.frame = CGRectMake(24 * k, H - 10 * k - (i + 1) * rowH + 8 * k, W - 48 * k, 36 * k);
        }
    }
    menuPanel.hidden = NO;
    [CATransaction commit];
    menuOpen = YES;
    menuFocus = 0;
    [self moveMenu:0];
}

- (void)moveMenu:(int)d
{
    int n = MIN(MENU_MAX, (int)[menuOptions count]), i;
    double rowH = 48 * k, H = menuPanel.bounds.size.height;
    menuFocus = MAX(0, MIN(n - 1, menuFocus + d));
    [CATransaction begin];
    [CATransaction setValue:[NSNumber numberWithFloat:0.12f] forKey:kCATransactionAnimationDuration];
    menuHighlight.frame = CGRectMake(10 * k, H - 10 * k - (menuFocus + 1) * rowH, menuPanel.bounds.size.width - 20 * k, rowH);
    for (i = 0; i < n; i++)
        ((CATextLayer *)[menuItems objectAtIndex:i]).foregroundColor = LMGrey(i == menuFocus ? 0.08 : 1, 1);
    [CATransaction commit];
}

- (void)closeMenu
{
    menuOpen = NO;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    menuPanel.hidden = YES;
    [CATransaction commit];
}

- (void)gotGenres:(NSDictionary *)r
{
    NSMutableArray *o = [NSMutableArray array];
    NSEnumerator *e = [[r objectForKey:@"entries"] objectEnumerator];
    LMEntry *g;
    if (!menuOpen)
        return;
    while ((g = [e nextObject]) && [o count] < MENU_MAX)
        [o addObject:[self opt:[[g item] title] key:@"genre" value:[[g item] string:@"key"] name:[[g item] title]]];
    if ([o count])
        [self showMenu:o];
}

- (void)openMenuFor:(int)c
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
        [o addObject:[self opt:@"Genre…" key:@"genres" value:nil name:nil]];
    }
    [self showMenu:o];
}

- (void)chooseMenu
{
    NSDictionary *o = [menuOptions objectAtIndex:menuFocus];
    NSMutableDictionary *st = [self state], *q = [st objectForKey:@"query"];
    NSString *key = [o objectForKey:@"key"];
    id v = [o objectForKey:@"value"];
    if ([key isEqual:@"genres"]) {
        LMEntry *sec = [st objectForKey:@"section"];
        [library loadPage:[NSString stringWithFormat:@"/library/sections/%@/genre", [[sec item] string:@"key"]]
                    query:nil server:[st objectForKey:@"server"] start:0 count:200 tag:nil for:self selector:@selector(gotGenres:)];
        return;
    }
    [self closeMenu];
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
    area = LMGridArea;
    [self reload];
}

/* ---- actions ---- */

- (void)moveTo:(int)f
{
    if (f < 0 || f >= (int)[items count] || f == focus)
        return;
    focus = f;
    [self showFocus:YES];
}

- (BOOL)performAction:(LMAction)a
{
    NSDictionary *st = [self state];
    BOOL lib = [st objectForKey:@"section"] != nil, pillsShown = lib && [[st objectForKey:@"tab"] intValue] == 1;
    if (menuOpen) {
        if (a == LMActUp) [self moveMenu:-1];
        else if (a == LMActDown) [self moveMenu:1];
        else if (a == LMActSelect) [self chooseMenu];
        else if (a == LMActBack || a == LMActLeft || a == LMActRight) [self closeMenu];
        return YES;
    }
    if (area == LMTabArea) {
        int n = (int)[tabs count];
        if (a == LMActLeft && tab == 0)
            return NO;                            /* the edge: the rail */
        if (a == LMActLeft) tab--;
        else if (a == LMActRight && tab < n - 1) tab++;
        else if (a == LMActDown) area = pillsShown ? LMPillArea : LMGridArea;
        else if (a == LMActSelect) { [self switchTab:tab]; area = LMGridArea; }
        else if (a == LMActBack) area = LMGridArea;
        [self showFocus:YES];
        return YES;
    }
    if (area == LMPillArea) {
        if (a == LMActLeft && pill == 0)
            return NO;
        if (a == LMActLeft) pill--;
        else if (a == LMActRight && pill < (int)[pills count] - 1) pill++;
        else if (a == LMActUp) { area = LMTabArea; tab = [[st objectForKey:@"tab"] intValue]; }
        else if (a == LMActDown || a == LMActBack) area = LMGridArea;
        else if (a == LMActSelect && pill == 2) {
            LMEntry *sec = [st objectForKey:@"section"];
            area = LMGridArea;
            [self push:[NSString stringWithFormat:@"%@: Collections", [sec title]]
                  path:[NSString stringWithFormat:@"/library/sections/%@/collections", [[sec item] string:@"key"]]
                 query:nil server:[st objectForKey:@"server"]];
            return YES;
        }
        else if (a == LMActSelect) { [self openMenuFor:pill]; return YES; }
        [self showFocus:YES];
        return YES;
    }
    switch (a) {
    case LMActLeft:
        if (focus % cols == 0)
            return NO;                  /* the edge: the rail takes it */
        [self moveTo:focus - 1];
        return YES;
    case LMActRight: if (focus % cols < cols - 1) [self moveTo:focus + 1]; return YES;
    case LMActDown: [self moveTo:MIN((int)[items count] - 1, focus + cols)]; return YES;
    case LMActUp:
        if (focus >= cols)
            [self moveTo:focus - cols];
        else if (lib) {
            area = pillsShown ? LMPillArea : LMTabArea;      /* up from the first row: the header */
            tab = [[st objectForKey:@"tab"] intValue];
            [self showFocus:YES];
        }
        return YES;
    case LMActSelect: {
        id f = [self focusedItem];
        if (![f isKindOfClass:[LMEntry class]])
            return YES;
        if (lib && [[st objectForKey:@"tab"] intValue] == 2) {
            LMEntry *sec = [st objectForKey:@"section"];
            NSMutableDictionary *q = [NSMutableDictionary dictionaryWithDictionary:[self libraryQueryFor:sec]];
            [q setObject:[[f item] string:@"key"] forKey:@"genre"];
            [self push:[f title] path:[NSString stringWithFormat:@"/library/sections/%@/all", [[sec item] string:@"key"]]
                 query:q server:[(LMEntry *)f server]];
            return YES;
        }
        if ([[[f item] typeName] isEqual:@"collection"] || [[[f item] typeName] isEqual:@"playlist"]) {
            NSString *path = [[f item] key];
            if (path)
                [self push:[f title] path:path query:nil server:[(LMEntry *)f server]];
        } else if ([[[f item] typeName] isEqual:@"photo"] && [delegate respondsToSelector:@selector(gridPhotos:index:)])
            [delegate gridPhotos:self index:focus];
        else if ([delegate respondsToSelector:@selector(gridOpen:)])
            [delegate gridOpen:f];
        return YES;
    }
    case LMActBack:
        if ([stack count] > 1) {
            [stack removeLastObject];
            focus = [[[self state] objectForKey:@"focus"] intValue];
            area = LMGridArea;
            [self reload];
        } else if ([delegate respondsToSelector:@selector(gridBack)])
            [delegate gridBack];
        return YES;
    default:
        return NO;
    }
}

- (void)keyDown:(NSEvent *)e
{
    LMAction a = LMActionForKey(e);
    if (![self performAction:a] && a == LMActLeft && [delegate respondsToSelector:@selector(edgeLeft)])
        [delegate edgeLeft];
}

- (LMEntry *)currentLibrary
{
    return [stack count] ? [[stack objectAtIndex:0] objectForKey:@"section"] : nil;
}

- (void)note:(NSString *)text
{
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    noteLayer.string = text;
    noteLayer.opacity = 1;
    [CATransaction commit];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideNote) object:nil];
    [self performSelector:@selector(hideNote) withObject:nil afterDelay:3];
}

- (void)hideNote
{
    noteLayer.opacity = 0;
}
@end
