#import "LMSearchView.h"
#import "LMLibrary.h"
#import "LMArt.h"
#import "LMDraw.h"

#define KEY_LEFT    130.0       /* the keyboard's left edge (the rail is 88 wide) */
#define KEY_TOP     250.0
#define KEY_W       84.0
#define KEY_H       64.0
#define KEY_GAP     10.0
#define KCOLS       6
#define KROWS       7           /* 6 rows of letters and digits, then Space / Delete / Clear */
#define RES_LEFT    760.0
#define RES_TOP     150.0
#define ROW_H       300.0
#define CARD_W      140.0
#define CARD_H      210.0
#define CARD_GAP    22.0

@interface LMSearchCardLoader : NSObject {
@public
    CALayer *layer;
    int      w, h;
    double   radius;
}
- (void)got:(NSImage *)img;
@end

@implementation LMSearchCardLoader
- (void)got:(NSImage *)img
{
    CGImageRef cg = LMCardImage(img, w, h, radius);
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

static NSString *keyLabel(int r, int c)
{
    static const char *keys = "abcdefghijklmnopqrstuvwxyz1234567890";
    if (r < 6)
        return [NSString stringWithFormat:@"%c", keys[r * KCOLS + c]];
    if (c <= 2) return @"Space";
    if (c <= 4) return @"Delete";
    return @"Clear";
}

@interface LMSearchView (Private)
- (void)layoutKeys;
- (void)layoutResults;
- (void)showQuery;
@end

@implementation LMSearchView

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

/* a rect in 1080-high points from the top left */
- (CGRect)rx:(double)x top:(double)top w:(double)w h:(double)h
{
    return CGRectMake(x * k, [self bounds].size.height - (top + h) * k, w * k, h * k);
}

- (id)initWithFrame:(NSRect)f
{
    if ((self = [super initWithFrame:f])) {
        int r, c;
        k = f.size.height / 1080.0;
        query = [[NSMutableString alloc] init];
        keyLayers = [[NSMutableArray alloc] init];
        rowViews = [[NSMutableArray alloc] init];
        loaders = [[NSMutableArray alloc] init];
        root = [[CALayer layer] retain];
        root.frame = CGRectMake(0, 0, f.size.width, f.size.height);
        root.backgroundColor = LMSlate();
        titleL = [self text:46 * k bold:YES white:1];
        titleL.frame = [self rx:KEY_LEFT top:60 w:560 h:60];
        titleL.string = @"Search";
        [root addSublayer:titleL];
        fieldBg = [CALayer layer];                      /* the query field */
        fieldBg.anchorPoint = CGPointMake(0, 0);
        fieldBg.frame = [self rx:KEY_LEFT top:150 w:KCOLS * (KEY_W + KEY_GAP) - KEY_GAP h:66];
        fieldBg.backgroundColor = LMGrey(1, 0.1);
        fieldBg.cornerRadius = 6 * k;                   /* a plain colour: allowed */
        [root addSublayer:fieldBg];
        queryL = [self text:32 * k bold:NO white:1];
        queryL.frame = [self rx:KEY_LEFT + 18 top:164 w:KCOLS * (KEY_W + KEY_GAP) - 40 h:42];
        [root addSublayer:queryL];
        keysLayer = [CALayer layer];
        keysLayer.anchorPoint = CGPointMake(0, 0);
        keysLayer.frame = root.frame;
        [root addSublayer:keysLayer];
        keyHighlight = [CALayer layer];
        keyHighlight.anchorPoint = CGPointMake(0, 0);
        keyHighlight.backgroundColor = LMGrey(1, 1);
        keyHighlight.cornerRadius = 6 * k;
        [keysLayer addSublayer:keyHighlight];
        for (r = 0; r < KROWS; r++)
            for (c = 0; c < KCOLS; c++) {
                CATextLayer *t = LMPillText((r < 6 ? 30 : 24) * k, NO, 0.9);
                t.string = keyLabel(r, c);
                t.backgroundColor = LMGrey(1, 0.07);
                t.cornerRadius = 6 * k;
                [keysLayer addSublayer:t];
                [keyLayers addObject:t];
            }
        resultsLayer = [CALayer layer];
        resultsLayer.anchorPoint = CGPointMake(0, 0);
        resultsLayer.frame = root.frame;
        [root addSublayer:resultsLayer];
        noteL = [self text:28 * k bold:NO white:0.6];
        noteL.frame = [self rx:RES_LEFT top:RES_TOP w:(f.size.width / k) - RES_LEFT - 60 h:40];
        [root addSublayer:noteL];
        [self setLayer:root];
        [self setWantsLayer:YES];
        [self layoutKeys];
        [self showQuery];
    }
    return self;
}

- (void)dealloc
{
    [root release]; [keyLayers release]; [rowViews release]; [loaders release]; [rows release]; [query release];
    [library release];
    [super dealloc];
}

- (void)setDelegate:(id)d { delegate = d; }
- (void)setLibrary:(LMLibrary *)l { [library autorelease]; library = [l retain]; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)isOpaque { return YES; }
- (void)takeFocus { area = 0; [self layoutKeys]; [self layoutResults]; }

/* ---- the keyboard ---- */

- (void)layoutKeys
{
    int r, c;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    for (r = 0; r < KROWS; r++)
        for (c = 0; c < KCOLS; c++) {
            CATextLayer *t = [keyLayers objectAtIndex:r * KCOLS + c];
            double x = KEY_LEFT + c * (KEY_W + KEY_GAP), w = KEY_W;
            BOOL on = area == 0 && r == kr && (r < 6 ? c == kc : [keyLabel(r, c) isEqual:keyLabel(kr, kc)]);
            if (r == 6) {                    /* wide keys: one layer shows, its twins hide */
                int first = c <= 2 ? 0 : (c <= 4 ? 3 : 5), span = c <= 2 ? 3 : (c <= 4 ? 2 : 1);
                t.hidden = c != first;
                x = KEY_LEFT + first * (KEY_W + KEY_GAP);
                w = span * (KEY_W + KEY_GAP) - KEY_GAP;
            }
            t.frame = [self rx:x top:KEY_TOP + r * (KEY_H + KEY_GAP) w:w h:KEY_H];
            t.foregroundColor = on ? LMGrey(0.08, 1) : LMGrey(0.9, 1);
            if (on && !t.hidden)
                keyHighlight.frame = t.frame;
        }
    keyHighlight.hidden = area != 0;
    [CATransaction commit];
}

- (void)showQuery
{
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    queryL.string = [query length] ? [query stringByAppendingString:@"|"] : @"|";
    queryL.foregroundColor = LMGrey(1, 1);
    if (![query length]) {
        noteL.string = @"Type to search your libraries";
        noteL.hidden = NO;
    }
    [CATransaction commit];
}

- (void)runSearch
{
    if ([query length] < 1) {
        [rows release];
        rows = nil;
        rebuild = YES;
        area = 0;
        [self layoutResults];
        return;
    }
    generation++;
    [library search:[[query copy] autorelease] for:self selector:@selector(gotResults:)];
}

- (void)gotResults:(NSDictionary *)r
{
    if (![[r objectForKey:@"query"] isEqual:query])
        return;                               /* typed on since: a newer search is coming */
    [rows release];
    rows = [[r objectForKey:@"rows"] retain];
    rebuild = YES;
    focusRow = 0;
    focusCol = 0;
    [self layoutResults];
}

- (void)queryChanged
{
    [self showQuery];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(runSearch) object:nil];
    [self performSelector:@selector(runSearch) withObject:nil afterDelay:0.5];
}

