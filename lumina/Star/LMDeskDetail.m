#import "LMDeskDetail.h"
#import "LMDeskStyle.h"
#import "LMDeskMenu.h"
#import "LMLibrary.h"
#import "LMArt.h"
#import "LMDraw.h"
#import "PKItem.h"
#import "PKHTTP.h"

#define CRUMB_H   56.0
#define GAP       28.0
#define HEAD_H    46.0
#define ROW_PAD   26.0
#define CORNER    4.0
#define THEME_VOL 0.28f
#define BTN_H     42.0
#define PLAY_W    124.0

enum { KNone = 0, KBack, KPrev, KNext, KButton, KSubs, KCard, KArrow, KHBar, KThumb };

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

/* a picture arriving for a layer: only if the page is still the one that asked */
@interface LMDeskDetailLoader : NSObject {
@public
    CALayer *layer;
    int      w, h, gen;
    double   radius;
    id       owner;
}
- (void)got:(NSImage *)img;
@end

@implementation LMDeskDetailLoader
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

@interface LMDeskDetail (Private)
- (int)generation;
- (void)build;
- (void)layoutAll;
- (void)applyScroll;
- (void)applyRow:(int)ri;
- (void)fillHeader;
- (void)showHot;
- (void)showSelected;
- (void)loadSeason:(int)i;
- (void)restedOnEpisode;
- (void)hideNote;
- (void)gotHero:(NSImage *)img;
- (void)playTheme:(NSString *)path server:(LMServer *)srv show:(NSString *)showKey;
- (void)moreChose:(NSNumber *)n;
- (void)openMore;
- (void)doButton:(int)b;
- (void)playSubject:(BOOL)fromStart;
- (void)scrollRow:(int)ri by:(int)dir;
- (void)activateRow:(int)ri col:(int)c at:(NSPoint)p;
@end

@implementation LMDeskDetail

- (int)generation { return generation; }

