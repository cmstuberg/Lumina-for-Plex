#import "LMTextEntryView.h"
#import "LMDraw.h"

#define COLS      10
#define KEY_W     88.0
#define KEY_H     60.0
#define KEY_GAP   10.0
#define KEY_TOP   400.0
#define FIELD_TOP 230.0
#define FIELD_H   140.0
#define MAX_LEN   1000            /* Plex Web caps a report's text too */
#define SHOW_LEN  260             /* longer messages show their end */

typedef struct { const char *label; int span; } LMKey;

/* rows of keys on a 10-column grid; a key is one label (or a word for wide keys) */
static const LMKey kRows[][COLS] = {
    { {"a",1},{"b",1},{"c",1},{"d",1},{"e",1},{"f",1},{"g",1},{"h",1},{"i",1},{"j",1} },
    { {"k",1},{"l",1},{"m",1},{"n",1},{"o",1},{"p",1},{"q",1},{"r",1},{"s",1},{"t",1} },
    { {"u",1},{"v",1},{"w",1},{"x",1},{"y",1},{"z",1},{".",1},{",",1},{"?",1},{"!",1} },
    { {"1",1},{"2",1},{"3",1},{"4",1},{"5",1},{"6",1},{"7",1},{"8",1},{"9",1},{"0",1} },
    { {"'",1},{"-",1},{":",1},{"(",1},{")",1},{"@",1},{"/",1},{"&",1},{"\"",1},{"#",1} },
    { {"Shift",2},{"Space",4},{"Delete",2},{"Clear",2} },
    { {"Send",5},{"Cancel",5} },
};
#define ROWS ((int)(sizeof(kRows) / sizeof(kRows[0])))

static int keysIn(int r)
{
    int n = 0, cols = 0;
    while (n < COLS && cols < COLS && kRows[r][n].label) {
        cols += kRows[r][n].span;
        n++;
    }
    return n;
}

static int firstCol(int r, int i)
{
    int c = 0, j;
    for (j = 0; j < i; j++)
        c += kRows[r][j].span;
    return c;
}

/* the key in row r under grid column col */
static int keyAt(int r, int col)
{
    int i, n = keysIn(r);
    for (i = 0; i < n; i++)
        if (col < firstCol(r, i) + kRows[r][i].span)
            return i;
    return n - 1;
}

@implementation LMTextEntryView

- (CGRect)rx:(double)x top:(double)top w:(double)w h:(double)h
{
    return CGRectMake(x * k, [self bounds].size.height - (top + h) * k, w * k, h * k);
}

- (CATextLayer *)text:(double)size bold:(BOOL)bold white:(double)w
{
    CATextLayer *t = [CATextLayer layer];
    t.font = (CFTypeRef)(bold ? [NSFont boldSystemFontOfSize:size] : [NSFont systemFontOfSize:size]);
    t.fontSize = size;
    t.foregroundColor = LMGrey(w, 1);
    t.anchorPoint = CGPointMake(0, 0);
    return t;
}

- (double)left
{
    return ([self bounds].size.width / k - (COLS * (KEY_W + KEY_GAP) - KEY_GAP)) / 2;
}