- (void)typeKey
{
    NSString *l = keyLabel(kr, kc);
    if ([l isEqual:@"Space"])
        [query appendString:@" "];
    else if ([l isEqual:@"Delete"]) {
        if ([query length])
            [query deleteCharactersInRange:NSMakeRange([query length] - 1, 1)];
    } else if ([l isEqual:@"Clear"])
        [query setString:@""];
    else
        [query appendString:l];
    [self queryChanged];
}

/* ---- results ---- */

- (void)layoutResults
{
    double W = [self bounds].size.width / k;
    int i, j, maxRows = 3;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    if (rebuild) {
        /* a new result set: build its rows once (cards are reused while moving) */
        rebuild = NO;
        for (i = 0; i < (int)[rowViews count]; i++)
            [[[rowViews objectAtIndex:i] objectForKey:@"layer"] removeFromSuperlayer];
        [rowViews removeAllObjects];
        [loaders removeAllObjects];
    }
    if ([rows count] && ![rowViews count]) {
        for (i = 0; i < (int)[rows count] && i < 12; i++) {
            LMRow *row = [rows objectAtIndex:i];
            CALayer *rl = [CALayer layer], *strip = [CALayer layer];
            CATextLayer *head = [self text:28 * k bold:YES white:1];
            NSMutableArray *cards = [NSMutableArray array];
            NSArray *en = [row entries];
            rl.anchorPoint = CGPointMake(0, 0);
            strip.anchorPoint = CGPointMake(0, 0);
            head.string = [row title];
            head.frame = CGRectMake(0, (CARD_H + 64) * k, (W - RES_LEFT - 40) * k, 38 * k);
            [rl addSublayer:head];
            for (j = 0; j < (int)[en count] && j < 20; j++) {
                LMEntry *e = [en objectAtIndex:j];
                CALayer *card = [CALayer layer];
                CATextLayer *cap = [self text:20 * k bold:NO white:0.8];
                LMSearchCardLoader *ld = [[[LMSearchCardLoader alloc] init] autorelease];
                NSImage *img;
                CGImageRef ph = LMPlaceholderImage([e title], (int)(CARD_W * k), (int)(CARD_H * k), 6 * k, k);
                card.anchorPoint = CGPointMake(0, 0);
                card.frame = CGRectMake(j * (CARD_W + CARD_GAP) * k, 40 * k, CARD_W * k, CARD_H * k);
                card.contents = (id)ph;
                CGImageRelease(ph);
                card.borderColor = LMGrey(1, 1);
                cap.string = [[[e item] typeName] isEqual:@"episode"] ? [[e item] title] : [e title];
                cap.frame = CGRectMake(j * (CARD_W + CARD_GAP) * k, 6 * k, CARD_W * k, 28 * k);
                [strip addSublayer:card];
                [strip addSublayer:cap];
                [cards addObject:card];
                ld->layer = [card retain];
                ld->w = (int)(CARD_W * k);
                ld->h = (int)(CARD_H * k);
                ld->radius = 6 * k;
                [loaders addObject:ld];
                img = [[LMArt shared] image:[e posterPath] client:[[e server] client] width:ld->w height:ld->h
                                        for:ld selector:@selector(got:)];
                if (img)
                    [ld got:img];
            }
            strip.frame = CGRectMake(0, 0, MAX(1, j) * (CARD_W + CARD_GAP) * k, (CARD_H + 40) * k);
            [rl addSublayer:strip];
            [resultsLayer addSublayer:rl];
            [rowViews addObject:[NSDictionary dictionaryWithObjectsAndKeys:rl, @"layer", strip, @"strip", cards, @"cards", nil]];
        }
    }
    /* place the rows: the focused one near the top, as on Home */
    for (i = 0; i < (int)[rowViews count]; i++) {
        NSDictionary *rv = [rowViews objectAtIndex:i];
        CALayer *rl = [rv objectForKey:@"layer"], *strip = [rv objectForKey:@"strip"];
        NSArray *cards = [rv objectForKey:@"cards"];
        int first = area == 1 ? MAX(0, focusRow - 1) : 0, slot = i - first;
        double top = RES_TOP + slot * ROW_H;
        rl.hidden = slot < 0 || slot >= maxRows;
        rl.frame = CGRectMake(RES_LEFT * k, [self bounds].size.height - (top + ROW_H) * k, (W - RES_LEFT) * k, ROW_H * k);
        {
            int col = i == focusRow ? focusCol : 0, visible = (int)((W - RES_LEFT - 60) / (CARD_W + CARD_GAP));
            int shift = MAX(0, col - visible + 1);
            strip.position = CGPointMake(-shift * (CARD_W + CARD_GAP) * k, 0);
        }
        for (j = 0; j < (int)[cards count]; j++)
            ((CALayer *)[cards objectAtIndex:j]).borderWidth = area == 1 && i == focusRow && j == focusCol ? 7 * k : 0;
    }
    if ([query length]) {
        noteL.hidden = [rows count] > 0;
        noteL.string = [NSString stringWithFormat:@"Nothing found for \u201c%@\u201d", query];
    }
    [CATransaction commit];
}

