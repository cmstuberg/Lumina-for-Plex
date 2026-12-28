#import "LMDetailView.h"
#import "LMLibrary.h"
#import "LMArt.h"
#import "LMDraw.h"

/* 1080-high points (times k), measured from Plex HTPC's pages */
#define LEFT          150.0
#define TABS_TOP      46.0
#define TITLE_TOP     118.0
#define STRIP_TOP     494.0
#define THUMB_H       200.0       /* 16:9 episode stills */
#define BTN_H         64.0
#define FACE          170.0
#define GAP           26.0
#define CORNER        4.0
#define THEME_VOL     0.45f
#define MORE_MAX      10

static NSString *str(id v) { return [v isKindOfClass:[NSString class]] ? v : ([v respondsToSelector:@selector(stringValue)] ? [v stringValue] : nil); }

static NSString *tags(PKItem *it, NSString *key, int max)
{
    NSArray *a = [[it dictionary] objectForKey:key];
    NSMutableArray *out = [NSMutableArray array];
    NSEnumerator *e = [a isKindOfClass:[NSArray class]] ? [a objectEnumerator] : nil;
    NSDictionary *d;
    while ((d = [e nextObject]) && (int)[out count] < max)
        if ([d isKindOfClass:[NSDictionary class]] && str([d objectForKey:@"tag"]))
            [out addObject:str([d objectForKey:@"tag"])];
    return [out count] ? [out componentsJoinedByString:@", "] : nil;
}

static NSString *niceDate(NSString *d)
{
    static const char *mon[] = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" };
    int y, m, dd;
    if (!d || sscanf([d UTF8String], "%d-%d-%d", &y, &m, &dd) != 3 || m < 1 || m > 12)
        return nil;
    return [NSString stringWithFormat:@"%s %d, %d", mon[m - 1], dd, y];
}

@interface LMDetailLoader : NSObject {
@public
    CALayer *layer;
    int      w, h, gen;
    double   radius;
    LMDetailView *owner;
}
- (void)got:(NSImage *)img;
@end

@interface LMDetailView (Private)
- (int)generation;
- (void)build;
- (void)showFocus:(BOOL)animate;
- (void)loadSeason:(int)i;
- (void)hideNote;
- (void)gotHero:(NSImage *)img;
- (void)playTheme:(NSString *)path server:(LMServer *)srv show:(NSString *)showKey;
- (void)layoutButtons;
- (void)restedOnEpisode;
- (void)tickClock;
- (void)closeMore;
@end