- (id)initWithFrame:(NSRect)f
{
    if ((self = [super initWithFrame:f])) {
        int r, i;
        double L, fw;
        k = f.size.height / 1080.0;
        text = [[NSMutableString alloc] init];
        keyLayers = [[NSMutableArray alloc] init];
        root = [[CALayer layer] retain];
        root.frame = CGRectMake(0, 0, f.size.width, f.size.height);
        root.backgroundColor = (CGColorRef)[(id)CGColorCreateGenericRGB(0.17, 0.175, 0.2, 0.985) autorelease];
        L = [self left];
        fw = COLS * (KEY_W + KEY_GAP) - KEY_GAP;
        titleL = LMPillText(50 * k, NO, 0.95);
        titleL.frame = CGRectMake(0, f.size.height - 150 * k, f.size.width, 70 * k);
        [root addSublayer:titleL];
        subL = LMPillText(28 * k, NO, 0.7);
        subL.frame = CGRectMake(0, f.size.height - 196 * k, f.size.width, 40 * k);
        [root addSublayer:subL];
        fieldBg = [CALayer layer];
        fieldBg.anchorPoint = CGPointMake(0, 0);
        fieldBg.frame = [self rx:L top:FIELD_TOP w:fw h:FIELD_H];
        fieldBg.backgroundColor = LMGrey(1, 0.1);
        fieldBg.cornerRadius = 6 * k;
        [root addSublayer:fieldBg];
        textL = [self text:28 * k bold:NO white:1];
        textL.wrapped = YES;
        textL.frame = [self rx:L + 18 top:FIELD_TOP + 14 w:fw - 36 h:FIELD_H - 28];
        [root addSublayer:textL];
        countL = [self text:20 * k bold:NO white:0.5];
        countL.alignmentMode = kCAAlignmentRight;
        countL.frame = [self rx:L top:FIELD_TOP + FIELD_H + 8 w:fw h:28];
        [root addSublayer:countL];
        keyHighlight = [CALayer layer];
        keyHighlight.anchorPoint = CGPointMake(0, 0);
        keyHighlight.backgroundColor = LMGrey(1, 1);
        keyHighlight.cornerRadius = 6 * k;
        [root addSublayer:keyHighlight];
        for (r = 0; r < ROWS; r++)
            for (i = 0; i < keysIn(r); i++) {
                CATextLayer *t = LMPillText((kRows[r][i].span > 1 ? 24 : 30) * k, NO, 0.9);
                t.backgroundColor = LMGrey(1, 0.07);
                t.cornerRadius = 6 * k;
                t.frame = [self rx:L + firstCol(r, i) * (KEY_W + KEY_GAP)
                               top:KEY_TOP + r * (KEY_H + KEY_GAP) + (r == ROWS - 1 ? 16 : 0)
                                 w:kRows[r][i].span * (KEY_W + KEY_GAP) - KEY_GAP h:KEY_H];
                [root addSublayer:t];
                [keyLayers addObject:t];
            }
        noteL = LMPillText(26 * k, NO, 0.85);
        noteL.frame = [self rx:0 top:KEY_TOP + ROWS * (KEY_H + KEY_GAP) + 36 w:f.size.width / k h:40];
        [root addSublayer:noteL];
        [self setLayer:root];
        [self setWantsLayer:YES];
        [self setHidden:YES];
    }
    return self;
}

- (void)dealloc
{
    [root release]; [keyLayers release]; [text release]; [sendLabel release];
    [super dealloc];
}

- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)isOpaque { return YES; }
- (NSString *)text { return [[text copy] autorelease]; }

- (CATextLayer *)layerFor:(int)r key:(int)i
{
    int n = 0, j;
    for (j = 0; j < r; j++)
        n += keysIn(j);
    return [keyLayers objectAtIndex:n + i];
}

- (NSString *)labelFor:(int)r key:(int)i
{
    NSString *l = [NSString stringWithUTF8String:kRows[r][i].label];
    if (r == ROWS - 1 && i == 0 && sendLabel)
        return sendLabel;
    if (shift && [l length] == 1 && [[NSCharacterSet lowercaseLetterCharacterSet] characterIsMember:[l characterAtIndex:0]])
        return [l uppercaseString];
    if (shift && [l isEqual:@"Shift"])
        return @"SHIFT";
    return l;
}

- (void)layoutKeys
{
    int r, i;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    for (r = 0; r < ROWS; r++)
        for (i = 0; i < keysIn(r); i++) {
            CATextLayer *t = [self layerFor:r key:i];
            BOOL on = r == kr && i == kc;
            t.string = [self labelFor:r key:i];
            t.foregroundColor = on ? LMGrey(0.08, 1) : LMGrey(busy ? 0.4 : 0.9, 1);
            if (on)
                keyHighlight.frame = t.frame;
        }
    keyHighlight.hidden = busy;
    [CATransaction commit];
}

- (void)showText
{
    NSString *s = [text length] > SHOW_LEN ? [@"\u2026" stringByAppendingString:[text substringFromIndex:[text length] - SHOW_LEN]] : text;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    textL.string = [s stringByAppendingString:@"\u258F"];          /* a thin cursor at the end */
    countL.string = [NSString stringWithFormat:@"%d / %d", (int)[text length], MAX_LEN];
    [CATransaction commit];
}