- (int)cardsInRow:(int)r
{
    return r < (int)[rowViews count] ? (int)[[[rowViews objectAtIndex:r] objectForKey:@"cards"] count] : 0;
}

/* ---- input ---- */

- (BOOL)performAction:(LMAction)a
{
    if (area == 0) {
        switch (a) {
        case LMActUp:    if (kr > 0) kr--; break;
        case LMActDown:  if (kr < KROWS - 1) kr++; break;
        case LMActLeft:
            if (kr == 6 && kc >= 3) { kc = kc <= 4 ? 0 : 3; break; }      /* wide keys: one step each */
            if (kc == 0) return NO;                                       /* the rail */
            kc--;
            break;
        case LMActRight: {
            int lastCol = kr == 6 ? 5 : KCOLS - 1;
            if (kr == 6 && kc < 5) { kc = kc <= 2 ? 3 : 5; break; }
            if (kc >= lastCol && [rowViews count]) { area = 1; [self layoutResults]; }
            else if (kc < lastCol) kc++;
            break;
        }
        case LMActSelect: [self typeKey]; break;
        case LMActBack:
            if ([delegate respondsToSelector:@selector(searchBack)])
                [delegate searchBack];
            return YES;
        default: return YES;
        }
        [self layoutKeys];
        return YES;
    }
    switch (a) {
    case LMActUp:
        if (focusRow > 0) { focusRow--; focusCol = MIN(focusCol, [self cardsInRow:focusRow] - 1); }
        break;
    case LMActDown:
        if (focusRow < (int)[rowViews count] - 1) { focusRow++; focusCol = MIN(focusCol, [self cardsInRow:focusRow] - 1); }
        break;
    case LMActLeft:
        if (focusCol > 0) focusCol--;
        else { area = 0; [self layoutKeys]; }
        break;
    case LMActRight:
        if (focusCol < [self cardsInRow:focusRow] - 1) focusCol++;
        break;
    case LMActSelect:
        if (focusRow < (int)[rows count]) {
            NSArray *en = [[rows objectAtIndex:focusRow] entries];
            if (focusCol < (int)[en count] && [delegate respondsToSelector:@selector(searchOpen:)])
                [delegate searchOpen:[en objectAtIndex:focusCol]];
        }
        return YES;
    case LMActBack:
        area = 0;                    /* back to the keyboard first */
        [self layoutKeys];
        break;
    default:
        return YES;
    }
    [self layoutResults];
    return YES;
}

- (void)keyDown:(NSEvent *)e
{
    NSString *ch = [e characters];
    unichar c = [ch length] ? [ch characterAtIndex:0] : 0;
    if (c == 0x7f || c == 0x08) {                    /* Backspace */
        if ([query length]) {
            [query deleteCharactersInRange:NSMakeRange([query length] - 1, 1)];
            [self queryChanged];
        }
        return;
    }
    if (c < 0xF700 && c > 0x20 && [[NSCharacterSet alphanumericCharacterSet] characterIsMember:c]) {
        [query appendString:[ch lowercaseString]];   /* a real keyboard types straight in */
        [self queryChanged];
        return;
    }
    if (c == ' ' && area == 0) {
        [query appendString:@" "];
        [self queryChanged];
        return;
    }
    if (![self performAction:LMActionForKey(e)] && [delegate respondsToSelector:@selector(edgeLeft)])
        [delegate edgeLeft];
}
@end