@implementation LMDetailLoader
- (void)got:(NSImage *)img
{
    CGImageRef cg;
    if (gen != [owner generation])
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

@implementation LMDetailView

- (int)generation { return generation; }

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

/* a layer placed by its top edge, in 1080-high points from the top of the page */
- (void)place:(CALayer *)l x:(double)x top:(double)top w:(double)w h:(double)h
{
    l.frame = CGRectMake(x * k, [self bounds].size.height - (top + h) * k, w * k, h * k);
}

- (double)W { return [self bounds].size.width / k; }

- (id)initWithFrame:(NSRect)f
{
    if ((self = [super initWithFrame:f])) {
        CGRect b = CGRectMake(0, 0, f.size.width, f.size.height);
        CGImageRef slate;
        int i;
        k = f.size.height / 1080.0;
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
        content = [CALayer layer];
        content.anchorPoint = CGPointMake(0, 0);
        content.frame = b;
        [root addSublayer:content];
        titleL = [self text:56 * k bold:YES white:1];
        epL = [self text:34 * k bold:YES white:0.86];
        metaL = [self text:27 * k bold:NO white:0.9];
        chipL = LMPillText(22 * k, NO, 0.95);
        chipL.backgroundColor = LMGrey(0, 0.45);
        chipL.cornerRadius = 6 * k;
        chipL.alignmentMode = kCAAlignmentCenter;
        ratingL = [self text:25 * k bold:NO white:0.78];
        summaryL = [self text:26 * k bold:NO white:0.9];
        summaryL.wrapped = YES;
        summaryL.masksToBounds = YES;             /* three lines, not a fourth spilling over */
        creditsL = [self text:25 * k bold:NO white:0.65];
        clockL = [self text:28 * k bold:NO white:0.9];
        clockL.alignmentMode = kCAAlignmentRight;
        clockL.frame = CGRectMake(f.size.width - 360 * k, f.size.height - 78 * k, 280 * k, 38 * k);
        {
            NSArray *ls = [NSArray arrayWithObjects:titleL, epL, metaL, chipL, ratingL, summaryL, creditsL, nil];
            for (i = 0; i < (int)[ls count]; i++)
                [content addSublayer:[ls objectAtIndex:i]];
        }
        [root addSublayer:clockL];
        noteLayer = [self text:26 * k bold:NO white:0.9];
        noteLayer.frame = CGRectMake(LEFT * k, 24 * k, f.size.width - 2 * LEFT * k, 40 * k);
        noteLayer.opacity = 0;
        [root addSublayer:noteLayer];
        /* the More page: made once, shown and hidden */
        moreLayer = [CALayer layer];
        moreLayer.frame = b;
        moreLayer.backgroundColor = (CGColorRef)[(id)CGColorCreateGenericRGB(0.15, 0.155, 0.18, 0.98) autorelease];
        moreLayer.hidden = YES;
        moreTitle = [self text:56 * k bold:NO white:0.95];
        moreTitle.alignmentMode = kCAAlignmentCenter;
        moreTitle.frame = CGRectMake(0, f.size.height - 170 * k, f.size.width, 70 * k);
        moreSub = [self text:30 * k bold:NO white:0.85];
        moreSub.alignmentMode = kCAAlignmentCenter;
        moreSub.frame = CGRectMake(0, f.size.height - 222 * k, f.size.width, 40 * k);
        [moreLayer addSublayer:moreTitle];
        [moreLayer addSublayer:moreSub];
        moreHighlight = [CALayer layer];
        moreHighlight.anchorPoint = CGPointMake(0, 0);
        moreHighlight.backgroundColor = LMGrey(1, 1);
        moreHighlight.cornerRadius = 4 * k;
        moreButtons = [[NSMutableArray alloc] init];
        moreItems = [[NSMutableArray alloc] init];
        for (i = 0; i < MORE_MAX; i++) {
            CALayer *bg = [CALayer layer];
            CATextLayer *t = LMPillText(28 * k, NO, 0.95);
            bg.anchorPoint = CGPointMake(0, 0);
            bg.backgroundColor = LMGrey(1, 0.08);
            bg.cornerRadius = 4 * k;
            t.alignmentMode = kCAAlignmentCenter;
            [moreLayer addSublayer:bg];
            [moreLayer addSublayer:t];
            [moreButtons addObject:[NSArray arrayWithObjects:bg, t, nil]];
        }
        [moreLayer insertSublayer:moreHighlight atIndex:2];
        [root addSublayer:moreLayer];
        rows = [[NSMutableArray alloc] init];
        loaders = [[NSMutableArray alloc] init];
        full = [[NSMutableDictionary alloc] init];
        [self setLayer:root];
        [self setWantsLayer:YES];
        [self tickClock];
    }
    return self;
}

- (void)dealloc
{
    [root release]; [rows release]; [loaders release]; [moreItems release]; [moreButtons release];
    [entry release]; [show release]; [movie release]; [seasons release]; [episodes release]; [wantEpisode release];
    [full release]; [heroFor release]; [library release]; [theme release]; [themeShow release];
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
    clockL.string = LMClockString();
    [CATransaction commit];
    [self performSelector:@selector(tickClock) withObject:nil afterDelay:60 - [d secondOfMinute] + 0.2];
}

/* ---- loading ---- */

- (void)clear
{
    NSEnumerator *e = [rows objectEnumerator];
    NSDictionary *r;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    while ((r = [e nextObject]))
        [[r objectForKey:@"layer"] removeFromSuperlayer];
    [rows removeAllObjects];
    content.position = CGPointMake(0, 0);
    [CATransaction commit];
    [loaders removeAllObjects];
}

- (void)showEntry:(LMEntry *)e
{
    NSString *t = [[e item] typeName], *showKey, *seasonKey = nil;
    [self closeMore];
    generation++;
    [self clear];
    [entry autorelease];
    entry = [e retain];
    [show release];
    show = nil;
    [movie release];
    movie = nil;
    [seasons release];
    seasons = nil;
    [episodes release];
    episodes = nil;
    [wantEpisode release];
    wantEpisode = nil;
    isTV = [t isEqual:@"episode"] || [t isEqual:@"season"] || [t isEqual:@"show"];
    focusRow = 0;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    titleL.string = [e title];
    epL.string = @"";
    metaL.string = @"";
    chipL.hidden = YES;
    ratingL.string = @"";
    summaryL.string = @"";
    creditsL.string = @"";
    [CATransaction commit];
    if (!isTV) {
        [self stopTheme];
        [library loadPage:[NSString stringWithFormat:@"/library/metadata/%@", [[e item] ratingKey]]
                    query:[NSDictionary dictionaryWithObject:@"1" forKey:@"includeExtras"] server:[e server]
                    start:0 count:1 tag:[NSNumber numberWithInt:generation] for:self selector:@selector(gotMovie:)];
        return;
    }
    if ([t isEqual:@"episode"]) {
        showKey = [[e item] string:@"grandparentRatingKey"];
        seasonKey = [[e item] string:@"parentRatingKey"];
        wantEpisode = [[[e item] ratingKey] copy];
    } else if ([t isEqual:@"season"]) {
        showKey = [[e item] string:@"parentRatingKey"];
        seasonKey = [[e item] ratingKey];
    } else {
        showKey = [[e item] ratingKey];
    }
    [full removeAllObjects];
    [library loadPage:[NSString stringWithFormat:@"/library/metadata/%@", showKey]
                query:[NSDictionary dictionaryWithObjectsAndKeys:@"1", @"includeOnDeck", @"1", @"includeExtras", nil]
               server:[e server] start:0 count:1
                  tag:[NSArray arrayWithObjects:[NSNumber numberWithInt:generation], seasonKey ? seasonKey : @"", nil]
                  for:self selector:@selector(gotShow:)];
}

- (void)gotMovie:(NSDictionary *)r
{
    NSArray *en = [r objectForKey:@"entries"];
    if ([[r objectForKey:@"tag"] intValue] != generation || ![en count])
        return;
    [movie release];
    movie = [[en objectAtIndex:0] retain];
    [full setObject:movie forKey:[[movie item] ratingKey]];
    [self build];
}

- (void)gotShow:(NSDictionary *)r
{
    NSArray *tag = [r objectForKey:@"tag"], *en = [r objectForKey:@"entries"];
    NSString *seasonKey = [tag objectAtIndex:1];
    if ([[tag objectAtIndex:0] intValue] != generation || ![en count])
        return;
    [show release];
    show = [[en objectAtIndex:0] retain];
    if ([[show item] string:@"theme"])
        [self playTheme:[[show item] string:@"theme"] server:[show server] show:[[show item] ratingKey]];
    if (!wantEpisode) {     /* a show: the next episode to watch, from On Deck */
        NSDictionary *od = [[[show item] dictionary] objectForKey:@"OnDeck"];
        NSArray *md = [od isKindOfClass:[NSDictionary class]] ? [od objectForKey:@"Metadata"] : nil;
        if ([md isKindOfClass:[NSArray class]] && [md count]) {
            wantEpisode = [str([[md objectAtIndex:0] objectForKey:@"ratingKey"]) copy];
            if (![seasonKey length])
                seasonKey = str([[md objectAtIndex:0] objectForKey:@"parentRatingKey"]);
        }
    }
    [library loadPage:[NSString stringWithFormat:@"/library/metadata/%@/children", [[show item] ratingKey]] query:nil
               server:[show server] start:0 count:200
                  tag:[NSArray arrayWithObjects:[NSNumber numberWithInt:generation], seasonKey ? seasonKey : @"", nil]
                  for:self selector:@selector(gotSeasons:)];
}

- (void)gotSeasons:(NSDictionary *)r
{
    NSArray *tag = [r objectForKey:@"tag"];
    NSString *seasonKey = [tag objectAtIndex:1];
    NSMutableArray *ss = [NSMutableArray array];
    NSEnumerator *e = [[r objectForKey:@"entries"] objectEnumerator];
    LMEntry *s;
    int i, pick = -1;
    if ([[tag objectAtIndex:0] intValue] != generation)
        return;
    while ((s = [e nextObject]))
        if ([[[s item] typeName] isEqual:@"season"])
            [ss addObject:s];
    [seasons release];
    seasons = [ss retain];
    for (i = 0; i < (int)[ss count] && pick < 0; i++)
        if ([seasonKey length] && [[[[ss objectAtIndex:i] item] ratingKey] isEqual:seasonKey])
            pick = i;
    for (i = 0; i < (int)[ss count] && pick < 0; i++) {         /* else the first not yet watched */
        PKItem *it = [[ss objectAtIndex:i] item];
        if ([it integer:@"viewedLeafCount"] < [it integer:@"leafCount"])
            pick = i;
    }
    [self loadSeason:MAX(0, pick)];
}

- (void)loadSeason:(int)i
{
    if (i < 0 || i >= (int)[seasons count])
        return;
    season = i;
    [library loadPage:[NSString stringWithFormat:@"/library/metadata/%@/children", [[[seasons objectAtIndex:i] item] ratingKey]]
                query:nil server:[show server] start:0 count:500
                  tag:[NSArray arrayWithObjects:[NSNumber numberWithInt:generation], [NSNumber numberWithInt:i], nil]
                  for:self selector:@selector(gotEpisodes:)];
}

- (void)gotEpisodes:(NSDictionary *)r
{
    NSArray *tag = [r objectForKey:@"tag"];
    if ([[tag objectAtIndex:0] intValue] != generation || [[tag objectAtIndex:1] intValue] != season)
        return;
    [episodes release];
    episodes = [[r objectForKey:@"entries"] retain];
    [self build];
}

/* ---- the rows ---- */

- (NSMutableDictionary *)row:(NSString *)kind
{
    NSEnumerator *e = [rows objectEnumerator];
    NSMutableDictionary *r;
    while ((r = [e nextObject]))
        if ([[r objectForKey:@"kind"] isEqual:kind])
            return r;
    return nil;
}

- (id)focusedIn:(NSString *)kind
{
    NSDictionary *r = [self row:kind];
    int col = [[r objectForKey:@"col"] intValue];
    return col < (int)[[r objectForKey:@"items"] count] ? [[r objectForKey:@"items"] objectAtIndex:col] : nil;
}

/* the item the buttons, text and chips are about */
- (LMEntry *)subject
{
    LMEntry *e = isTV ? [self focusedIn:@"episodes"] : movie;
    LMEntry *f = e ? [full objectForKey:[[e item] ratingKey]] : nil;
    return f ? f : e;
}

- (NSArray *)buttonItems
{
    LMEntry *s = [self subject];
    PKItem *it = [s item];
    NSMutableArray *b = [NSMutableArray array];
    BOOL watched = [it viewCount] > 0 && [s progress] <= 0.01;
    if ([s progress] > 0.01)
        [b addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"resume", @"do", @"play", @"icon", @"Resume", @"title", nil]];
    else
        [b addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"play", @"do", @"play", @"icon", @"Play", @"title", nil]];
    [b addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"start", @"do", @"restart", @"icon", @"Play from Start", @"title", nil]];
    [b addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"watchlist", @"do", @"bookmark", @"icon",
                  isTV ? @"Add Show to Watchlist" : @"Add to Watchlist", @"title", nil]];
    [b addObject:[NSDictionary dictionaryWithObjectsAndKeys:watched ? @"unwatch" : @"watch", @"do", @"check", @"icon",
                  watched ? @"Mark as Unwatched" : @"Mark as Watched", @"title", nil]];
    [b addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"share", @"do", @"share", @"icon", @"Share", @"title", nil]];
    [b addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"more", @"do", @"dots", @"icon", @"More", @"title", nil]];
    return b;
}