- (void)note:(NSString *)n
{
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    noteL.string = n ? n : @"";
    [CATransaction commit];
}

- (void)showTitle:(NSString *)title subtitle:(NSString *)sub text:(NSString *)initial
             send:(NSString *)label allowEmpty:(BOOL)empty
           target:(id)t sent:(SEL)s cancelled:(SEL)x
{
    [text setString:initial ? initial : @""];
    [sendLabel autorelease];
    sendLabel = [label copy];
    target = t;
    sent = s;
    cancelled = x;
    allowEmpty = empty;
    busy = NO;
    shift = NO;
    kr = 0;
    kc = 0;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    titleL.string = title ? title : @"";
    subL.string = sub ? sub : @"";
    [CATransaction commit];
    [self note:nil];
    [self showText];
    [self layoutKeys];
    [self setHidden:NO];
    [[self window] makeFirstResponder:self];
}

- (void)setBusy:(BOOL)b note:(NSString *)n
{
    busy = b;
    [self note:n];
    [self layoutKeys];
}

- (void)append:(NSString *)s
{
    if ([text length] + [s length] > MAX_LEN) {
        [self note:@"That's as long as a message can be"];
        return;
    }
    [text appendString:s];
    [self note:nil];
    [self showText];
}

- (void)typeText:(NSString *)s
{
    if (!busy && s)
        [self append:s];
}

- (void)cancel
{
    [self setHidden:YES];
    if (target && cancelled)
        [target performSelector:cancelled];
}

- (void)send
{
    NSString *t = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (![t length] && !allowEmpty) {
        [self note:@"Write a message first"];
        return;
    }
    if (target && sent)
        [target performSelector:sent withObject:t];
}

- (void)pressKey
{
    NSString *l = [NSString stringWithUTF8String:kRows[kr][kc].label];
    if ([l isEqual:@"Send"]) { [self send]; return; }
    if ([l isEqual:@"Cancel"]) { [self cancel]; return; }
    if ([l isEqual:@"Shift"]) { shift = !shift; [self layoutKeys]; return; }
    if ([l isEqual:@"Space"]) { [self append:@" "]; return; }
    if ([l isEqual:@"Delete"]) {
        if ([text length])
            [text deleteCharactersInRange:NSMakeRange([text length] - 1, 1)];
        [self showText];
        return;
    }
    if ([l isEqual:@"Clear"]) { [text setString:@""]; [self showText]; return; }
    [self append:[self labelFor:kr key:kc]];
}

- (BOOL)performAction:(LMAction)a
{
    int col;
    if (busy)
        return YES;
    col = firstCol(kr, kc);
    switch (a) {
    case LMActUp:
        if (kr > 0) { kr--; kc = keyAt(kr, col); }
        break;
    case LMActDown:
        if (kr < ROWS - 1) { kr++; kc = keyAt(kr, col); }
        break;
    case LMActLeft:
        if (kc > 0) kc--;
        break;
    case LMActRight:
        if (kc < keysIn(kr) - 1) kc++;
        break;
    case LMActSelect:
        [self pressKey];
        return YES;
    case LMActBack:
    case LMActMenu:
        [self cancel];
        return YES;
    default:
        return YES;            /* the page keeps the keyboard while it's open */
    }
    [self layoutKeys];
    return YES;
}

- (void)keyDown:(NSEvent *)e
{
    NSString *ch = [e characters];
    unichar c = [ch length] ? [ch characterAtIndex:0] : 0;
    if (busy)
        return;
    if (c == 0x7f || c == 0x08) {                         /* Backspace */
        if ([text length])
            [text deleteCharactersInRange:NSMakeRange([text length] - 1, 1)];
        [self showText];
        return;
    }
    if (c >= 0x20 && c < 0xF700 && c != 0x7f && !([e modifierFlags] & NSCommandKeyMask)) {
        [self append:ch];                                  /* a real keyboard types straight in */
        return;
    }
    [self performAction:LMActionForKey(e)];
}
@end