- (id)initWithFrame:(NSRect)f
{
    if ((self = [super initWithFrame:f])) {
        full = [[NSMutableDictionary alloc] init];
        rows = [[NSMutableArray alloc] init];
        loaders = [[NSMutableArray alloc] init];
        chips = [[NSMutableArray alloc] init];
        buttons = [[NSMutableArray alloc] init];
        infoLabels = [[NSMutableArray alloc] init];
        infoValues = [[NSMutableArray alloc] init];
        hotRow = hotCol = hotButton = dragRow = -1;
        root = [[CALayer layer] retain];
        root.frame = CGRectMake(0, 0, f.size.width, f.size.height);
        root.backgroundColor = LMDeskPage();
        back = [CALayer layer];                      /* the fanart, fixed behind the page */
        back.anchorPoint = CGPointMake(0, 0);
        back.contentsGravity = kCAGravityResizeAspectFill;
        [root addSublayer:back];
        backDim = [CALayer layer];
        backDim.anchorPoint = CGPointMake(0, 0);
        backDim.backgroundColor = LMGrey(0.1, 0.84);
        [root addSublayer:backDim];
        ct = [CALayer layer];
        ct.anchorPoint = CGPointMake(0, 0);
        [root addSublayer:ct];
        topBg = [CALayer layer];                     /* the crumb strip: the page scrolls under it */
        topBg.anchorPoint = CGPointMake(0, 0);
        topBg.backgroundColor = LMGrey(0.1, 0.97);
        topBg.zPosition = 3;
        [root addSublayer:topBg];
        crumbL = LMDeskLabel(17, YES, 0.97);
        crumbL.zPosition = 4;
        [root addSublayer:crumbL];
        crumbSubL = LMDeskLabel(12, NO, 0.6);
        crumbSubL.zPosition = 4;
        [root addSublayer:crumbSubL];
        {   /* round chevron buttons, centred by geometry */
            CALayer *bs[3];
            int bi;
            bs[0] = backBtn = [CALayer layer];
            bs[1] = prevBtn = [CALayer layer];
            bs[2] = nextBtn = [CALayer layer];
            for (bi = 0; bi < 3; bi++) {
                CGImageRef im = LMDeskArrowButton(32, bi == 2, bi == 0 ? 0.16 : 0.12);
                bs[bi].anchorPoint = CGPointMake(0, 0);
                bs[bi].contents = (id)im;
                bs[bi].zPosition = 4;
                if (im) CGImageRelease(im);
                [root addSublayer:bs[bi]];
            }
        }
        imgL = [CALayer layer];
        imgL.anchorPoint = CGPointMake(0, 0);
        [ct addSublayer:imgL];
        captionL = LMDeskLabel(13, NO, 0.7);
        captionL.alignmentMode = kCAAlignmentCenter;
        [ct addSublayer:captionL];
        titleL = LMDeskLabel(30, YES, 0.98);
        [ct addSublayer:titleL];
        epL = LMDeskLabel(20, YES, 0.95);
        [ct addSublayer:epL];
        metaL = LMDeskLabel(14, NO, 0.72);
        [ct addSublayer:metaL];
        ratingL = LMDeskLabel(14, NO, 0.72);
        [ct addSublayer:ratingL];
        summaryL = LMDeskLabel(15, NO, 0.9);
        summaryL.wrapped = YES;
        summaryL.truncationMode = kCATruncationEnd;
        [ct addSublayer:summaryL];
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
    [root release]; [full release]; [rows release]; [loaders release]; [chips release]; [buttons release];
    [infoLabels release]; [infoValues release]; [moreItems release]; [tracking release];
    [entry release]; [show release]; [movie release]; [heroFor release]; [seasons release]; [episodes release];
    [wantEpisode release]; [themeShow release]; [theme release]; [library release];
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
    if (entry)
        [self layoutAll];
}

/* ---- the data (the HTPC page's logic) ---- */

- (void)clear
{
    NSEnumerator *e = [rows objectEnumerator];
    NSDictionary *r;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    while ((r = [e nextObject]))
        [[r objectForKey:@"layer"] removeFromSuperlayer];
    [rows removeAllObjects];
    [CATransaction commit];
    [loaders removeAllObjects];
    hotRow = hotCol = hotButton = -1;
}

- (void)showEntry:(LMEntry *)e
{
    NSString *t = [[e item] typeName], *showKey, *seasonKey = nil;
    generation++;
    [menu close];
    [self clear];
    [entry autorelease];
    entry = [e retain];
    [show release]; show = nil;
    [movie release]; movie = nil;
    [seasons release]; seasons = nil;
    [episodes release]; episodes = nil;
    [wantEpisode release]; wantEpisode = nil;
    isTV = [t isEqual:@"episode"] || [t isEqual:@"season"] || [t isEqual:@"show"];
    epIndex = 0;
    scrollY = 0;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    titleL.string = [e title];
    epL.string = @"";
    metaL.string = @"";
    ratingL.string = @"";
    summaryL.string = @"";
    captionL.string = @"";
    imgL.contents = nil;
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
    if (!wantEpisode) {                              /* a show: the next episode to watch, from On Deck */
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
    for (i = 0; i < (int)[ss count] && pick < 0; i++) {          /* else the first not yet watched */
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
    int i, pick = -1;
    if ([[tag objectAtIndex:0] intValue] != generation || [[tag objectAtIndex:1] intValue] != season)
        return;
    [episodes release];
    episodes = [[r objectForKey:@"entries"] retain];
    for (i = 0; i < (int)[episodes count] && pick < 0; i++)         /* the episode to start on */
        if ([[[[episodes objectAtIndex:i] item] ratingKey] isEqual:wantEpisode])
            pick = i;
    for (i = 0; i < (int)[episodes count] && pick < 0; i++)
        if ([[[episodes objectAtIndex:i] item] viewCount] == 0 || [[episodes objectAtIndex:i] progress] > 0.01)
            pick = i;
    epIndex = MAX(0, pick);
    [self build];
}

/* the item the buttons, text and info are about */
- (LMEntry *)subject
{
    LMEntry *e = isTV ? (epIndex < (int)[episodes count] ? [episodes objectAtIndex:epIndex] : nil) : movie;
    LMEntry *f = e ? [full objectForKey:[[e item] ratingKey]] : nil;
    return f ? f : e;
}

- (void)restedOnEpisode
{
    LMEntry *e = epIndex < (int)[episodes count] ? [episodes objectAtIndex:epIndex] : nil;
    NSString *key = [[e item] ratingKey];
    if (!key || [full objectForKey:key])
        return;
    [library loadPage:[NSString stringWithFormat:@"/library/metadata/%@", key] query:nil server:[e server] start:0 count:1
                  tag:[NSArray arrayWithObjects:[NSNumber numberWithInt:generation], key, nil] for:self selector:@selector(gotFull:)];
}

- (void)gotFull:(NSDictionary *)r
{
    NSArray *tag = [r objectForKey:@"tag"], *en = [r objectForKey:@"entries"];
    if ([[tag objectAtIndex:0] intValue] != generation || ![en count])
        return;
    [full setObject:[en objectAtIndex:0] forKey:[tag objectAtIndex:1]];
    if (![[[[self subject] item] ratingKey] isEqual:[tag objectAtIndex:1]])
        return;
    [self build];                                     /* this episode's credits and streams */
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

- (LMEntry *)trailerOf:(LMEntry *)e
{
    NSEnumerator *en = [[self extrasOf:e] objectEnumerator];
    LMEntry *x;
    while ((x = [en nextObject]))
        if ([[[x item] string:@"subtype"] isEqual:@"trailer"])
            return x;
    return nil;
}

/* ---- the rows ---- */

- (void)addLoader:(CALayer *)l path:(NSString *)path client:(PKClient *)c w:(int)w h:(int)h radius:(double)r
{
    LMDeskDetailLoader *ld = [[[LMDeskDetailLoader alloc] init] autorelease];
    NSImage *img;
    ld->layer = [l retain];
    ld->w = w;
    ld->h = h;
    ld->radius = r;
    ld->gen = generation;
    ld->owner = self;
    [loaders addObject:ld];
    if (path && (img = [[LMArt shared] image:path client:c width:w height:h for:ld selector:@selector(got:)]))
        [ld got:img];
}

/* a row of cards: kind = seasons | episodes | cast | extras */
- (NSMutableDictionary *)buildRow:(NSString *)kind items:(NSArray *)items title:(NSString *)title
{
    BOOL faces = [kind isEqual:@"cast"], posters = [kind isEqual:@"seasons"];
    double cw = faces ? 124 : (posters ? 146 : 260), ch = faces ? 124 : (posters ? 219 : 146), textH = faces ? 46 : (posters ? 44 : 44);
    CALayer *rl = [CALayer layer], *strip = [CALayer layer], *aL = [CALayer layer], *aR = [CALayer layer], *tr = [CALayer layer], *th = [CALayer layer];
    CATextLayer *head = LMDeskLabel(22, YES, 0.97);
    NSMutableArray *groups = [NSMutableArray array];
    NSMutableDictionary *row = [NSMutableDictionary dictionaryWithObjectsAndKeys:kind, @"kind", items, @"items", nil];
    int i;
    rl.anchorPoint = CGPointMake(0, 0);
    head.string = title;
    [rl addSublayer:head];
    strip.anchorPoint = CGPointMake(0, 0);
    [rl addSublayer:strip];
    for (i = 0; i < (int)[items count]; i++) {
        id it = [items objectAtIndex:i];
        CALayer *g = [CALayer layer], *poster = [CALayer layer];
        CATextLayer *l1 = LMDeskLabel(14, NO, 0.95), *l2 = LMDeskLabel(13, NO, 0.6);
        NSString *a = nil, *b = nil;
        g.anchorPoint = CGPointMake(0, 0);
        g.frame = CGRectMake(i * (cw + GAP), 0, cw, ch + textH);
        poster.anchorPoint = CGPointMake(0, 0);
        poster.frame = CGRectMake(0, textH, cw, ch);
        if (faces) {
            CGImageRef ph = LMPlaceholderImage(@"", (int)cw, (int)ch, cw / 2, 1.0);
            poster.contents = (id)ph;
            if (ph) CGImageRelease(ph);
            a = str([it objectForKey:@"tag"]);
            b = str([it objectForKey:@"role"]);
            l1.alignmentMode = kCAAlignmentCenter;
            l2.alignmentMode = kCAAlignmentCenter;
            [self addLoader:poster path:str([it objectForKey:@"thumb"]) client:[[(show ? show : movie) server] client] w:(int)cw h:(int)ch radius:cw / 2];
        } else {
            LMEntry *en = it;
            PKItem *p = [en item];
            CGImageRef ph = LMPlaceholderImage([en title], (int)cw, (int)ch, CORNER, 1.0);
            double prog = [en progress];
            poster.contents = (id)ph;
            if (ph) CGImageRelease(ph);
            if ([kind isEqual:@"episodes"]) {
                BOOL watched = [p viewCount] > 0 && prog <= 0.01;
                a = [NSString stringWithFormat:@"%d. %@", [p index], [p title] ? [p title] : @""];
                b = niceDate([p string:@"originallyAvailableAt"]);
                if ([p number:@"duration"] > 0)
                    b = [NSString stringWithFormat:@"%@%@%d min", b ? b : @"", b ? @"  \u00b7  " : @"", (int)([p number:@"duration"] / 60000.0 + 0.5)];
                if (watched) {
                    CGImageRef bi = LMBadgeImage(nil, 26, 1.0);
                    CALayer *badge = [CALayer layer];
                    badge.anchorPoint = CGPointMake(1, 1);
                    badge.bounds = CGRectMake(0, 0, CGImageGetWidth(bi), CGImageGetHeight(bi));
                    badge.position = CGPointMake(cw, textH + ch);
                    badge.contents = (id)bi;
                    CGImageRelease(bi);
                    [g addSublayer:poster];
                    [g addSublayer:badge];
                    poster = nil;
                }
                if (prog > 0.01) {
                    CALayer *track = [CALayer layer], *bar = [CALayer layer];
                    track.anchorPoint = CGPointMake(0, 0);
                    bar.anchorPoint = CGPointMake(0, 0);
                    track.frame = CGRectMake(0, textH, cw, 4);
                    track.backgroundColor = LMGrey(0, 0.55);
                    bar.frame = CGRectMake(0, textH, cw * MIN(1, prog), 4);
                    bar.backgroundColor = LMDeskGold();
                    if (poster) [g addSublayer:poster];
                    poster = nil;
                    [g addSublayer:track];
                    [g addSublayer:bar];
                }
                [self addLoader:(poster ? poster : [[g sublayers] objectAtIndex:0]) path:[p thumb] client:[[en server] client] w:(int)cw h:(int)ch radius:CORNER];
            } else if (posters) {
                long long unwatched = [p integer:@"leafCount"] - [p integer:@"viewedLeafCount"];
                a = [p title];
                b = [p integer:@"leafCount"] > 0 ? [NSString stringWithFormat:@"%lld episode%@", [p integer:@"leafCount"], [p integer:@"leafCount"] == 1 ? @"" : @"s"] : nil;
                if (unwatched > 0 && [p integer:@"leafCount"] > 0) {
                    CGImageRef bi = LMBadgeImage([NSString stringWithFormat:@"%lld", unwatched], 26, 1.0);
                    CALayer *badge = [CALayer layer];
                    badge.anchorPoint = CGPointMake(1, 1);
                    badge.bounds = CGRectMake(0, 0, CGImageGetWidth(bi), CGImageGetHeight(bi));
                    badge.position = CGPointMake(cw, textH + ch);
                    badge.contents = (id)bi;
                    CGImageRelease(bi);
                    [g addSublayer:poster];
                    [g addSublayer:badge];
                    [self addLoader:poster path:[en posterPath] client:[[en server] client] w:(int)cw h:(int)ch radius:CORNER];
                    poster = nil;
                } else
                    [self addLoader:poster path:[en posterPath] client:[[en server] client] w:(int)cw h:(int)ch radius:CORNER];
            } else {                                    /* extras */
                a = [p title];
                [self addLoader:poster path:[p thumb] client:[[en server] client] w:(int)cw h:(int)ch radius:CORNER];
            }
        }
        if (poster)
            [g addSublayer:poster];
        if ([a length]) {
            l1.string = a;
            l1.frame = CGRectMake(0, textH - 21, cw, 19);
            [g addSublayer:l1];
        }
        if ([b length]) {
            l2.string = b;
            l2.frame = CGRectMake(0, textH - 39, cw, 17);
            [g addSublayer:l2];
        }
        [strip addSublayer:g];
        [groups addObject:g];
    }
    aL.anchorPoint = CGPointMake(0, 0);
    aR.anchorPoint = CGPointMake(0, 0);
    {
        CGImageRef il = LMArrowImage(24, NO), ir = LMArrowImage(24, YES);
        aL.contents = (id)il;
        aR.contents = (id)ir;
        if (il) CGImageRelease(il);
        if (ir) CGImageRelease(ir);
    }
    aL.hidden = aR.hidden = YES;
    [rl addSublayer:aL];
    [rl addSublayer:aR];
    tr.anchorPoint = CGPointMake(0, 0);
    th.anchorPoint = CGPointMake(0, 0);
    tr.backgroundColor = LMGrey(1, 0.10);
    tr.cornerRadius = 4;
    th.backgroundColor = LMGrey(1, 0.34);
    th.cornerRadius = 4;
    tr.hidden = th.hidden = YES;
    [rl addSublayer:tr];
    [rl addSublayer:th];
    [row setObject:rl forKey:@"layer"];
    [row setObject:strip forKey:@"strip"];
    [row setObject:head forKey:@"head"];
    [row setObject:groups forKey:@"groups"];
    [row setObject:aL forKey:@"arrowL"];
    [row setObject:aR forKey:@"arrowR"];
    [row setObject:tr forKey:@"hTrack"];
    [row setObject:th forKey:@"hThumb"];
    [row setObject:[NSNumber numberWithInt:0] forKey:@"first"];
    [row setObject:[NSNumber numberWithDouble:cw] forKey:@"cw"];
    [row setObject:[NSNumber numberWithDouble:ch] forKey:@"ch"];
    [row setObject:[NSNumber numberWithDouble:textH] forKey:@"textH"];
    [row setObject:[NSNumber numberWithDouble:HEAD_H + ch + textH + ROW_PAD] forKey:@"height"];
    return row;
}

- (void)build
{
    LMEntry *s;
    int i;
    NSMutableArray *old = [NSMutableArray array];
    for (i = 0; i < (int)[rows count]; i++)                       /* keep each row's place across a rebuild */
        [old addObject:[[rows objectAtIndex:i] objectForKey:@"first"]];
    [self clear];
    s = [self subject];
    if (isTV) {
        if ([seasons count] > 0)
            [rows addObject:[self buildRow:@"seasons" items:seasons title:@"Seasons"]];
        if ([episodes count])
            [rows addObject:[self buildRow:@"episodes" items:episodes title:[NSString stringWithFormat:@"Season %d", season < (int)[seasons count] ? (int)[[[seasons objectAtIndex:season] item] index] : 1]]];
        if (s && [[self castOf:s] count])
            [rows addObject:[self buildRow:@"cast" items:[self castOf:s] title:@"Cast & Crew"]];
        if ([[self extrasOf:show] count])
            [rows addObject:[self buildRow:@"extras" items:[self extrasOf:show] title:@"Extras"]];
    } else {
        if ([[self castOf:movie] count])
            [rows addObject:[self buildRow:@"cast" items:[self castOf:movie] title:@"Cast & Crew"]];
        if ([[self extrasOf:movie] count])
            [rows addObject:[self buildRow:@"extras" items:[self extrasOf:movie] title:@"Extras"]];
    }
    for (i = 0; i < (int)[rows count] && i < (int)[old count]; i++)
        if ([[[rows objectAtIndex:i] objectForKey:@"kind"] isEqual:@"cast"] == NO)
            [[rows objectAtIndex:i] setObject:[old objectAtIndex:i] forKey:@"first"];
    {
        NSEnumerator *e = [rows objectEnumerator];
        NSDictionary *r;
        [CATransaction begin];
        [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
        while ((r = [e nextObject]))
            [ct addSublayer:[r objectForKey:@"layer"]];
        [CATransaction commit];
    }
    [self fillHeader];
    [self layoutAll];
    [self showSelected];
    if (isTV && ![full objectForKey:[[[self subject] item] ratingKey]])
        [self restedOnEpisode];
}

/* ---- the text and the pictures ---- */

- (double)W { return [self bounds].size.width; }
- (double)imgW { return isTV ? 240 : 200; }
- (double)imgH { return isTV ? 135 : 300; }
- (double)textX { return DK_LEFT + [self imgW] + 40; }
- (double)contentTop { return DK_BAR_H + CRUMB_H; }
- (double)viewportH { return [self bounds].size.height - [self contentTop]; }
- (double)maxScroll { return MAX(0, totalH - [self viewportH]); }

/* the first row's top (top-down, from the content top) */
- (double)rowsTop { return bodyH; }

- (void)fillHeader
{
    LMEntry *s = [self subject];
    PKItem *it = [s item];
    NSMutableArray *meta = [NSMutableArray array], *rate = [NSMutableArray array], *infoL = [NSMutableArray array], *infoV = [NSMutableArray array];
    NSString *cr, *d;
    int mins = (int)([it number:@"duration"] / 60000.0 + 0.5), i;
    double left = [it number:@"duration"] - [it number:@"viewOffset"], crit = [it number:@"rating"], aud = [it number:@"audienceRating"];
    LMEntry *basis = isTV ? show : movie;
    CALayer *l;
    if (!s)
        return;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    titleL.string = isTV ? ([show title] ? [show title] : [entry title]) : ([it title] ? [it title] : @"");
    epL.string = isTV ? [it title] : @"";
    epL.hidden = !isTV;
    if (isTV) {
        [meta addObject:[NSString stringWithFormat:@"Season %d", [it parentIndex]]];
        [meta addObject:[NSString stringWithFormat:@"Episode %d", [it index]]];
    } else if ([it year])
        [meta addObject:[NSString stringWithFormat:@"%d", [it year]]];
    if ([s progress] > 0.01 && left > 60000)
        [meta addObject:[NSString stringWithFormat:@"%dmin left", (int)(left / 60000)]];
    if (!isTV && tags(it, @"Genre", 3))
        [meta addObject:tags(it, @"Genre", 3)];
    metaL.string = [meta componentsJoinedByString:@"   \u00b7   "];
    /* chips: content rating, date, length */
    while ((l = [chips lastObject])) {
        [l removeFromSuperlayer];
        [chips removeLastObject];
    }
    cr = str([[it dictionary] objectForKey:@"contentRating"]);
    d = isTV ? niceDate([it string:@"originallyAvailableAt"]) : nil;
    if (cr) {
        CATextLayer *c = LMPillText(12, YES, 0.97);
        c.string = cr;
        c.backgroundColor = LMGrey(1, 0.2);
        c.cornerRadius = 3;
        [ct addSublayer:c];
        [chips addObject:c];
    }
    if (d || mins > 0) {
        CATextLayer *c = LMDeskLabel(14, NO, 0.85);
        c.string = [NSString stringWithFormat:@"%@%@%@", d ? d : @"", d && mins > 0 ? @"   " : @"",
                    mins > 0 ? (mins >= 60 ? [NSString stringWithFormat:@"%dh %dmin", mins / 60, mins % 60] : [NSString stringWithFormat:@"%dmin", mins]) : @""];
        [ct addSublayer:c];
        [chips addObject:c];
    }
    if (crit > 0)
        [rate addObject:[[it string:@"ratingImage"] hasPrefix:@"rottentomatoes"] ? [NSString stringWithFormat:@"Critics %d%%", (int)(crit * 10 + 0.5)]
                                                                                 : [NSString stringWithFormat:@"Rating %.1f", crit]];
    if (aud > 0)
        [rate addObject:[[it string:@"audienceRatingImage"] hasPrefix:@"rottentomatoes"] ? [NSString stringWithFormat:@"Audience %d%%", (int)(aud * 10 + 0.5)]
                                                                                         : [NSString stringWithFormat:@"Audience %.1f", aud]];
    ratingL.string = [rate componentsJoinedByString:@"      "];
    summaryL.string = [it string:@"summary"] ? [it string:@"summary"] : ([[basis item] string:@"summary"] ? [[basis item] string:@"summary"] : @"");
    captionL.string = [s progress] > 0.01 && left > 60000 ? [NSString stringWithFormat:@"%dmin left", (int)(left / 60000)] : @"";
    /* the picture: an episode's still, else the poster */
    {
        PKClient *c = [[s server] client];
        CGImageRef ph = LMPlaceholderImage([s title], (int)[self imgW], (int)[self imgH], CORNER, 1.0);
        imgL.contents = (id)ph;
        if (ph) CGImageRelease(ph);
        [self addLoader:imgL path:isTV ? [[s item] thumb] : [s posterPath] client:c w:(int)[self imgW] h:(int)[self imgH] radius:CORNER];
    }
    /* the info grid: credits on the left, streams on the right */
    if (tags(it, @"Director", 2)) { [infoL addObject:@"Directed by"]; [infoV addObject:tags(it, @"Director", 2)]; }
    if (tags(it, @"Writer", 2)) { [infoL addObject:@"Written by"]; [infoV addObject:tags(it, @"Writer", 2)]; }
    if (!isTV && tags(it, @"Role", 3)) { [infoL addObject:@"Starring"]; [infoV addObject:tags(it, @"Role", 3)]; }
    {
        NSArray *media = [[it dictionary] objectForKey:@"Media"];
        if ([media isKindOfClass:[NSArray class]] && [media count]) {
            NSDictionary *m = [media objectAtIndex:0];
            NSString *res = str([m objectForKey:@"videoResolution"]), *vc = [str([m objectForKey:@"videoCodec"]) uppercaseString], *ac = [str([m objectForKey:@"audioCodec"]) uppercaseString];
            int ch = [[m objectForKey:@"audioChannels"] intValue];
            if (res)
                [infoL addObject:@"Video"],
                [infoV addObject:[NSString stringWithFormat:@"%@%@", [res isEqual:@"4k"] ? @"4K" : ([res isEqual:@"sd"] ? @"SD" : [res stringByAppendingString:@"p"]), vc ? [NSString stringWithFormat:@" (%@)", vc] : @""]];
            if (ac)
                [infoL addObject:@"Audio"],
                [infoV addObject:[NSString stringWithFormat:@"%@ %@", [ac isEqual:@"DCA"] ? @"DTS" : ac,
                                  ch == 1 ? @"1.0" : (ch == 2 ? @"2.0" : (ch == 6 ? @"5.1" : (ch == 8 ? @"7.1" : @"")))]];
            [infoL addObject:@"Subtitles"];
            [infoV addObject:@"Off \u25be"];
        }
    }
    while ((l = [infoLabels lastObject])) { [l removeFromSuperlayer]; [infoLabels removeLastObject]; }
    while ((l = [infoValues lastObject])) { [l removeFromSuperlayer]; [infoValues removeLastObject]; }
    for (i = 0; i < (int)[infoL count]; i++) {
        CATextLayer *a = LMDeskLabel(13, NO, 0.55), *b = LMDeskLabel(13, NO, 0.92);
        a.string = [infoL objectAtIndex:i];
        b.string = [infoV objectAtIndex:i];
        if ([[infoL objectAtIndex:i] isEqual:@"Subtitles"])
            b.foregroundColor = LMDeskGold();
        [ct addSublayer:a];
        [ct addSublayer:b];
        [infoLabels addObject:a];
        [infoValues addObject:b];
    }
    /* the buttons */
    while ((l = [buttons lastObject])) { [l removeFromSuperlayer]; [buttons removeLastObject]; }
    {
        BOOL watched = [it viewCount] > 0 && [s progress] <= 0.01;
        NSArray *defs = [NSArray arrayWithObjects:
            [NSDictionary dictionaryWithObjectsAndKeys:@"play", @"do", [s progress] > 0.01 ? @"Resume" : @"Play", @"title", nil],
            [NSDictionary dictionaryWithObjectsAndKeys:@"watchlist", @"do", @"bookmark", @"icon", nil],
            [NSDictionary dictionaryWithObjectsAndKeys:watched ? @"unwatch" : @"watch", @"do", @"check", @"icon", nil],
            [NSDictionary dictionaryWithObjectsAndKeys:@"share", @"do", @"share", @"icon", nil],
            [NSDictionary dictionaryWithObjectsAndKeys:@"more", @"do", @"dots", @"icon", nil], nil];
        for (i = 0; i < (int)[defs count]; i++) {
            NSDictionary *df = [defs objectAtIndex:i];
            CALayer *b = [CALayer layer];
            b.anchorPoint = CGPointMake(0, 0);
            if (i == 0) {
                CATextLayer *t = LMPillText(16, YES, 0.1);
                t.string = [df objectForKey:@"title"];
                t.backgroundColor = LMDeskGold();
                t.cornerRadius = 4;
                t.truncationMode = kCATruncationNone;
                [ct addSublayer:t];
                [buttons addObject:t];
            } else {
                CGImageRef c = LMDeskCircle(42, 1, 1, 1, 0.14, 0, 1, 1, 1), ic = LMIconImage([df objectForKey:@"icon"], 20, 0.95, 0.95, 0.95, 1);
                b.bounds = CGRectMake(0, 0, 42, 42);
                b.contents = (id)c;
                if (c) CGImageRelease(c);
                if (ic) {
                    CALayer *g = [CALayer layer];
                    g.frame = CGRectMake(11, 11, 20, 20);
                    g.contents = (id)ic;
                    [b addSublayer:g];
                    CGImageRelease(ic);
                }
                b.name = i == 1 ? @"Watchlist" : (i == 2 ? (watched ? @"Mark as unwatched" : @"Mark as watched") : (i == 3 ? @"Share" : @"More"));
                [ct addSublayer:b];
                [buttons addObject:b];
            }
        }
    }
    [CATransaction commit];
    {   /* the fanart behind the page */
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

- (void)gotHero:(NSImage *)img
{
    CGImageRef cg = LMCardImage(img, (int)[img size].width, (int)[img size].height, 0);
    if (!cg)
        return;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    back.contents = (id)cg;
    [CATransaction commit];
    CGImageRelease(cg);
}

/* ---- laying out ---- */

- (CGRect)ctFrameX:(double)x top:(double)top w:(double)w h:(double)h
{
    return CGRectMake(x, totalH - top - h, w, h);
}

- (int)visibleColsFor:(NSDictionary *)row
{
    return MAX(1, (int)floor(([self W] - DK_LEFT - DK_RIGHT - 24 + GAP) / ([[row objectForKey:@"cw"] doubleValue] + GAP)));
}

- (void)layoutAll
{
    double W = [self W], H = [self bounds].size.height, tx = [self textX], top, x;
    int i;
    bodyH = MAX(24 + [self imgH] + 50, 438) + 16;
    totalH = bodyH + 24;
    for (i = 0; i < (int)[rows count]; i++)
        totalH += [[[rows objectAtIndex:i] objectForKey:@"height"] doubleValue];
    scrollY = MAX(0, MIN([self maxScroll], scrollY));
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    back.frame = CGRectMake(0, 0, W, H);
    backDim.frame = CGRectMake(0, 0, W, H);
    topBg.frame = CGRectMake(0, H - DK_BAR_H - CRUMB_H, W, CRUMB_H);
    /* the crumb bar */
    backBtn.frame = CGRectMake(DK_LEFT - 2, H - DK_BAR_H - 44, 32, 32);
    {
        LMEntry *lib = isTV ? show : movie;
        NSString *libName = str([[lib item] string:@"librarySectionTitle"]);
        crumbL.string = libName ? libName : (isTV ? @"TV Shows" : @"Movies");
        crumbSubL.string = [[lib server] name] ? [[lib server] name] : @"";
    }
    crumbL.frame = CGRectMake(DK_LEFT + 44, H - DK_BAR_H - 34, 360, 22);
    crumbSubL.frame = CGRectMake(DK_LEFT + 44, H - DK_BAR_H - 50, 300, 16);
    prevBtn.hidden = nextBtn.hidden = !isTV || [episodes count] < 2;
    prevBtn.frame = CGRectMake(W - DK_RIGHT - 80, H - DK_BAR_H - 44, 32, 32);
    nextBtn.frame = CGRectMake(W - DK_RIGHT - 40, H - DK_BAR_H - 44, 32, 32);
    ct.bounds = CGRectMake(0, 0, W, totalH);
    /* the header */
    imgL.frame = [self ctFrameX:DK_LEFT top:24 w:[self imgW] h:[self imgH]];
    captionL.frame = [self ctFrameX:DK_LEFT top:24 + [self imgH] + 6 w:[self imgW] h:18];
    titleL.frame = [self ctFrameX:tx top:20 w:W - tx - 80 h:38];
    epL.frame = [self ctFrameX:tx top:62 w:W - tx - 80 h:26];
    top = isTV ? 96 : 66;
    metaL.frame = [self ctFrameX:tx top:top w:W - tx - 80 h:20];
    x = tx;
    for (i = 0; i < (int)[chips count]; i++) {
        CATextLayer *c = [chips objectAtIndex:i];
        double w = LMTextWidth(c.string, i == 0 && [c.string length] < 8 ? 12 : 14, i == 0) + (i == 0 ? 18 : 4);
        c.frame = [self ctFrameX:x top:top + 28 w:w h:i == 0 ? 22 : 20];
        x += w + 16;
    }
    ratingL.frame = [self ctFrameX:tx top:top + 58 w:W - tx - 80 h:20];
    {   /* the buttons */
        double bx = tx, by = top + 90;
        for (i = 0; i < (int)[buttons count]; i++) {
            CALayer *b = [buttons objectAtIndex:i];
            double w = i == 0 ? PLAY_W : 42;
            b.frame = [self ctFrameX:bx top:by w:w h:i == 0 ? BTN_H : 42];
            bx += w + 12;
        }
        summaryL.frame = [self ctFrameX:tx top:by + 62 w:MIN(720, W - tx - 100) h:84];
        {   /* the info grid */
            double ix = tx, iy = by + 62 + 96;
            int col2 = ((int)[infoLabels count] + 1) / 2, k;
            for (k = 0; k < (int)[infoLabels count]; k++) {
                int c = k / MAX(1, col2), r = k % MAX(1, col2);
                ((CALayer *)[infoLabels objectAtIndex:k]).frame = [self ctFrameX:ix + c * 400 top:iy + r * 22 w:110 h:18];
                ((CALayer *)[infoValues objectAtIndex:k]).frame = [self ctFrameX:ix + c * 400 + 112 top:iy + r * 22 w:270 h:18];
            }
        }
    }
    /* the rows */
    top = bodyH;
    for (i = 0; i < (int)[rows count]; i++) {
        NSMutableDictionary *rv = [rows objectAtIndex:i];
        double rh = [[rv objectForKey:@"height"] doubleValue], ch = [[rv objectForKey:@"ch"] doubleValue], th = [[rv objectForKey:@"textH"] doubleValue];
        [(CALayer *)[rv objectForKey:@"layer"] setFrame:[self ctFrameX:0 top:top w:W h:rh]];
        [(CALayer *)[rv objectForKey:@"head"] setFrame:CGRectMake(DK_LEFT, rh - 38, W - DK_LEFT - 160, 30)];
        [(CALayer *)[rv objectForKey:@"strip"] setBounds:CGRectMake(0, 0, 1, ch + th)];
        [(CALayer *)[rv objectForKey:@"arrowL"] setFrame:CGRectMake(W - DK_RIGHT - 68, rh - 40, 30, 30)];
        [(CALayer *)[rv objectForKey:@"arrowR"] setFrame:CGRectMake(W - DK_RIGHT - 34, rh - 40, 30, 30)];
        [rv setObject:[NSNumber numberWithDouble:top] forKey:@"top"];
        [self applyRow:i];
        top += rh;
    }
    [CATransaction commit];
    [self applyScroll];
}

- (void)applyRow:(int)ri
{
    NSDictionary *rv = [rows objectAtIndex:ri];
    CALayer *strip = [rv objectForKey:@"strip"], *tr = [rv objectForKey:@"hTrack"], *th = [rv objectForKey:@"hThumb"];
    NSArray *groups = [rv objectForKey:@"groups"];
    double W = [self W], trackW = W - DK_LEFT - DK_RIGHT, cw = [[rv objectForKey:@"cw"] doubleValue];
    int n = (int)[groups count], vis = [self visibleColsFor:rv], first = [[rv objectForKey:@"first"] intValue], gi;
    BOOL scrolls = n > vis;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    strip.position = CGPointMake(DK_LEFT - first * (cw + GAP), ROW_PAD);
    for (gi = 0; gi < n; gi++)
        [[groups objectAtIndex:gi] setHidden:gi < first];
    tr.hidden = th.hidden = !scrolls;
    if (scrolls) {
        double tw = MAX(48, trackW * vis / n), tx = DK_LEFT + (trackW - tw) * (n - vis > 0 ? (double)first / (n - vis) : 0);
        tr.frame = CGRectMake(DK_LEFT, 7, trackW, 8);
        th.frame = CGRectMake(tx, 7, tw, 8);
        th.backgroundColor = LMGrey(1, dragRow == ri ? 0.6 : 0.34);
    }
    [(CALayer *)[rv objectForKey:@"arrowL"] setHidden:!scrolls];
    [(CALayer *)[rv objectForKey:@"arrowR"] setHidden:!scrolls];
    [(CALayer *)[rv objectForKey:@"arrowL"] setOpacity:first > 0 ? 1 : 0.3];
    [(CALayer *)[rv objectForKey:@"arrowR"] setOpacity:first + vis < n ? 1 : 0.3];
    [CATransaction commit];
}

- (void)applyScroll
{
    double H = [self bounds].size.height, W = [self W], vp = [self viewportH], mx = [self maxScroll];
    scrollY = MAX(0, MIN(mx, scrollY));
    ct.position = CGPointMake(0, H - [self contentTop] - totalH + scrollY);
    if (mx > 0) {
        double th = MAX(36, vp * vp / totalH), travel = vp - th - 8;
        vTrack.frame = CGRectMake(W - 12, H - [self contentTop] - vp + 4, 8, vp - 8);
        vTrack.hidden = NO;
        thumb.frame = CGRectMake(W - 12, H - [self contentTop] - 4 - th - travel * scrollY / mx, 8, th);
        thumb.backgroundColor = LMGrey(1, thumbHot || dragging ? 0.62 : 0.36);
        thumb.hidden = NO;
    } else
        thumb.hidden = vTrack.hidden = YES;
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

/* the chosen season and episode wear a gold ring */
- (void)showSelected
{
    int i;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    for (i = 0; i < (int)[rows count]; i++) {
        NSMutableDictionary *rv = [rows objectAtIndex:i];
        NSString *kind = [rv objectForKey:@"kind"];
        int want = [kind isEqual:@"seasons"] ? season : ([kind isEqual:@"episodes"] ? epIndex : -1);
        CALayer *ring = [rv objectForKey:@"selRing"];
        NSArray *groups = [rv objectForKey:@"groups"];
        if (want < 0)
            continue;
        if (!ring) {
            ring = [CALayer layer];
            ring.anchorPoint = CGPointMake(0, 0);
            ring.borderColor = LMDeskGold();
            ring.borderWidth = 3;
            [rv setObject:ring forKey:@"selRing"];
        }
        [ring removeFromSuperlayer];
        if (want < (int)[groups count]) {
            ring.frame = CGRectMake(0, [[rv objectForKey:@"textH"] doubleValue], [[rv objectForKey:@"cw"] doubleValue], [[rv objectForKey:@"ch"] doubleValue]);
            [[groups objectAtIndex:want] addSublayer:ring];
        }
    }
    [CATransaction commit];
}

/* ---- hit testing ---- */

- (CGRect)ctRectOfLayer:(CALayer *)l          /* a header layer's rect, top-down in content coordinates */
{
    CGRect f = l.frame;
    return CGRectMake(f.origin.x, totalH - f.origin.y - f.size.height, f.size.width, f.size.height);
}

/* the kind of thing under a point, with its numbers in *a and *b */
- (int)kindAt:(NSPoint)p a:(int *)a b:(int *)b
{
    double H = [self bounds].size.height, W = [self W], yTop = H - p.y, cy;
    int i;
    *a = *b = -1;
    if (yTop < DK_BAR_H)
        return KNone;
    if (yTop < DK_BAR_H + CRUMB_H) {
        if (NSPointInRect(p, NSRectFromCGRect(backBtn.frame))) return KBack;
        if (!prevBtn.hidden && NSPointInRect(p, NSRectFromCGRect(prevBtn.frame))) return KPrev;
        if (!nextBtn.hidden && NSPointInRect(p, NSRectFromCGRect(nextBtn.frame))) return KNext;
        return KNone;
    }
    if (p.x >= W - 18 && [self maxScroll] > 0)
        return KThumb;
    cy = yTop - [self contentTop] + scrollY;
    for (i = 0; i < (int)[buttons count]; i++) {
        CGRect r = [self ctRectOfLayer:[buttons objectAtIndex:i]];
        if (p.x >= r.origin.x && p.x <= r.origin.x + r.size.width && cy >= r.origin.y && cy <= r.origin.y + r.size.height) {
            *a = i;
            return KButton;
        }
    }
    for (i = 0; i < (int)[infoValues count]; i++)
        if ([[[infoLabels objectAtIndex:i] string] isEqual:@"Subtitles"]) {
            CGRect r = [self ctRectOfLayer:[infoValues objectAtIndex:i]];
            if (p.x >= r.origin.x && p.x <= r.origin.x + 90 && cy >= r.origin.y - 4 && cy <= r.origin.y + r.size.height + 4)
                return KSubs;
        }
    for (i = 0; i < (int)[rows count]; i++) {
        NSDictionary *rv = [rows objectAtIndex:i];
        double top = [[rv objectForKey:@"top"] doubleValue], rh = [[rv objectForKey:@"height"] doubleValue], local = cy - top;
        double cw = [[rv objectForKey:@"cw"] doubleValue], ch = [[rv objectForKey:@"ch"] doubleValue], th = [[rv objectForKey:@"textH"] doubleValue];
        int n = (int)[[rv objectForKey:@"groups"] count], vis = [self visibleColsFor:rv], first = [[rv objectForKey:@"first"] intValue];
        if (local < 0 || local >= rh)
            continue;
        if (n > vis && local < HEAD_H) {
            if (p.x >= W - DK_RIGHT - 68 && p.x <= W - DK_RIGHT - 38 && first > 0) { *a = i; *b = -1; return KArrow; }
            if (p.x >= W - DK_RIGHT - 34 && p.x <= W - DK_RIGHT - 4 && first + vis < n) { *a = i; *b = 1; return KArrow; }
        }
        if (n > vis && local >= rh - 24 && local <= rh - 2 && p.x >= DK_LEFT && p.x <= W - DK_RIGHT) {
            *a = i;
            return KHBar;
        }
        if (local >= HEAD_H && local < HEAD_H + ch + th - 10) {
            double sx = p.x - DK_LEFT + first * (cw + GAP);
            int c;
            if (sx < 0)
                return KNone;
            c = (int)floor(sx / (cw + GAP));
            if (c < n && sx - c * (cw + GAP) <= cw) {
                *a = i;
                *b = c;
                return KCard;
            }
        }
        return KNone;
    }
    return KNone;
}

- (void)showHot
{
    int r = hotRow, c = hotCol;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    [hotDim removeFromSuperlayer];
    [hotRing removeFromSuperlayer];
    [hotPlay removeFromSuperlayer];
    if (r >= 0 && r < (int)[rows count]) {
        NSDictionary *rv = [rows objectAtIndex:r];
        NSArray *groups = [rv objectForKey:@"groups"];
        if (c >= 0 && c < (int)[groups count]) {
            CALayer *g = [groups objectAtIndex:c];
            NSString *kind = [rv objectForKey:@"kind"];
            double cw = [[rv objectForKey:@"cw"] doubleValue], ch = [[rv objectForKey:@"ch"] doubleValue], th = [[rv objectForKey:@"textH"] doubleValue];
            hotRing.frame = CGRectMake(0, th, cw, ch);
            hotRing.cornerRadius = [kind isEqual:@"cast"] ? cw / 2 : 0;
            [g addSublayer:hotRing];
            if ([kind isEqual:@"episodes"] || [kind isEqual:@"extras"]) {
                hotDim.frame = CGRectMake(0, th, cw, ch);
                hotPlay.position = CGPointMake((cw - 60) / 2, th + (ch - 60) / 2);
                [g insertSublayer:hotDim below:hotRing];
                [g addSublayer:hotPlay];
            }
        }
    }
    {   /* the buttons lighten under the mouse */
        int i;
        for (i = 1; i < (int)[buttons count]; i++) {
            CGImageRef cimg = LMDeskCircle(42, 1, 1, 1, i == hotButton ? 0.28 : 0.14, 0, 1, 1, 1);
            ((CALayer *)[buttons objectAtIndex:i]).contents = (id)cimg;
            if (cimg) CGImageRelease(cimg);
        }
        if ([buttons count])
            ((CATextLayer *)[buttons objectAtIndex:0]).backgroundColor = hotButton == 0 ? LMDeskColor(1, 0.72, 0.16, 1) : LMDeskGold();
    }
    [CATransaction commit];
}

- (void)mouseMoved:(NSEvent *)e
{
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    int a, b, k = [self kindAt:p a:&a b:&b], nr = -1, nc = -1, nb = -1;
    BOOL th = k == KThumb;
    if (k == KCard) { nr = a; nc = b; }
    else if (k == KButton) nb = a;
    {
        NSString *tip = nil;
        NSRect an = NSZeroRect;
        if (k == KBack) { tip = @"Back"; an = NSRectFromCGRect(backBtn.frame); }
        else if (k == KPrev) { tip = @"Previous episode"; an = NSRectFromCGRect(prevBtn.frame); }
        else if (k == KNext) { tip = @"Next episode"; an = NSRectFromCGRect(nextBtn.frame); }
        else if (k == KButton && a >= 1) {
            CGRect r = [self ctRectOfLayer:[buttons objectAtIndex:a]];
            tip = [(CALayer *)[buttons objectAtIndex:a] name];
            an = NSMakeRect(r.origin.x, [self bounds].size.height - [self contentTop] - r.origin.y - r.size.height + scrollY, r.size.width, r.size.height);
        }
        else if (k == KSubs) { tip = @"Audio & subtitles"; an = NSMakeRect(p.x - 1, p.y - 6, 2, 2); }
        else if (k == KArrow) { tip = b < 0 ? @"Scroll left" : @"Scroll right"; an = NSMakeRect(p.x - 1, p.y - 6, 2, 2); }
        LMDeskTip(self, tip, an, 0);
    }
    if (nr != hotRow || nc != hotCol || nb != hotButton || th != thumbHot) {
        hotRow = nr;
        hotCol = nc;
        hotButton = nb;
        thumbHot = th;
        [self showHot];
        [self applyScroll];
    }
}

- (void)mouseExited:(NSEvent *)e
{
    LMDeskTip(self, nil, NSZeroRect, 0);
    hotRow = hotCol = hotButton = -1;
    thumbHot = NO;
    [self showHot];
    [self applyScroll];
}

- (void)mouseDown:(NSEvent *)e
{
    LMDeskTip(self, nil, NSZeroRect, 0);
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    int a, b, k = [self kindAt:p a:&a b:&b];
    downKind = k;
    downA = a;
    downB = b;
    if (k == KHBar) {
        CALayer *th = [[rows objectAtIndex:a] objectForKey:@"hThumb"];
        if (p.x >= th.frame.origin.x && p.x <= th.frame.origin.x + th.frame.size.width) {
            dragRow = a;
            dragOffset = p.x - th.frame.origin.x;
            [self applyRow:a];
        } else
            [self scrollRow:a by:p.x > th.frame.origin.x ? 1 : -1];
        downKind = KNone;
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
    if (dragRow >= 0 && dragRow < (int)[rows count]) {
        NSMutableDictionary *rv = [rows objectAtIndex:dragRow];
        CALayer *th = [rv objectForKey:@"hThumb"];
        double trackW = [self W] - DK_LEFT - DK_RIGHT, tw = th.frame.size.width;
        int n = (int)[[rv objectForKey:@"groups"] count], vis = [self visibleColsFor:rv], first;
        if (trackW - tw > 0 && n > vis) {
            first = (int)floor((p.x - dragOffset - DK_LEFT) / (trackW - tw) * (n - vis) + 0.5);
            [rv setObject:[NSNumber numberWithInt:MAX(0, MIN(n - vis, first))] forKey:@"first"];
            [self applyRow:dragRow];
        }
        return;
    }
    if (dragging) {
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
    int a, b, k = [self kindAt:p a:&a b:&b];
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
    if (k != downKind || a != downA || b != downB)
        return;
    if (k == KBack)
        [self performAction:LMActBack];
    else if (k == KPrev || k == KNext) {
        int n = epIndex + (k == KNext ? 1 : -1);
        if (n >= 0 && n < (int)[episodes count]) {
            epIndex = n;
            [self build];
        }
    } else if (k == KButton)
        [self doButton:a];
    else if (k == KSubs) {
        if ([self subject] && [delegate respondsToSelector:@selector(detailTracks:)])
            [delegate detailTracks:[self subject]];
    } else if (k == KArrow)
        [self scrollRow:a by:b];
    else if (k == KCard)
        [self activateRow:a col:b at:p];
}

- (void)scrollRow:(int)ri by:(int)dir
{
    NSMutableDictionary *rv = [rows objectAtIndex:ri];
    int n = (int)[[rv objectForKey:@"groups"] count], vis = [self visibleColsFor:rv], first = [[rv objectForKey:@"first"] intValue];
    first += dir * MAX(1, vis - 1);
    first = MAX(0, MIN(MAX(0, n - vis), first));
    [rv setObject:[NSNumber numberWithInt:first] forKey:@"first"];
    [self applyRow:ri];
    [self showHot];
}

/* a card was clicked: a season loads, an episode is chosen (its play button plays it), a face lists that
   person's titles, an extra plays */
- (void)activateRow:(int)ri col:(int)c at:(NSPoint)p
{
    NSDictionary *rv = [rows objectAtIndex:ri];
    NSString *kind = [rv objectForKey:@"kind"];
    id it = [[rv objectForKey:@"items"] objectAtIndex:c];
    if ([kind isEqual:@"seasons"]) {
        if (c != season)
            [self loadSeason:c];
    } else if ([kind isEqual:@"episodes"]) {
        double cw = [[rv objectForKey:@"cw"] doubleValue], ch = [[rv objectForKey:@"ch"] doubleValue], th = [[rv objectForKey:@"textH"] doubleValue];
        double first = [[rv objectForKey:@"first"] doubleValue], cx = DK_LEFT + (c - first) * (cw + GAP) + cw / 2;
        double H = [self bounds].size.height, cardCenterY = H - ([self contentTop] - scrollY + [[rv objectForKey:@"top"] doubleValue] + HEAD_H + ch / 2);
        (void)th;
        if (fabs(p.x - cx) < 34 && fabs(p.y - cardCenterY) < 34) {        /* its play button */
            LMEntry *e = it;
            if ([delegate respondsToSelector:@selector(detailPlay:fromStart:)])
                [delegate detailPlay:e fromStart:[e progress] <= 0.01];
        } else if (c != epIndex) {
            epIndex = c;
            [self build];
        }
    } else if ([kind isEqual:@"cast"]) {
        NSDictionary *pr = it;
        LMEntry *base = isTV ? show : movie;
        NSString *sec = [[base item] string:@"librarySectionID"], *fid = str([pr objectForKey:@"id"]);
        if (sec && fid && [delegate respondsToSelector:@selector(detailOpenList:path:query:server:)])
            [delegate detailOpenList:[NSString stringWithFormat:@"With %@", str([pr objectForKey:@"tag"])]
                                path:[NSString stringWithFormat:@"/library/sections/%@/all", sec]
                               query:[NSDictionary dictionaryWithObjectsAndKeys:fid, @"actor", isTV ? @"2" : @"1", @"type", nil]
                              server:[base server]];
    } else if ([kind isEqual:@"extras"]) {
        if ([delegate respondsToSelector:@selector(detailPlay:fromStart:)])
            [delegate detailPlay:it fromStart:YES];
    }
}

/* ---- doing things ---- */

- (void)playSubject:(BOOL)fromStart
{
    LMEntry *s = [self subject];
    if (s && [delegate respondsToSelector:@selector(detailPlay:fromStart:)])
        [delegate detailPlay:s fromStart:fromStart];
}

- (void)scrobble:(NSArray *)a                  /* worker: [entry, "watch"|"unwatch"] */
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
    LMEntry *e = epIndex < (int)[episodes count] ? [episodes objectAtIndex:epIndex] : nil;
    if (isTV && e) {                              /* the same season, the same episode */
        [wantEpisode release];
        wantEpisode = [[[e item] ratingKey] copy];
        [full removeObjectForKey:[[e item] ratingKey]];
        [self loadSeason:season];
    } else if (entry) {
        [self showEntry:entry];
    }
}

- (void)doButton:(int)b
{
    LMEntry *s = [self subject];
    NSString *what = b == 0 ? ([s progress] > 0.01 ? @"resume" : @"play") : (b == 1 ? @"watchlist" : (b == 2 ? ([[s item] viewCount] > 0 && [s progress] <= 0.01 ? @"unwatch" : @"watch") : (b == 3 ? @"share" : @"more")));
    if ([what isEqual:@"play"] || [what isEqual:@"resume"])
        [self playSubject:![what isEqual:@"resume"]];
    else if ([what isEqual:@"watch"] || [what isEqual:@"unwatch"]) {
        [self note:[what isEqual:@"watch"] ? @"Marked as watched" : @"Marked as unwatched"];
        [NSThread detachNewThreadSelector:@selector(scrobble:) toTarget:self withObject:[NSArray arrayWithObjects:s, what, nil]];
    } else if ([what isEqual:@"watchlist"] && s && [delegate respondsToSelector:@selector(detailWatchlist:)])
        [delegate detailWatchlist:s];
    else if ([what isEqual:@"share"] && [delegate respondsToSelector:@selector(detailShare:)])
        [delegate detailShare:isTV ? show : movie];
    else if ([what isEqual:@"more"])
        [self openMore];
}

- (void)openMore
{
    LMEntry *s = [self subject];
    NSMutableArray *m = [NSMutableArray array];
    CGRect r = [self ctRectOfLayer:[buttons lastObject]];
    double H = [self bounds].size.height;
    if ([s progress] > 0.01)
        [m addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Play from Start", @"title", @"start", @"do", nil]];
    if ([self trailerOf:isTV ? show : movie])
        [m addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Play Trailer", @"title", @"trailer", @"do", nil]];
    [m addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Audio & Subtitles", @"title", @"subs", @"do", nil]];
    if (isTV && season < (int)[seasons count]) {
        PKItem *sit = [[seasons objectAtIndex:season] item];
        BOOL allSeen = [sit integer:@"leafCount"] > 0 && [sit integer:@"viewedLeafCount"] >= [sit integer:@"leafCount"];
        [m addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Shuffle Season", @"title", @"shuffle", @"do", nil]];
        [m addObject:[NSDictionary dictionaryWithObjectsAndKeys:allSeen ? @"Mark Season Unwatched" : @"Mark Season Watched", @"title",
                      allSeen ? @"seasonUnwatch" : @"seasonWatch", @"do", nil]];
    }
    [m addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Watch Together\u2026", @"title", @"together", @"do", nil]];
    [m addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Report Issue\u2026", @"title", @"report", @"do", nil]];
    [m addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Settings", @"title", @"settings", @"do", nil]];
    [moreItems autorelease];
    moreItems = [m retain];
    {
        NSMutableArray *titles = [NSMutableArray array];
        int i;
        for (i = 0; i < (int)[m count]; i++)
            [titles addObject:[[m objectAtIndex:i] objectForKey:@"title"]];
        [menu showTitles:titles at:NSMakePoint(r.origin.x - 120, [self contentTop] - scrollY + r.origin.y + r.size.height + 6) in:self target:self selector:@selector(moreChose:)];
    }
    (void)H;
}

- (void)moreChose:(NSNumber *)n
{
    NSString *what = [[moreItems objectAtIndex:[n intValue]] objectForKey:@"do"];
    if ([what isEqual:@"start"])
        [self playSubject:YES];
    else if ([what isEqual:@"trailer"]) {
        LMEntry *t = [self trailerOf:isTV ? show : movie];
        if (t && [delegate respondsToSelector:@selector(detailPlay:fromStart:)])
            [delegate detailPlay:t fromStart:YES];
    } else if ([what isEqual:@"seasonWatch"] || [what isEqual:@"seasonUnwatch"]) {
        [self note:[what isEqual:@"seasonWatch"] ? @"Season marked as watched" : @"Season marked as unwatched"];
        [NSThread detachNewThreadSelector:@selector(scrobble:) toTarget:self
                               withObject:[NSArray arrayWithObjects:[seasons objectAtIndex:season], [what isEqual:@"seasonWatch"] ? @"watch" : @"unwatch", nil]];
    } else if ([what isEqual:@"subs"]) {
        if ([self subject] && [delegate respondsToSelector:@selector(detailTracks:)])
            [delegate detailTracks:[self subject]];
    } else if ([what isEqual:@"shuffle"]) {
        if (season < (int)[seasons count] && [delegate respondsToSelector:@selector(detailShuffle:)])
            [delegate detailShuffle:[seasons objectAtIndex:season]];
    } else if ([what isEqual:@"settings"]) {
        if ([delegate respondsToSelector:@selector(showSettings:)])
            [delegate showSettings:0];
    } else if ([what isEqual:@"report"] && [self subject] && [delegate respondsToSelector:@selector(detailReport:)])
        [delegate detailReport:[self subject]];
    else if ([what isEqual:@"together"] && [self subject] && [delegate respondsToSelector:@selector(detailTogether:)])
        [delegate detailTogether:[self subject]];
}

/* ---- keys ---- */

- (BOOL)performAction:(LMAction)a
{
    if ([menu isOpen])
        return [menu performAction:a];
    switch (a) {
    case LMActBack:
    case LMActMenu:
        [self stopTheme];
        if ([delegate respondsToSelector:@selector(detailBack)])
            [delegate detailBack];
        return YES;
    case LMActSelect:
        [self doButton:0];
        return YES;
    case LMActLeft:
    case LMActRight:
        if (isTV) {
            int n = epIndex + (a == LMActRight ? 1 : -1);
            if (n >= 0 && n < (int)[episodes count]) {
                epIndex = n;
                [self build];
            } else if (a == LMActLeft && [delegate respondsToSelector:@selector(edgeLeft)]) {
                [delegate edgeLeft];
            }
        } else if (a == LMActLeft && [delegate respondsToSelector:@selector(edgeLeft)])
            [delegate edgeLeft];
        return YES;
    case LMActUp: scrollY -= 120; [self applyScroll]; return YES;
    case LMActDown: scrollY += 120; [self applyScroll]; return YES;
    default:
        return NO;
    }
}

- (void)keyDown:(NSEvent *)e
{
    [self performAction:LMActionForKey(e)];
}

- (void)note:(NSString *)text
{
    double W = [self W], w = MIN(W - 200, LMTextWidth(text, 17, NO) + 48);
    noteL.string = text;
    noteL.frame = CGRectMake((W - w) / 2, 28, w, 32);
    noteL.hidden = NO;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideNote) object:nil];
    [self performSelector:@selector(hideNote) withObject:nil afterDelay:3.5];
}

- (void)hideNote { noteL.hidden = YES; }

/* ---- theme music (as the HTPC page) ---- */

- (void)themeThread:(NSArray *)a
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
    id tm = [[NSUserDefaults standardUserDefaults] objectForKey:@"LMThemeMusic"];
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

@end