- (NSArray *)castOf:(LMEntry *)e
{
    NSArray *a = [[[e item] dictionary] objectForKey:@"Role"];
    NSMutableArray *out = [NSMutableArray array];
    NSEnumerator *en = [a isKindOfClass:[NSArray class]] ? [a objectEnumerator] : nil;
    NSDictionary *d;
    while ((d = [en nextObject]) && [out count] < 30)
        if ([d isKindOfClass:[NSDictionary class]] && str([d objectForKey:@"tag"]))
            [out addObject:d];
    return out;
}

- (NSArray *)extrasOf:(LMEntry *)e
{
    NSDictionary *ex = [[[e item] dictionary] objectForKey:@"Extras"];
    NSArray *md = [ex isKindOfClass:[NSDictionary class]] ? [ex objectForKey:@"Metadata"] : nil;
    NSMutableArray *out = [NSMutableArray array];
    NSEnumerator *en = [md isKindOfClass:[NSArray class]] ? [md objectEnumerator] : nil;
    NSDictionary *d;
    while ((d = [en nextObject]))
        if ([d isKindOfClass:[NSDictionary class]])
            [out addObject:[LMEntry entryWithItem:[PKItem itemWithDictionary:d] server:[e server] library:NO]];
    return out;
}

- (void)addLoader:(CALayer *)l path:(NSString *)path client:(PKClient *)c w:(double)w h:(double)h radius:(double)r
{
    LMDetailLoader *ld = [[[LMDetailLoader alloc] init] autorelease];
    NSImage *img;
    ld->layer = [l retain];
    ld->w = (int)w;
    ld->h = (int)h;
    ld->radius = r;
    ld->gen = generation;
    ld->owner = self;
    [loaders addObject:ld];
    if (path && (img = [[LMArt shared] image:path client:c width:ld->w height:ld->h for:ld selector:@selector(got:)]))
        [ld got:img];
}

/* the season tabs: in a strip that stops short of the clock and slides to keep the
   focused season in view (a plain rectangular clip: no rounded clipping) */
- (NSMutableDictionary *)buildTabs
{
    NSMutableDictionary *row = [NSMutableDictionary dictionaryWithObjectsAndKeys:@"tabs", @"kind", seasons, @"items", nil];
    NSMutableArray *ls = [NSMutableArray array];
    CALayer *rl = [CALayer layer], *clip = [CALayer layer], *strip = [CALayer layer], *under = [CALayer layer];
    double x = 0, H = [self bounds].size.height, clipW = [self W] - (LEFT - 10) - 420;
    int i;
    rl.anchorPoint = CGPointMake(0, 0);
    rl.frame = CGRectMake(0, 0, [self bounds].size.width, H);
    clip.anchorPoint = CGPointMake(0, 0);
    clip.frame = CGRectMake((LEFT - 10) * k, H - (TABS_TOP + 52) * k, clipW * k, 52 * k);
    clip.masksToBounds = YES;
    strip.anchorPoint = CGPointMake(0, 0);
    strip.frame = CGRectMake(0, 0, 1, 52 * k);
    for (i = 0; i < (int)[seasons count]; i++) {
        CATextLayer *t = LMPillText(27 * k, NO, 0.75);
        NSString *n = [[[seasons objectAtIndex:i] item] title];
        double w = LMTextWidth(n, 27, NO) + 30;
        t.string = n;
        t.cornerRadius = 6 * k;
        t.frame = CGRectMake(x * k, 10 * k, w * k, 40 * k);
        [strip addSublayer:t];
        [ls addObject:t];
        x += w + 14;
    }
    under.anchorPoint = CGPointMake(0, 0);
    under.backgroundColor = LMAccent();
    [strip addSublayer:under];
    [clip addSublayer:strip];
    [rl addSublayer:clip];
    [row setObject:rl forKey:@"layer"];
    [row setObject:strip forKey:@"tabstrip"];
    [row setObject:[NSNumber numberWithDouble:clipW * k] forKey:@"clipW"];
    [row setObject:ls forKey:@"layers"];
    [row setObject:under forKey:@"under"];
    [row setObject:[NSNumber numberWithInt:season] forKey:@"col"];
    [row setObject:[NSNumber numberWithDouble:TABS_TOP] forKey:@"top"];
    [row setObject:[NSNumber numberWithDouble:52] forKey:@"height"];
    return row;
}

