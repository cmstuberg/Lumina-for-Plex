/* LMHomeView, HTPC skin (Plex HTPC's Home: user, 2026-12-11; reference screenshots in
 * ~/ppc-projects/lumina-shots). The focused item's details in large type at the top left,
 * its art on the right fading into the slate, poster rows below; the libraries live in
 * the rail on the left (LMSidebar), not in a row. Keyboard and remote only (the mouse
 * belongs to the Desktop skin; the previous mouse-driven Home is in git: 6adbb9c). */
#import "LMHomeView.h"
#import "LMLibrary.h"
#import "LMArt.h"
#import "LMDraw.h"

/* 1080-high points, times k */
#define LEFT        150.0       /* content starts right of the rail */
#define GAP         26.0
#define POSTER_H    300.0       /* 2:3 */
#define HEADER_H    52.0
#define ROW_GAP     52.0
#define FOCUS_TOP   506.0       /* the focused row's heading, from the top */
#define TOP_SHIFT   28.0        /* the hero sits below the tabs */
#define TABS_TOP    46.0
#define CORNER      4.0

static NSString *str(id v) { return [v isKindOfClass:[NSString class]] ? v : ([v respondsToSelector:@selector(stringValue)] ? [v stringValue] : nil); }

/* "2026-11-16" -> "Nov 16, 2026" */
static NSString *niceDate(NSString *d)
{
    static const char *mon[] = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" };
    int y, m, dd;
    if (!d || sscanf([d UTF8String], "%d-%d-%d", &y, &m, &dd) != 3 || m < 1 || m > 12)
        return nil;
    return [NSString stringWithFormat:@"%s %d, %d", mon[m - 1], dd, y];
}

@interface LMCardLoader : NSObject {
@public
    CALayer  *layer;
    NSString *key;           /* for the cut-picture cache */
    int       w, h;
    double    radius;
}
- (void)got:(NSImage *)img;
@end

@implementation LMCardLoader
static NSMutableDictionary *cutCache;     /* key -> CGImage (as id): rounded cards already cut */