/* a strip of cards: episodes (16:9 with badges), faces (cast), extras (16:9) */
- (NSMutableDictionary *)buildStrip:(NSString *)kind items:(NSArray *)items top:(double)top title:(NSString *)title
{
    NSMutableDictionary *row = [NSMutableDictionary dictionaryWithObjectsAndKeys:kind, @"kind", items, @"items", nil];
    NSMutableArray *ls = [NSMutableArray array], *dims = [NSMutableArray array];
    CALayer *rl = [CALayer layer], *strip = [CALayer layer];
    BOOL faces = [kind isEqual:@"cast"];
    double ch = faces ? FACE : THUMB_H, cw = faces ? FACE : THUMB_H * 16 / 9, head = title ? 52 : 0;
    double captions = faces || [kind isEqual:@"extras"] ? 62 : 0, H = [self bounds].size.height, x = 0;
    int i;
    rl.anchorPoint = CGPointMake(0, 0);
    rl.frame = CGRectMake(0, 0, [self bounds].size.width, H);
    if (title) {
        CATextLayer *h = [self text:32 * k bold:YES white:0.95];
        h.string = title;
        [self place:h x:LEFT top:top w:[self W] - 2 * LEFT h:42];
        [rl addSublayer:h];
    }
    strip.anchorPoint = CGPointMake(0, 0);
    strip.frame = CGRectMake(LEFT * k, H - (top + head + ch) * k, 1, ch * k);
    [rl addSublayer:strip];
    for (i = 0; i < (int)[items count]; i++) {
        id it = [items objectAtIndex:i];
        CALayer *c = [CALayer layer];
        NSString *name = faces ? str([it objectForKey:@"tag"]) : [[it item] title];
        CGImageRef ph = LMPlaceholderImage(faces ? @"" : (name ? name : @""), (int)(cw * k), (int)(ch * k), faces ? cw * k / 2 : CORNER * k, k);
        c.bounds = CGRectMake(0, 0, cw * k, ch * k);
        c.position = CGPointMake((x + cw / 2) * k, ch * k / 2);
        c.cornerRadius = faces ? cw * k / 2 : 0;     /* the focus outline follows the circle (no clipping: the
                                                       face is already cut round) */
        c.contents = (id)ph;
        CGImageRelease(ph);
        [strip addSublayer:c];
        [ls addObject:c];
        if ([kind isEqual:@"episodes"]) {
            PKItem *p = [it item];
            BOOL watched = [p viewCount] > 0 && [it progress] <= 0.01;
            NSString *badge = [NSString stringWithFormat:@"%@E%d", watched ? @"✓ " : @"", [p index]];
            CATextLayer *b = [self text:22 * k bold:YES white:1];
            b.string = badge;
            b.alignmentMode = kCAAlignmentRight;
            b.frame = CGRectMake((x + cw - 160) * k, (ch - 36) * k, 148 * k, 30 * k);
            b.zPosition = 3;
            [strip addSublayer:b];
            [dims addObject:b];
            if ([it progress] > 0.01) {
                CALayer *track = [CALayer layer], *bar = [CALayer layer];
                track.anchorPoint = CGPointMake(0, 0);
                bar.anchorPoint = CGPointMake(0, 0);
                track.frame = CGRectMake((x + 10) * k, 10 * k, (cw - 20) * k, 5 * k);
                track.backgroundColor = LMGrey(0, 0.6);
                bar.frame = CGRectMake((x + 10) * k, 10 * k, (cw - 20) * k * [it progress], 5 * k);
                bar.backgroundColor = LMAccent();
                track.zPosition = 3;
                bar.zPosition = 4;
                [strip addSublayer:track];
                [strip addSublayer:bar];
            }
            [self addLoader:c path:[p thumb] client:[[(LMEntry *)it server] client] w:cw * k h:ch * k radius:CORNER * k];
        } else if (faces) {
            CATextLayer *cap = [self text:23 * k bold:NO white:0.95];
            cap.string = [NSString stringWithFormat:@"%@\n%@", name ? name : @"", str([it objectForKey:@"role"]) ? str([it objectForKey:@"role"]) : @""];
            cap.alignmentMode = kCAAlignmentCenter;
            cap.wrapped = NO;                     /* name and role, each cut to the face's width */
            cap.frame = CGRectMake((x - GAP / 2 + 2) * k, -64 * k, (cw + GAP - 4) * k, 60 * k);
            [strip addSublayer:cap];
            [self addLoader:c path:str([it objectForKey:@"thumb"]) client:[[(isTV ? show : movie) server] client]
                          w:cw * k h:ch * k radius:cw * k / 2];
        } else {
            CATextLayer *cap = [self text:22 * k bold:NO white:0.9];
            cap.string = name ? name : @"";
            cap.frame = CGRectMake(x * k, -40 * k, cw * k, 34 * k);
            [strip addSublayer:cap];
            [self addLoader:c path:[[it item] thumb] client:[[(LMEntry *)it server] client] w:cw * k h:ch * k radius:CORNER * k];
        }
        x += cw + GAP;
    }
    [row setObject:rl forKey:@"layer"];
    [row setObject:strip forKey:@"strip"];
    [row setObject:ls forKey:@"layers"];
    [row setObject:dims forKey:@"dims"];
    [row setObject:[NSNumber numberWithDouble:(cw + GAP) * k] forKey:@"step"];
    [row setObject:[NSNumber numberWithInt:0] forKey:@"col"];
    [row setObject:[NSNumber numberWithDouble:top] forKey:@"top"];
    [row setObject:[NSNumber numberWithDouble:head + ch + captions] forKey:@"height"];
    return row;
}

- (NSMutableDictionary *)buildButtons:(double)top
{
    NSMutableDictionary *row = [NSMutableDictionary dictionaryWithObjectsAndKeys:@"buttons", @"kind", [self buttonItems], @"items", nil];
    NSMutableArray *ls = [NSMutableArray array];
    CALayer *rl = [CALayer layer];
    NSArray *items = [row objectForKey:@"items"];
    int i;
    rl.anchorPoint = CGPointMake(0, 0);
    rl.frame = CGRectMake(0, 0, [self bounds].size.width, [self bounds].size.height);
    for (i = 0; i < (int)[items count]; i++) {
        CALayer *bg = [CALayer layer], *ic = [CALayer layer];
        CATextLayer *lab = LMPillText(25 * k, NO, 0.1);
        lab.alignmentMode = kCAAlignmentLeft;
        bg.anchorPoint = CGPointMake(0, 0);
        bg.cornerRadius = BTN_H / 2 * k;            /* a rounded colour: allowed */
        ic.bounds = CGRectMake(0, 0, 30 * k, 30 * k);
        lab.string = [[items objectAtIndex:i] objectForKey:@"title"];
        [rl addSublayer:bg];
        [rl addSublayer:ic];
        [rl addSublayer:lab];
        [ls addObject:[NSArray arrayWithObjects:bg, ic, lab, nil]];
    }
    [row setObject:rl forKey:@"layer"];
    [row setObject:ls forKey:@"parts"];
    [row setObject:[NSNumber numberWithInt:0] forKey:@"col"];
    [row setObject:[NSNumber numberWithDouble:top] forKey:@"top"];
    [row setObject:[NSNumber numberWithDouble:BTN_H] forKey:@"height"];
    return row;
}

/* stream chips: "1080p", "STEREO EAC3", "CC Off" (right side, under the buttons) */
- (NSMutableDictionary *)buildChips:(double)top
{
    NSMutableDictionary *row = [NSMutableDictionary dictionaryWithObjectsAndKeys:@"chips", @"kind", [NSArray array], @"items", nil];
    CALayer *rl = [CALayer layer];
    NSMutableArray *ls = [NSMutableArray array];
    int i;
    rl.anchorPoint = CGPointMake(0, 0);
    rl.frame = CGRectMake(0, 0, [self bounds].size.width, [self bounds].size.height);
    for (i = 0; i < 3; i++) {
        CATextLayer *c = LMPillText(21 * k, NO, 0.92);
        c.alignmentMode = kCAAlignmentCenter;
        c.backgroundColor = LMGrey(0, 0.4);
        c.cornerRadius = 4 * k;
        [rl addSublayer:c];
        [ls addObject:c];
    }
    [row setObject:rl forKey:@"layer"];
    [row setObject:ls forKey:@"chipLayers"];
    [row setObject:[NSNumber numberWithDouble:top] forKey:@"top"];
    [row setObject:[NSNumber numberWithDouble:36] forKey:@"height"];
    return row;
}

- (void)fillChips
{
    NSDictionary *r = [self row:@"chips"];
    NSArray *ls = [r objectForKey:@"chipLayers"];
    LMEntry *s = [self subject];
    NSArray *media = [[[s item] dictionary] objectForKey:@"Media"];
    NSMutableArray *texts = [NSMutableArray array];
    double x = [self W] - 80, top = [[r objectForKey:@"top"] doubleValue];
    int i;
    if ([media isKindOfClass:[NSArray class]] && [media count]) {
        NSDictionary *m = [media objectAtIndex:0];
        NSString *res = str([m objectForKey:@"videoResolution"]), *ac = [str([m objectForKey:@"audioCodec"]) uppercaseString];
        int ch = [[m objectForKey:@"audioChannels"] intValue];
        if (res)
            [texts addObject:[res isEqual:@"4k"] ? @"4K" : ([res isEqual:@"sd"] ? @"SD" : [res stringByAppendingString:@"p"])];
        if (ac)
            [texts addObject:[NSString stringWithFormat:@"%@ %@", ch == 1 ? @"MONO" : (ch == 2 ? @"STEREO" : (ch == 6 ? @"5.1" : (ch == 8 ? @"7.1" : @""))),
                              [ac isEqual:@"DCA"] ? @"DTS" : ac]];
        [texts addObject:@"CC Off"];               /* subtitles are off unless chosen (slice 5) */
    }
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    for (i = (int)[ls count] - 1; i >= 0; i--) {
        CATextLayer *c = [ls objectAtIndex:i];
        int ti = i - (3 - (int)[texts count]);
        if (ti < 0) {
            c.hidden = YES;
            continue;
        }
        {
            NSString *t = [texts objectAtIndex:ti];
            double w = [t length] * 11 + 26;
            x -= w;
            c.string = t;
            c.hidden = NO;
            [self place:c x:x top:top w:w h:34];
            x -= 12;
        }
    }
    [CATransaction commit];
}

- (void)build
{
    double top;
    LMEntry *s;
    [self clear];
    if (isTV) {
        NSMutableDictionary *er;
        int col = 0, i;
        if ([seasons count] > 1 || [seasons count] == 1)
            [rows addObject:[self buildTabs]];
        er = [self buildStrip:@"episodes" items:episodes ? episodes : [NSArray array] top:STRIP_TOP title:nil];
        for (i = 0; i < (int)[episodes count]; i++)                 /* the episode to start on */
            if ([[[[episodes objectAtIndex:i] item] ratingKey] isEqual:wantEpisode]) {
                col = i;
                break;
            }
        if (i == (int)[episodes count])
            for (i = 0, col = 0; i < (int)[episodes count]; i++)
                if ([[[episodes objectAtIndex:i] item] viewCount] == 0 || [[episodes objectAtIndex:i] progress] > 0.01) {
                    col = i;
                    break;
                }
        [er setObject:[NSNumber numberWithInt:col] forKey:@"col"];
        [rows addObject:er];
        focusRow = (int)[rows count] - 1;
        top = STRIP_TOP + THUMB_H + 36;
        [rows addObject:[self buildButtons:top]];
        [rows addObject:[self buildChips:top + BTN_H + 22]];
        top += BTN_H + 22 + 36 + 46;
        s = [self subject];
        if ([[self castOf:s] count])
            [rows addObject:[self buildStrip:@"cast" items:[self castOf:s] top:top title:@"Credits"]];
    } else {
        top = 520;
        [rows addObject:[self buildButtons:top]];
        focusRow = 0;
        [rows addObject:[self buildChips:top + BTN_H + 22]];
        top += BTN_H + 22 + 36 + 46;
        if ([[self castOf:movie] count]) {
            NSMutableDictionary *c = [self buildStrip:@"cast" items:[self castOf:movie] top:top title:@"Cast"];
            [rows addObject:c];
            top += [[c objectForKey:@"height"] doubleValue] + 60;
        }
        if ([[self extrasOf:movie] count])
            [rows addObject:[self buildStrip:@"extras" items:[self extrasOf:movie] top:top title:@"Extras"]];
    }
    {
        NSEnumerator *e = [rows objectEnumerator];
        NSDictionary *r;
        [CATransaction begin];
        [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
        while ((r = [e nextObject]))
            [content addSublayer:[r objectForKey:@"layer"]];
        [CATransaction commit];
    }
    [self showFocus:NO];
}

/* ---- what's on screen follows the focus ---- */

- (void)setHero
{
    LMEntry *s = [self subject];
    PKItem *it = [s item];
    NSMutableArray *meta = [NSMutableArray array], *rate = [NSMutableArray array];
    NSString *ep = nil, *d;
    int mins = (int)([it number:@"duration"] / 60000.0 + 0.5);
    double left = [it number:@"duration"] - [it number:@"viewOffset"], crit = [it number:@"rating"], aud = [it number:@"audienceRating"];
    double W = [self W], tops;
    if (isTV) {
        ep = [it title];
        [meta addObject:[NSString stringWithFormat:@"S%d E%d", [it parentIndex], [it index]]];
        if ((d = niceDate([it string:@"originallyAvailableAt"])))
            [meta addObject:d];
    } else if ([it year]) {
        [meta addObject:[NSString stringWithFormat:@"%d", [it year]]];
    }
    if (mins > 0)
        [meta addObject:mins >= 60 ? [NSString stringWithFormat:@"%dh %dm", mins / 60, mins % 60] : [NSString stringWithFormat:@"%dm", mins]];
    if (str([[it dictionary] objectForKey:@"contentRating"]))
        [meta addObject:str([[it dictionary] objectForKey:@"contentRating"])];
    if (!isTV && tags(it, @"Genre", 3))
        [meta addObject:tags(it, @"Genre", 3)];
    if (crit > 0)
        [rate addObject:[[it string:@"ratingImage"] hasPrefix:@"rottentomatoes"] ? [NSString stringWithFormat:@"Critics %d%%", (int)(crit * 10 + 0.5)]
                                                                                 : [NSString stringWithFormat:@"Rating %.1f", crit]];
    if (aud > 0)
        [rate addObject:[[it string:@"audienceRatingImage"] hasPrefix:@"rottentomatoes"] ? [NSString stringWithFormat:@"Audience %d%%", (int)(aud * 10 + 0.5)]
                                                                                         : [NSString stringWithFormat:@"Audience %.1f", aud]];
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    titleL.string = isTV ? ([show title] ? [show title] : [entry title]) : ([it title] ? [it title] : @"");
    [self place:titleL x:LEFT top:TITLE_TOP w:W * 0.62 h:70];
    epL.string = ep ? ep : @"";
    epL.hidden = ep == nil;
    [self place:epL x:LEFT top:TITLE_TOP + 70 w:W * 0.62 h:44];
    tops = TITLE_TOP + (ep ? 124 : 80);
    metaL.string = [meta componentsJoinedByString:@"    "];
    [self place:metaL x:LEFT top:tops w:W * 0.62 h:38];
    if ([s progress] > 0.01 && left > 60000) {
        NSString *c = [NSString stringWithFormat:@"%d min left", (int)(left / 60000)];
        NSDictionary *at = [NSDictionary dictionaryWithObject:[NSFont systemFontOfSize:27 * k] forKey:NSFontAttributeName];
        double x = LEFT + [[meta componentsJoinedByString:@"    "] sizeWithAttributes:at].width / k + 26;
        chipL.string = c;
        [self place:chipL x:x top:tops + 3 w:LMTextWidth(c, 22, NO) + 26 h:32];
        chipL.hidden = NO;
    } else {
        chipL.hidden = YES;
    }
    ratingL.string = [rate componentsJoinedByString:@"     "];
    [self place:ratingL x:LEFT top:tops + 46 w:W * 0.5 h:34];
    summaryL.string = [it string:@"summary"] ? [it string:@"summary"] : @"";
    [self place:summaryL x:LEFT top:tops + ([rate count] ? 92 : 50) w:W * 0.42 h:96];
    creditsL.string = tags(it, @"Director", 2) ? [NSString stringWithFormat:@"Directed by %@", tags(it, @"Director", 2)] : @"";
    [self place:creditsL x:LEFT top:tops + ([rate count] ? 200 : 158) w:W * 0.5 h:34];
    [CATransaction commit];
}

- (void)layoutButtons
{
    NSMutableDictionary *r = [self row:@"buttons"];
    NSArray *parts = [r objectForKey:@"parts"], *items = [r objectForKey:@"items"];
    double x = LEFT, top = [[r objectForKey:@"top"] doubleValue];
    int col = [[r objectForKey:@"col"] intValue], i;
    BOOL here = r && [rows indexOfObject:r] == (NSUInteger)focusRow;
    for (i = 0; i < (int)[parts count]; i++) {
        CALayer *bg = [[parts objectAtIndex:i] objectAtIndex:0], *ic = [[parts objectAtIndex:i] objectAtIndex:1];
        CATextLayer *lab = [[parts objectAtIndex:i] objectAtIndex:2];
        NSDictionary *it = [items objectAtIndex:i];
        BOOL on = here && i == col;
        NSDictionary *at = [NSDictionary dictionaryWithObject:[NSFont systemFontOfSize:25 * k] forKey:NSFontAttributeName];
        double lw = [[it objectForKey:@"title"] sizeWithAttributes:at].width / k, w = on ? BTN_H + lw + 26 : BTN_H;
        CGImageRef img = LMIconImage([it objectForKey:@"icon"], (int)(30 * k), on ? 0.1 : 1, on ? 0.1 : 1, on ? 0.12 : 1, 1);
        [self place:bg x:x top:top w:w h:BTN_H];
        bg.backgroundColor = on ? LMGrey(1, 1) : LMGrey(1, 0.14);
        ic.contents = (id)img;
        CGImageRelease(img);
        ic.position = CGPointMake((x + BTN_H / 2) * k, [self bounds].size.height - (top + BTN_H / 2) * k);
        lab.hidden = !on;
        [self place:lab x:x + BTN_H - 6 top:top w:lw + 10 h:BTN_H];
        x += w + 18;
    }
}

- (void)showFocus:(BOOL)animate
{
    double H = 1080, maxBottom = 0;
    int r;
    NSDictionary *fr = focusRow < (int)[rows count] ? [rows objectAtIndex:focusRow] : nil;
    [CATransaction begin];
    [CATransaction setValue:[NSNumber numberWithFloat:animate ? 0.2f : 0] forKey:kCATransactionAnimationDuration];
    if (!animate)
        [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    /* the page scrolls up when the focused row would be below the screen */
    if (fr)
        maxBottom = [[fr objectForKey:@"top"] doubleValue] + [[fr objectForKey:@"height"] doubleValue] + 70;
    content.position = CGPointMake(0, maxBottom > H ? (maxBottom - H) * k : 0);
    for (r = 0; r < (int)[rows count]; r++) {
        NSDictionary *row = [rows objectAtIndex:r];
        NSString *kind = [row objectForKey:@"kind"];
        NSArray *ls = [row objectForKey:@"layers"];
        int col = [[row objectForKey:@"col"] intValue], i;
        BOOL here = r == focusRow;
        if ([kind isEqual:@"tabs"]) {
            for (i = 0; i < (int)[ls count]; i++) {
                CATextLayer *t = [ls objectAtIndex:i];
                t.foregroundColor = i == season ? LMGrey(1, 1) : LMGrey(0.72, 1);
                t.backgroundColor = here && i == col ? LMGrey(1, 0.16) : NULL;
                if (i == season) {
                    CGRect f = t.frame;
                    ((CALayer *)[row objectForKey:@"under"]).frame = CGRectMake(f.origin.x + 8 * k, f.origin.y - 8 * k, f.size.width - 16 * k, 4 * k);
                }
            }
            {   /* slide the tabs so the focused (or current) season shows */
                CALayer *strip = [row objectForKey:@"tabstrip"];
                int showTab = here ? col : season;
                double clipW = [[row objectForKey:@"clipW"] doubleValue], off = -strip.position.x;
                if (showTab < (int)[ls count]) {
                    CGRect f = ((CALayer *)[ls objectAtIndex:showTab]).frame;
                    if (f.origin.x + f.size.width - off > clipW)
                        off = f.origin.x + f.size.width - clipW;
                    if (f.origin.x - off < 0)
                        off = f.origin.x;
                    strip.position = CGPointMake(-off, strip.position.y);
                }
            }
        } else if ([row objectForKey:@"strip"]) {
            CALayer *strip = [row objectForKey:@"strip"];
            BOOL ep = [kind isEqual:@"episodes"];
            NSArray *dims = [row objectForKey:@"dims"];
            /* the strip keeps the focused card in view: from the left edge once it has moved */
            strip.position = CGPointMake(LEFT * k - MAX(0, col - (ep ? 2 : 0)) * [[row objectForKey:@"step"] doubleValue], strip.position.y);
            for (i = 0; i < (int)[ls count]; i++) {
                CALayer *c = [ls objectAtIndex:i];
                BOOL on = here && i == col, lit = ep ? i == col : YES;
                c.borderWidth = on ? 5 * k : 0;
                c.borderColor = LMGrey(1, 1);
                c.zPosition = on ? 2 : 0;
                c.opacity = lit ? 1.0f : 0.4f;            /* leaf layers: fading them is fine */
                if (i < (int)[dims count])
                    ((CALayer *)[dims objectAtIndex:i]).opacity = lit ? 1.0f : 0.45f;
            }
        }
    }
    [self layoutButtons];
    [CATransaction commit];
    [self setHero];
    [self fillChips];
    if (isTV) {
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(restedOnEpisode) object:nil];
        [self performSelector:@selector(restedOnEpisode) withObject:nil afterDelay:animate ? 0.4 : 0.05];
    }
    {   /* the art on the right: the show's or the movie's */
        LMEntry *a = isTV ? show : movie;
        if (a && a != heroFor) {
            NSImage *img;
            [heroFor release];
            heroFor = [a retain];
            if ((img = [[LMArt shared] hero:[a fanartPath] client:[[a server] client] for:self selector:@selector(gotHero:)]))
                [self gotHero:img];
        }
    }
}

/* the focused episode's full details (streams, director, cast) once the focus rests */
- (void)restedOnEpisode
{
    LMEntry *e = [self focusedIn:@"episodes"];
    NSString *key = [[e item] ratingKey];
    if (!key || [full objectForKey:key])
        return;
    [library loadPage:[NSString stringWithFormat:@"/library/metadata/%@", key] query:nil server:[e server] start:0 count:1
                  tag:[NSArray arrayWithObjects:[NSNumber numberWithInt:generation], key, nil] for:self selector:@selector(gotFull:)];
}

- (void)gotFull:(NSDictionary *)r
{
    NSArray *tag = [r objectForKey:@"tag"], *en = [r objectForKey:@"entries"];
    NSMutableDictionary *cast;
    double top;
    if ([[tag objectAtIndex:0] intValue] != generation || ![en count])
        return;
    [full setObject:[en objectAtIndex:0] forKey:[tag objectAtIndex:1]];
    if (![[[[self focusedIn:@"episodes"] item] ratingKey] isEqual:[tag objectAtIndex:1]])
        return;
    /* the credits row is this episode's */
    cast = [self row:@"cast"];
    top = cast ? [[cast objectForKey:@"top"] doubleValue] : [[[self row:@"chips"] objectForKey:@"top"] doubleValue] + 36 + 46;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    if (cast) {
        [[cast objectForKey:@"layer"] removeFromSuperlayer];
        [rows removeObject:cast];
    }
    if ([[self castOf:[en objectAtIndex:0]] count]) {
        NSMutableDictionary *c = [self buildStrip:@"cast" items:[self castOf:[en objectAtIndex:0]] top:top title:@"Credits"];
        [rows addObject:c];
        [content addSublayer:[c objectForKey:@"layer"]];
    }
    [CATransaction commit];
    {   /* the buttons follow the episode (Resume, watched) */
        NSMutableDictionary *b = [self row:@"buttons"];
        [b setObject:[self buttonItems] forKey:@"items"];
    }
    [self showFocus:NO];
}

- (void)gotHero:(NSImage *)img
{
    CALayer *to = frontIsA ? backB : backA, *from = frontIsA ? backA : backB;
    CGImageRef cg = LMCardImage(img, (int)[img size].width, (int)[img size].height, 0);
    if (!cg)
        return;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    to.contents = (id)cg;
    [CATransaction commit];
    CGImageRelease(cg);
    [CATransaction begin];
    [CATransaction setValue:[NSNumber numberWithFloat:0.5f] forKey:kCATransactionAnimationDuration];
    to.opacity = 1;
    from.opacity = 0;
    [CATransaction commit];
    frontIsA = !frontIsA;
}

/* ---- doing things ---- */

- (void)scrobble:(NSArray *)a        /* worker: [entry, "watch"|"unwatch"] */
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    LMEntry *e = [a objectAtIndex:0];
    [[[e server] client] request:@"GET" path:[[a objectAtIndex:1] isEqual:@"watch"] ? @"/:/scrobble" : @"/:/unscrobble"
                            query:[NSDictionary dictionaryWithObjectsAndKeys:[[e item] ratingKey], @"key",
                                   @"com.plexapp.plugins.library", @"identifier", nil]];
    [self performSelectorOnMainThread:@selector(reload) withObject:nil waitUntilDone:NO];
    [pool release];
}