- (void)got:(NSImage *)img
{
    CGImageRef cg = key ? (CGImageRef)[cutCache objectForKey:key] : NULL;
    if (cg)
        CGImageRetain(cg);
    else {
        cg = LMCardImage(img, w, h, radius);
        if (!cg)
            return;
        if (key) {
            if (!cutCache)
                cutCache = [[NSMutableDictionary alloc] init];
            if ([cutCache count] > 600)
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

@interface LMHomeView (Private)
- (void)showFocus:(BOOL)animate;
- (void)gotHero:(NSImage *)img;
- (void)loadHero;
- (void)hideNote;
- (void)tickClock;
- (void)showTabs;
@end

@implementation LMHomeView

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

- (void)place:(CALayer *)l top:(double)top h:(double)h w:(double)w
{
    l.frame = CGRectMake(LEFT * k, [self bounds].size.height - (top + TOP_SHIFT + h) * k, w * k, h * k);
}

/* tabs across the top (Home: Home and Plex's online tabs; a library: Recommended,
   Library, Categories), the active one underlined in amber */
- (void)setTabs:(NSArray *)names active:(int)a
{
    double x = (LEFT - 10) * k, H = [self bounds].size.height;
    int i;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    for (i = 0; i < (int)[tabLayers count]; i++)
        [[tabLayers objectAtIndex:i] removeFromSuperlayer];
    if (!tabLayers)
        tabLayers = [[NSMutableArray alloc] init];
    [tabLayers removeAllObjects];
    if (!tabUnder) {
        tabUnder = [CALayer layer];
        tabUnder.anchorPoint = CGPointMake(0, 0);
        tabUnder.backgroundColor = LMAccent();
        [root addSublayer:tabUnder];
    }
    for (i = 0; i < (int)[names count]; i++) {
        CATextLayer *t = LMPillText(27 * k, NO, 0.75);
        NSString *n = [names objectAtIndex:i];
        double w = (LMTextWidth(n, 27, NO) + 30) * k;
        t.string = n;
        t.cornerRadius = 6 * k;
        t.frame = CGRectMake(x, H - (TABS_TOP + 40) * k, w, 40 * k);
        [root addSublayer:t];
        [tabLayers addObject:t];
        x += w + 14 * k;
    }
    tabActive = a;
    tabFocus = a;
    inTabs = NO;
    [CATransaction commit];
    [self showTabs];
}

- (void)showTabs
{
    int i;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    for (i = 0; i < (int)[tabLayers count]; i++) {
        CATextLayer *t = [tabLayers objectAtIndex:i];
        t.foregroundColor = i == tabActive ? LMGrey(1, 1) : LMGrey(0.72, 1);
        t.backgroundColor = inTabs && i == tabFocus ? LMGrey(1, 0.16) : NULL;
        if (i == tabActive)
            tabUnder.frame = CGRectMake(t.frame.origin.x + 8 * k, t.frame.origin.y - 8 * k, t.frame.size.width - 16 * k, 4 * k);
    }
    tabUnder.hidden = ![tabLayers count];
    [CATransaction commit];
}

- (id)initWithFrame:(NSRect)f
{
    if ((self = [super initWithFrame:f])) {
        CGRect b = CGRectMake(0, 0, f.size.width, f.size.height);
        double W;
        CGImageRef slate;
        k = f.size.height / 1080.0;
        W = f.size.width / k;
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
        backA.contentsGravity = kCAGravityResize;
        backB.contentsGravity = kCAGravityResize;
        backA.opacity = 0;
        backB.opacity = 0;
        [root addSublayer:backA];
        [root addSublayer:backB];
        rowsLayer = [CALayer layer];
        rowsLayer.anchorPoint = CGPointMake(0, 0);
        rowsLayer.frame = b;
        [root addSublayer:rowsLayer];
        /* the hero text */
        titleLayer = [self text:58 * k bold:YES white:1];
        [self place:titleLayer top:104 h:72 w:W * 0.62];
        epLayer = [self text:34 * k bold:YES white:0.86];
        [self place:epLayer top:176 h:46 w:W * 0.62];
        subLayer = [self text:27 * k bold:NO white:0.9];
        [self place:subLayer top:228 h:38 w:W * 0.62];
        chipLayer = LMPillText(22 * k, NO, 0.95);
        chipLayer.backgroundColor = LMGrey(0, 0.45);
        chipLayer.cornerRadius = 6 * k;
        chipLayer.alignmentMode = kCAAlignmentCenter;
        chipLayer.hidden = YES;
        summaryLayer = [self text:26 * k bold:NO white:0.88];
        summaryLayer.wrapped = YES;
        summaryLayer.masksToBounds = YES;       /* three whole lines, never into the cast */
        [self place:summaryLayer top:280 h:96 w:W * 0.42];
        castLayer = [self text:25 * k bold:NO white:0.62];
        [self place:castLayer top:398 h:36 w:W * 0.5];
        clockLayer = [self text:30 * k bold:NO white:0.9];
        clockLayer.alignmentMode = kCAAlignmentRight;
        clockLayer.frame = CGRectMake(f.size.width - 360 * k, f.size.height - 92 * k, 290 * k, 40 * k);
        noteLayer = LMPillText(26 * k, NO, 0.95);          /* a dark pill, readable over the cards */
        noteLayer.backgroundColor = LMGrey(0.08, 0.88);
        noteLayer.cornerRadius = 8 * k;
        noteLayer.frame = CGRectMake(LEFT * k, 30 * k, 900 * k, 54 * k);
        noteLayer.opacity = 0;
        [root addSublayer:titleLayer];
        [root addSublayer:epLayer];
        [root addSublayer:subLayer];
        [root addSublayer:chipLayer];
        [root addSublayer:summaryLayer];
        [root addSublayer:castLayer];
        [root addSublayer:clockLayer];
        [root addSublayer:noteLayer];
        rowViews = [[NSMutableArray alloc] init];
        loaders = [[NSMutableArray alloc] init];
        lastCol = [[NSMutableDictionary alloc] init];
        castFor = [[NSMutableDictionary alloc] init];
        [self setLayer:root];
        [self setWantsLayer:YES];
        [self tickClock];
    }
    return self;
}

- (void)dealloc
{
    [root release]; [rows release]; [rowViews release]; [loaders release]; [lastCol release];
    [backdropFor release]; [castFor release]; [tabLayers release];
    [super dealloc];
}

- (void)setDelegate:(id)d { delegate = d; }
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

/* ---- rows ---- */

- (double)cardH { return POSTER_H * k; }
- (double)cardW { return POSTER_H * k * 2 / 3; }
- (double)rowHeight { return HEADER_H * k + [self cardH] + ROW_GAP * k; }

- (void)buildRows
{
    NSMutableArray *wanted = [NSMutableArray array];
    NSEnumerator *e = [rows objectEnumerator];
    LMRow *r;
    double H = [self bounds].size.height, top = 0, cw = [self cardW], ch = [self cardH], rh = [self rowHeight];
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    rowsLayer.sublayers = nil;
    [rowViews removeAllObjects];
    [loaders removeAllObjects];
    while ((r = [e nextObject])) {
        CALayer *rl = [CALayer layer], *strip = [CALayer layer];
        CATextLayer *head = [self text:32 * k bold:YES white:0.95];
        NSMutableArray *cards = [NSMutableArray array];
        NSEnumerator *ce = [[r entries] objectEnumerator];
        LMEntry *en;
        double x = 0;
        rl.anchorPoint = CGPointMake(0, 0);
        rl.frame = CGRectMake(0, H - top - rh, [self bounds].size.width, rh);
        head.string = [r title];
        head.frame = CGRectMake(LEFT * k, rh - 44 * k, [self bounds].size.width - 2 * LEFT * k, 42 * k);
        [rl addSublayer:head];
        strip.anchorPoint = CGPointMake(0, 0);
        strip.frame = CGRectMake(LEFT * k, ROW_GAP * k, 1, ch);
        [rl addSublayer:strip];
        while ((en = [ce nextObject])) {
            CALayer *card = [CALayer layer];
            LMCardLoader *ld = [[[LMCardLoader alloc] init] autorelease];
            PKItem *it = [en item];
            NSString *t = [it typeName];
            NSImage *img = [[LMArt shared] cached:[en posterPath] client:[[en server] client] width:(int)cw height:(int)ch];
            CGImageRef ph = img ? NULL : LMPlaceholderImage([en title], (int)cw, (int)ch, CORNER * k, k);
            double prog = [en progress];
            BOOL provider = [[it dictionary] objectForKey:@"luminaProvider"] != nil;   /* plex.tv's: no watch state */
            long long unwatched = !provider && ([t isEqual:@"show"] || [t isEqual:@"season"]) ? [it integer:@"leafCount"] - [it integer:@"viewedLeafCount"] : 0;
            BOOL watched = provider ? NO : ([t isEqual:@"movie"] || [t isEqual:@"episode"]) ? [it viewCount] > 0 && prog <= 0.01
                         : (([t isEqual:@"show"] || [t isEqual:@"season"]) && [it integer:@"leafCount"] > 0 && unwatched == 0);
            card.anchorPoint = CGPointMake(0.5, 0.5);
            card.bounds = CGRectMake(0, 0, cw, ch);
            card.position = CGPointMake(x + cw / 2, ch / 2);
            if (ph) {
                card.contents = (id)ph;
                CGImageRelease(ph);
            }
            [strip addSublayer:card];
            if (prog > 0.01) {      /* the watched part, inside the bottom of the poster */
                CALayer *track = [CALayer layer], *bar = [CALayer layer];
                track.anchorPoint = CGPointMake(0, 0);
                bar.anchorPoint = CGPointMake(0, 0);
                track.frame = CGRectMake(x + 10 * k, 10 * k, cw - 20 * k, 5 * k);
                track.backgroundColor = LMGrey(0, 0.65);
                bar.frame = CGRectMake(x + 10 * k, 10 * k, (cw - 20 * k) * prog, 5 * k);
                bar.backgroundColor = LMAccent();
                track.zPosition = 5;
                bar.zPosition = 6;
                [strip addSublayer:track];
                [strip addSublayer:bar];
            }
            if (unwatched > 0 || watched) {
                static NSMutableDictionary *badges;
                NSString *bk = unwatched > 0 ? [NSString stringWithFormat:@"%lld", unwatched] : @"\u2713";
                CGImageRef bi = (CGImageRef)[badges objectForKey:bk];
                if (bi)
                    CGImageRetain(bi);
                else {
                    bi = LMBadgeImage(unwatched > 0 ? bk : nil, (int)(30 * k), k);
                    if (!badges)
                        badges = [[NSMutableDictionary alloc] init];
                    [badges setObject:(id)bi forKey:bk];
                }
                CALayer *badge = [CALayer layer];
                badge.anchorPoint = CGPointMake(1, 1);
                badge.bounds = CGRectMake(0, 0, CGImageGetWidth(bi), CGImageGetHeight(bi));
                badge.position = CGPointMake(x + cw, ch);
                badge.contents = (id)bi;
                badge.zPosition = 5;
                CGImageRelease(bi);
                [strip addSublayer:badge];
            }
            ld->layer = [card retain];
            ld->w = (int)cw;
            ld->h = (int)ch;
            ld->radius = CORNER * k;
            if ([en posterPath])
                ld->key = [[NSString alloc] initWithFormat:@"%@%@@%dx%d", [[[en server] client] baseURL], [en posterPath], (int)cw, (int)ch];
            [loaders addObject:ld];
            if (img)
                [ld got:img];
            else
                [wanted addObject:[NSArray arrayWithObjects:ld, en, [NSNumber numberWithDouble:cw], [NSNumber numberWithDouble:ch], nil]];
            [cards addObject:card];
            x += cw + GAP * k;
        }
        [rowsLayer addSublayer:rl];
        [rowViews addObject:[NSMutableDictionary dictionaryWithObjectsAndKeys:rl, @"layer", strip, @"strip", cards, @"cards",
                             [NSNumber numberWithDouble:top], @"top", [NSNumber numberWithDouble:cw + GAP * k], @"step", nil]];
        top += rh;
    }
    [CATransaction commit];
    {   /* the pictures not on hand yet, asked for bottom-up: the art loader serves the newest
           request first, so the top rows (on screen) now load first */
        NSEnumerator *we = [wanted reverseObjectEnumerator];
        NSArray *w;
        while ((w = [we nextObject])) {
            LMEntry *en = [w objectAtIndex:1];
            NSImage *img = [[LMArt shared] image:[en posterPath] client:[[en server] client]
                                           width:[[w objectAtIndex:2] intValue] height:[[w objectAtIndex:3] intValue]
                                             for:[w objectAtIndex:0] selector:@selector(got:)];
            if (img)
                [[w objectAtIndex:0] got:img];
        }
    }
}

- (void)setRows:(NSArray *)r
{
    NSString *keep = focusRow < (int)[rows count] ? [[rows objectAtIndex:focusRow] identifier] : nil;
    NSMutableArray *shown = [NSMutableArray array];
    NSEnumerator *e = [r objectEnumerator];
    LMRow *row;
    int i;
    while ((row = [e nextObject]))            /* libraries are in the rail, not a row */
        if (![[row identifier] isEqual:@"lumina.libraries"] && [[row entries] count])
            [shown addObject:row];
    {   /* the same rows, the same items, the same progress: nothing to rebuild (the second
           home load, after shared servers are found, only changes the libraries, which live
           in the rail; rebuilding anyway froze the Cube for 3-8 s, 2026-12-15) */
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
    {
        NSTimeInterval t0 = [NSDate timeIntervalSinceReferenceDate];
        [self buildRows];
        NSLog(@"Lumina: Home rows built in %.2f s", [NSDate timeIntervalSinceReferenceDate] - t0);
    }
    focusRow = 0;
    for (i = 0; keep && i < (int)[rows count]; i++)
        if ([[[rows objectAtIndex:i] identifier] isEqual:keep])
            focusRow = i;
    focusCol = [[lastCol objectForKey:keep ? keep : @""] intValue];
    [self showFocus:NO];
}

/* ---- focus ---- */

- (NSArray *)allRows
{
    return rows;
}

- (NSArray *)focusedRowEntries
{
    return focusRow < (int)[rows count] ? [[rows objectAtIndex:focusRow] entries] : nil;
}

- (int)focusedColumn
{
    return focusCol;
}

- (LMEntry *)focused
{
    NSArray *en;
    if (focusRow >= (int)[rows count])
        return nil;
    en = [[rows objectAtIndex:focusRow] entries];
    return focusCol < (int)[en count] ? [en objectAtIndex:focusCol] : nil;
}

- (void)setHeroText:(LMEntry *)f
{
    PKItem *it = [f item];
    NSString *t = [it typeName], *ep = nil, *cast;
    NSMutableArray *meta = [NSMutableArray array];
    int mins = (int)([it number:@"duration"] / 60000.0 + 0.5);
    double left = [it number:@"duration"] - [it number:@"viewOffset"], W = [self bounds].size.width / k;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    titleLayer.string = f ? [f title] : @"";
    if ([t isEqual:@"episode"]) {
        ep = [it title];
        [meta addObject:[NSString stringWithFormat:@"S%d E%d", [it parentIndex], [it index]]];
    } else if ([t isEqual:@"season"]) {
        ep = [it title];
    }
    if ([t isEqual:@"episode"] && niceDate(str([[it dictionary] objectForKey:@"originallyAvailableAt"])))
        [meta addObject:niceDate(str([[it dictionary] objectForKey:@"originallyAvailableAt"]))];
    else if ([it year])
        [meta addObject:[NSString stringWithFormat:@"%d", [it year]]];
    if (mins > 0 && ![t isEqual:@"show"] && ![t isEqual:@"season"])
        [meta addObject:mins >= 60 ? [NSString stringWithFormat:@"%dh %dm", mins / 60, mins % 60] : [NSString stringWithFormat:@"%dm", mins]];
    if (str([[it dictionary] objectForKey:@"contentRating"]))
        [meta addObject:str([[it dictionary] objectForKey:@"contentRating"])];
    if ([t isEqual:@"show"] && [it integer:@"childCount"])
        [meta addObject:[NSString stringWithFormat:@"%lld Season%s", [it integer:@"childCount"], [it integer:@"childCount"] == 1 ? "" : "s"]];
    if ([[[it dictionary] objectForKey:@"luminaWho"] isKindOfClass:[NSString class]])
        ep = [[it dictionary] objectForKey:@"luminaWho"];        /* Activity: who did it, and when */
    epLayer.string = ep ? ep : @"";
    epLayer.hidden = ep == nil;
    subLayer.string = [meta componentsJoinedByString:@"    "];
    /* the lines move up when there's no episode title */
    [self place:subLayer top:ep ? 228 : 182 h:38 w:W * 0.62];
    [self place:summaryLayer top:ep ? 280 : 234 h:96 w:W * 0.42];
    [self place:castLayer top:ep ? 398 : 352 h:36 w:W * 0.5];
    /* "36 min left": a chip after the details line */
    if ([f progress] > 0.01 && left > 60000) {
        NSString *c = [NSString stringWithFormat:@"%d min left", (int)(left / 60000)];
        NSDictionary *at = [NSDictionary dictionaryWithObject:[NSFont systemFontOfSize:27 * k] forKey:NSFontAttributeName];
        double x = LEFT * k + [[meta componentsJoinedByString:@"    "] sizeWithAttributes:at].width + 26 * k;
        chipLayer.string = c;
        chipLayer.frame = CGRectMake(x, subLayer.frame.origin.y + 2 * k, (LMTextWidth(c, 22, NO) + 26) * k, 32 * k);
        chipLayer.hidden = NO;
    } else {
        chipLayer.hidden = YES;
    }
    summaryLayer.string = [it string:@"summary"] ? [it string:@"summary"] : @"";
    cast = [castFor objectForKey:[it ratingKey] ? [it ratingKey] : @""];
    castLayer.string = cast ? cast : @"";
    [CATransaction commit];
}

- (void)showFocus:(BOOL)animate
{
    int r;
    LMEntry *f = [self focused];
    [CATransaction begin];
    [CATransaction setValue:[NSNumber numberWithFloat:animate ? 0.2f : 0] forKey:kCATransactionAnimationDuration];
    if (!animate)
        [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    if (focusRow < (int)[rowViews count]) {
        double top = [[[rowViews objectAtIndex:focusRow] objectForKey:@"top"] doubleValue];
        rowsLayer.position = CGPointMake(0, top - FOCUS_TOP * k);
    }
    for (r = 0; r < (int)[rowViews count]; r++) {
        NSDictionary *rv = [rowViews objectAtIndex:r];
        NSArray *cards = [rv objectForKey:@"cards"];
        CALayer *strip = [rv objectForKey:@"strip"];
        int col = r == focusRow ? focusCol : [[lastCol objectForKey:[[rows objectAtIndex:r] identifier]] intValue], c;
        double step = [[rv objectForKey:@"step"] doubleValue];
        strip.position = CGPointMake(LEFT * k - col * step, strip.position.y);
        for (c = 0; c < (int)[cards count]; c++) {
            CALayer *card = [cards objectAtIndex:c];
            BOOL on = r == focusRow && c == focusCol && !inTabs;
            card.borderWidth = on ? 6 * k : 0;
            card.borderColor = LMGrey(1, 1);
            card.zPosition = on ? 4 : 0;
            if (on)
                [card setTransform:CATransform3DMakeScale(1.06, 1.06, 1)];
            else
                [card setTransform:CATransform3DIdentity];
        }
        ((CALayer *)[rv objectForKey:@"layer"]).hidden = r < focusRow;     /* rows above scroll away */
    }
    [CATransaction commit];
    [self setHeroText:f];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(loadHero) object:nil];
    [self performSelector:@selector(loadHero) withObject:nil afterDelay:animate ? 0.35 : 0];
}

/* once the focus rests: the art on the right, and the cast (the hubs leave it out) */
- (void)loadHero
{
    LMEntry *f = [self focused];
    NSImage *img;
    PKItem *it = [f item];
    if (!f || f == backdropFor)
        return;
    [backdropFor release];
    backdropFor = [f retain];
    if ([f fanartPath] && (img = [[LMArt shared] hero:[f fanartPath] client:[[f server] client] for:self selector:@selector(gotHero:)]))
        [self gotHero:img];
    if ([it ratingKey] && ![castFor objectForKey:[it ratingKey]] && [delegate respondsToSelector:@selector(library)])
        [[delegate library] loadPage:[NSString stringWithFormat:@"/library/metadata/%@", [it ratingKey]] query:nil
                              server:[f server] start:0 count:1 tag:[it ratingKey] for:self selector:@selector(gotDetails:)];
}

- (void)gotDetails:(NSDictionary *)r
{
    NSArray *en = [r objectForKey:@"entries"];
    NSArray *roles;
    NSMutableArray *names = [NSMutableArray array];
    NSEnumerator *e;
    NSDictionary *d;
    if (![en count] || ![r objectForKey:@"tag"])
        return;
    roles = [[[[en objectAtIndex:0] item] dictionary] objectForKey:@"Role"];
    e = [roles isKindOfClass:[NSArray class]] ? [roles objectEnumerator] : nil;
    while ((d = [e nextObject]) && [names count] < 3)
        if (str([d objectForKey:@"tag"]))
            [names addObject:str([d objectForKey:@"tag"])];
    [castFor setObject:[names componentsJoinedByString:@", "] forKey:[r objectForKey:@"tag"]];
    if ([[[[self focused] item] ratingKey] isEqual:[r objectForKey:@"tag"]]) {
        [CATransaction begin];
        [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
        castLayer.string = [names componentsJoinedByString:@", "];
        [CATransaction commit];
    }
}

- (void)gotHero:(NSImage *)img
{
    CALayer *to = frontIsA ? backB : backA, *from = frontIsA ? backA : backB;
    CGImageRef cg;
    if (backdropFor != [self focused])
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
    [CATransaction setValue:[NSNumber numberWithFloat:0.5f] forKey:kCATransactionAnimationDuration];
    to.opacity = 1;
    from.opacity = 0;
    [CATransaction commit];
    frontIsA = !frontIsA;
}

- (void)moveRow:(int)d
{
    int to = focusRow + d;
    if (to < 0 || to >= (int)[rows count])
        return;
    [lastCol setObject:[NSNumber numberWithInt:focusCol] forKey:[[rows objectAtIndex:focusRow] identifier]];
    focusRow = to;
    focusCol = [[lastCol objectForKey:[[rows objectAtIndex:focusRow] identifier]] intValue];
    if (focusCol >= (int)[[[rows objectAtIndex:focusRow] entries] count])
        focusCol = 0;
    [self showFocus:YES];
}

- (void)moveCol:(int)d
{
    int n = focusRow < (int)[rows count] ? (int)[[[rows objectAtIndex:focusRow] entries] count] : 0;
    int to = focusCol + d;
    if (to < 0 || to >= n)
        return;
    focusCol = to;
    [lastCol setObject:[NSNumber numberWithInt:focusCol] forKey:[[rows objectAtIndex:focusRow] identifier]];
    [self showFocus:YES];
}

- (void)note:(NSString *)text
{
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    noteLayer.string = text;
    {   /* the pill fits the text */
        CGRect f = noteLayer.frame;
        f.size.width = MIN([self bounds].size.width - 2 * LEFT * k, (LMTextWidth(text, 26, NO) + 56) * k);
        noteLayer.frame = f;
    }
    noteLayer.opacity = 1;
    [CATransaction commit];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideNote) object:nil];
    [self performSelector:@selector(hideNote) withObject:nil afterDelay:3];
}

- (void)hideNote
{
    noteLayer.opacity = 0;
}

- (BOOL)performAction:(LMAction)a
{
    if (inTabs) {
        if (a == LMActLeft && tabFocus == 0)
            return NO;                  /* the edge: the rail */
        if (a == LMActLeft) tabFocus--;
        else if (a == LMActRight && tabFocus < (int)[tabLayers count] - 1) tabFocus++;
        else if (a == LMActDown || a == LMActBack) inTabs = NO;
        else if (a == LMActSelect) {
            inTabs = NO;
            if (tabFocus != tabActive && [delegate respondsToSelector:@selector(home:tab:)])
                [delegate home:self tab:tabFocus];
        }
        [self showTabs];
        [self showFocus:YES];
        return YES;
    }
    if (a == LMActUp && focusRow == 0 && [tabLayers count]) {
        inTabs = YES;                   /* up from the first row: the tabs */
        tabFocus = tabActive;
        [self showTabs];
        [self showFocus:YES];
        return YES;
    }
    switch (a) {
    case LMActLeft:
        if (focusCol == 0)
            return NO;                  /* the edge: the rail takes it */
        [self moveCol:-1];
        return YES;
    case LMActRight: [self moveCol:1]; return YES;
    case LMActDown: [self moveRow:1]; return YES;
    case LMActUp: [self moveRow:-1]; return YES;
    case LMActSelect:
        if ([self focused] && [delegate respondsToSelector:@selector(homeOpen:)])
            [delegate homeOpen:[self focused]];
        return YES;
    case LMActBack:
        if ([delegate respondsToSelector:@selector(homeBack)])
            [delegate homeBack];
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
@end