- (void)reload
{
    LMEntry *e = [self focusedIn:@"episodes"];
    if (isTV && e) {          /* the same season, the same episode */
        [wantEpisode release];
        wantEpisode = [[[e item] ratingKey] copy];
        [full removeObjectForKey:[[e item] ratingKey]];
        [self loadSeason:season];
    } else if (entry) {
        [self showEntry:entry];
    }
}

- (LMEntry *)trailerOf:(LMEntry *)e
{
    NSEnumerator *en = [[self extrasOf:e] objectEnumerator];
    LMEntry *x;
    while ((x = [en nextObject]))
        if ([[[x item] string:@"subtype"] isEqual:@"trailer"])
            return x;
    return nil;
}

- (void)openMore
{
    LMEntry *s = [self subject];
    NSMutableArray *m = [NSMutableArray array];
    int i, n;
    double W = [self bounds].size.width, H = [self bounds].size.height, bw = 520 * k, bh = 52 * k, y;
    if ([self trailerOf:isTV ? show : movie])
        [m addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Play Trailer", @"title", @"trailer", @"do", nil]];
    [m addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Audio & Subtitles", @"title", @"subs", @"do", nil]];
    [m addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Settings", @"title", @"settings", @"do", nil]];
    if (isTV && season < (int)[seasons count]) {
        PKItem *sit = [[seasons objectAtIndex:season] item];
        BOOL allSeen = [sit integer:@"leafCount"] > 0 && [sit integer:@"viewedLeafCount"] >= [sit integer:@"leafCount"];
        [m addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Shuffle Season", @"title", @"shuffle", @"do", nil]];
        [m addObject:[NSDictionary dictionaryWithObjectsAndKeys:allSeen ? @"Mark Season Unwatched" : @"Mark Season Watched", @"title",
                      allSeen ? @"seasonUnwatch" : @"seasonWatch", @"do", nil]];
        [m addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Add Show to Watchlist", @"title", @"watchlist", @"do", nil]];
    } else {
        [m addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Add to Watchlist", @"title", @"watchlist", @"do", nil]];
    }
    [m addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Watch Together", @"title", @"together", @"do", nil]];
    [m addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Report Issue", @"title", @"report", @"do", nil]];
    [moreItems setArray:m];
    moreFocus = 0;
    moreOpen = YES;
    n = MIN(MORE_MAX, (int)[m count]);
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    moreTitle.string = isTV ? [show title] : [s title];
    moreSub.string = isTV ? [NSString stringWithFormat:@"S%d • E%d", [[s item] parentIndex], [[s item] index]] : @"";
    for (i = 0; i < MORE_MAX; i++) {
        CALayer *bg = [[moreButtons objectAtIndex:i] objectAtIndex:0];
        CATextLayer *t = [[moreButtons objectAtIndex:i] objectAtIndex:1];
        bg.hidden = i >= n;
        t.hidden = i >= n;
        if (i < n) {
            y = H - (270 + i * 64) * k - bh;
            bg.frame = CGRectMake((W - bw) / 2, y, bw, bh);
            t.string = [[m objectAtIndex:i] objectForKey:@"title"];
            t.frame = CGRectMake((W - bw) / 2, y, bw, bh);
            t.foregroundColor = LMGrey(i == 0 ? 0.08 : 0.95, 1);
        }
    }
    moreHighlight.frame = ((CALayer *)[[moreButtons objectAtIndex:0] objectAtIndex:0]).frame;
    moreLayer.hidden = NO;
    [CATransaction commit];
}

- (void)moveMore:(int)d
{
    int n = MIN(MORE_MAX, (int)[moreItems count]), i;
    moreFocus = MAX(0, MIN(n - 1, moreFocus + d));
    [CATransaction begin];
    [CATransaction setValue:[NSNumber numberWithFloat:0.12f] forKey:kCATransactionAnimationDuration];
    moreHighlight.frame = ((CALayer *)[[moreButtons objectAtIndex:moreFocus] objectAtIndex:0]).frame;
    for (i = 0; i < n; i++)
        ((CATextLayer *)[[moreButtons objectAtIndex:i] objectAtIndex:1]).foregroundColor = LMGrey(i == moreFocus ? 0.08 : 0.95, 1);
    [CATransaction commit];
}

- (void)closeMore
{
    moreOpen = NO;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    moreLayer.hidden = YES;
    [CATransaction commit];
}

- (void)chooseMore
{
    NSString *what = [[moreItems objectAtIndex:moreFocus] objectForKey:@"do"];
    [self closeMore];
    if ([what isEqual:@"trailer"]) {
        LMEntry *t = [self trailerOf:isTV ? show : movie];
        if (t && [delegate respondsToSelector:@selector(detailPlay:fromStart:)])
            [delegate detailPlay:t fromStart:YES];
    } else if ([what isEqual:@"seasonWatch"] || [what isEqual:@"seasonUnwatch"]) {
        [self note:[what isEqual:@"seasonWatch"] ? @"Season marked as watched" : @"Season marked as unwatched"];
        [NSThread detachNewThreadSelector:@selector(scrobble:) toTarget:self
                               withObject:[NSArray arrayWithObjects:[seasons objectAtIndex:season],
                                           [what isEqual:@"seasonWatch"] ? @"watch" : @"unwatch", nil]];
    } else if ([what isEqual:@"subs"]) {
        if ([self subject] && [delegate respondsToSelector:@selector(detailTracks:)])
            [delegate detailTracks:[self subject]];
    } else if ([what isEqual:@"shuffle"]) {
        if (season < (int)[seasons count] && [delegate respondsToSelector:@selector(detailShuffle:)])
            [delegate detailShuffle:[seasons objectAtIndex:season]];
    } else if ([what isEqual:@"settings"]) {
        if ([delegate respondsToSelector:@selector(showSettings:)])
            [delegate showSettings:0];
    } else if ([what isEqual:@"watchlist"] && [delegate respondsToSelector:@selector(detailWatchlist:)]) {
        [delegate detailWatchlist:isTV ? show : movie];
    } else if ([what isEqual:@"report"] && [self subject] && [delegate respondsToSelector:@selector(detailReport:)]) {
        [delegate detailReport:[self subject]];
    } else if ([what isEqual:@"together"] && [self subject] && [delegate respondsToSelector:@selector(detailTogether:)]) {
        [delegate detailTogether:[self subject]];
    } else {
        [self note:@"This Plex online feature arrives in a later build"];
    }
}

- (void)activate
{
    NSDictionary *row = focusRow < (int)[rows count] ? [rows objectAtIndex:focusRow] : nil;
    NSString *kind = [row objectForKey:@"kind"];
    int col = [[row objectForKey:@"col"] intValue];
    if ([kind isEqual:@"tabs"]) {
        if (col != season)
            [self loadSeason:col];
        return;
    }
    if ([kind isEqual:@"episodes"]) {      /* Return on an episode: play it (resume if started) */
        LMEntry *e = [self subject];
        if (e && [delegate respondsToSelector:@selector(detailPlay:fromStart:)])
            [delegate detailPlay:e fromStart:[e progress] <= 0.01];
        return;
    }
    if ([kind isEqual:@"buttons"]) {
        NSString *what = [[[row objectForKey:@"items"] objectAtIndex:col] objectForKey:@"do"];
        LMEntry *s = [self subject];
        if ([what isEqual:@"play"] || [what isEqual:@"resume"] || [what isEqual:@"start"]) {
            if (s && [delegate respondsToSelector:@selector(detailPlay:fromStart:)])
                [delegate detailPlay:s fromStart:![what isEqual:@"resume"]];
        } else if ([what isEqual:@"watch"] || [what isEqual:@"unwatch"]) {
            [self note:[what isEqual:@"watch"] ? @"Marked as watched" : @"Marked as unwatched"];
            [NSThread detachNewThreadSelector:@selector(scrobble:) toTarget:self withObject:[NSArray arrayWithObjects:s, what, nil]];
        } else if ([what isEqual:@"more"]) {
            [self openMore];
        } else if ([what isEqual:@"watchlist"] && s && [delegate respondsToSelector:@selector(detailWatchlist:)]) {
            [delegate detailWatchlist:s];
        } else if ([what isEqual:@"share"] && [delegate respondsToSelector:@selector(detailShare:)]) {
            [delegate detailShare:isTV ? show : movie];
        } else {
            [self note:@"This Plex online feature arrives in a later build"];
        }
        return;
    }
    if ([kind isEqual:@"cast"]) {       /* everything in this library with that person */
        NSDictionary *p = [[row objectForKey:@"items"] objectAtIndex:col];
        LMEntry *base = isTV ? show : movie;
        NSString *sec = [[base item] string:@"librarySectionID"], *fid = str([p objectForKey:@"id"]);
        if (sec && fid && [delegate respondsToSelector:@selector(detailOpenList:path:query:server:)])
            [delegate detailOpenList:[NSString stringWithFormat:@"With %@", str([p objectForKey:@"tag"])]
                                path:[NSString stringWithFormat:@"/library/sections/%@/all", sec]
                               query:[NSDictionary dictionaryWithObjectsAndKeys:fid, @"actor", isTV ? @"2" : @"1", @"type", nil]
                              server:[base server]];
        return;
    }
    if ([kind isEqual:@"extras"]) {
        LMEntry *x = [[row objectForKey:@"items"] objectAtIndex:col];
        if ([delegate respondsToSelector:@selector(detailPlay:fromStart:)])
            [delegate detailPlay:x fromStart:YES];
    }
}

- (int)countIn:(NSDictionary *)row
{
    return (int)[[row objectForKey:@"items"] count];
}

/* rows that take the focus (the chips don't) */
- (int)nextRow:(int)from by:(int)d
{
    int r = from + d;
    while (r >= 0 && r < (int)[rows count] && [[[rows objectAtIndex:r] objectForKey:@"kind"] isEqual:@"chips"])
        r += d;
    return r >= 0 && r < (int)[rows count] ? r : from;
}

- (BOOL)performAction:(LMAction)a
{
    NSMutableDictionary *row = focusRow < (int)[rows count] ? [rows objectAtIndex:focusRow] : nil;
    int col = [[row objectForKey:@"col"] intValue], n = [self countIn:row];
    if (moreOpen) {
        if (a == LMActUp) [self moveMore:-1];
        else if (a == LMActDown) [self moveMore:1];
        else if (a == LMActSelect) [self chooseMore];
        else if (a == LMActBack || a == LMActMenu) [self closeMore];
        return YES;
    }
    switch (a) {
    case LMActLeft:
        if (col == 0)
            return NO;                  /* the edge: the rail takes it */
        [row setObject:[NSNumber numberWithInt:col - 1] forKey:@"col"];
        [self showFocus:YES];
        return YES;
    case LMActRight:
        if (col < n - 1) {
            [row setObject:[NSNumber numberWithInt:col + 1] forKey:@"col"];
            [self showFocus:YES];
        }
        return YES;
    case LMActUp:
        focusRow = [self nextRow:focusRow by:-1];
        [self showFocus:YES];
        return YES;
    case LMActDown:
        focusRow = [self nextRow:focusRow by:1];
        [self showFocus:YES];
        return YES;
    case LMActSelect:
        [self activate];
        return YES;
    case LMActMenu:
        [self openMore];
        return YES;
    case LMActPlayPause: {
        LMEntry *s = [self subject];
        if (s && [delegate respondsToSelector:@selector(detailPlay:fromStart:)])
            [delegate detailPlay:s fromStart:[s progress] <= 0.01];
        return YES;
    }
    case LMActBack:
        [self stopTheme];
        if ([delegate respondsToSelector:@selector(detailBack)])
            [delegate detailBack];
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

/* ---- theme music: fades in on a show's page, out when you leave it ---- */

- (void)themeThread:(NSArray *)a          /* worker: [url path, server, show key] */
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    LMServer *srv = [a objectAtIndex:1];
    PKHTTPResponse *r = PKHTTPPerform(@"GET", [[[srv client] baseURL] stringByAppendingString:[a objectAtIndex:0]],
                                      [[srv client] headers], nil, NULL);
    if ([r ok] && [[r data] length])
        [self performSelectorOnMainThread:@selector(gotTheme:) withObject:[NSArray arrayWithObjects:[r data], [a objectAtIndex:2], nil]
                            waitUntilDone:NO];
    [pool release];
}

- (void)playTheme:(NSString *)path server:(LMServer *)srv show:(NSString *)showKey
{
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    id tm = [ud objectForKey:@"LMThemeMusic"];   /* Settings > Theme Music: "On" / "Off" (older: a BOOL) */
    if ([tm isEqual:@"Off"] || ([tm isKindOfClass:[NSNumber class]] && ![tm boolValue]))
        return;
    if (theme && [themeShow isEqual:showKey])
        return;
    [self stopTheme];
    [themeShow autorelease];
    themeShow = [showKey copy];
    [NSThread detachNewThreadSelector:@selector(themeThread:) toTarget:self
                           withObject:[NSArray arrayWithObjects:path, srv, showKey ? showKey : @"", nil]];
}

- (void)fadeStep:(NSTimer *)t
{
    float target = [[t userInfo] floatValue], v = [theme volume];
    v += target > v ? 0.03f : -0.05f;
    if ((target > 0 && v >= target) || (target == 0 && v <= 0)) {
        [fade invalidate];
        fade = nil;
        if (target == 0) {
            [theme stop];
            [theme release];
            theme = nil;
            return;
        }
        v = target;
    }
    [theme setVolume:v];
}

- (void)gotTheme:(NSArray *)a
{
    if (![[a objectAtIndex:1] isEqual:themeShow] || theme || [self isHidden])
        return;
    theme = [[NSSound alloc] initWithData:[a objectAtIndex:0]];
    if (!theme)
        return;
    [theme setVolume:0];
    [theme play];
    [fade invalidate];
    fade = [NSTimer scheduledTimerWithTimeInterval:0.1 target:self selector:@selector(fadeStep:)
                                          userInfo:[NSNumber numberWithFloat:THEME_VOL] repeats:YES];
}

- (void)stopTheme
{
    [themeShow release];
    themeShow = nil;
    if (!theme)
        return;
    [fade invalidate];
    fade = [NSTimer scheduledTimerWithTimeInterval:0.06 target:self selector:@selector(fadeStep:)
                                          userInfo:[NSNumber numberWithFloat:0] repeats:YES];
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

- (void)hideNote { noteLayer.opacity = 0; }
@end
