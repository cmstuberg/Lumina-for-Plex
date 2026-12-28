#import "LMChoiceView.h"
#import "LMDraw.h"

#define ROWS     9           /* visible at once */
#define ROW_H    64.0
#define BTN_W    760.0
#define BTN_H    52.0
#define FIRST    250.0
#define PIC      400.0       /* the picture (a QR code): square, left of the buttons */
#define PIC_GAP  60.0
#define PIC_BTN  560.0       /* button width beside a picture */

@implementation LMChoiceView

- (id)initWithFrame:(NSRect)f
{
    if ((self = [super initWithFrame:f])) {
        int i;
        k = f.size.height / 1080.0;
        root = [[CALayer layer] retain];
        root.frame = CGRectMake(0, 0, f.size.width, f.size.height);
        root.backgroundColor = (CGColorRef)[(id)CGColorCreateGenericRGB(0.17, 0.175, 0.2, 0.985) autorelease];
        titleL = LMPillText(56 * k, NO, 0.95);
        titleL.frame = CGRectMake(0, f.size.height - 180 * k, f.size.width, 80 * k);
        subL = LMPillText(30 * k, NO, 0.85);
        subL.frame = CGRectMake(0, f.size.height - 226 * k, f.size.width, 44 * k);
        [root addSublayer:titleL];
        [root addSublayer:subL];
        highlight = [CALayer layer];
        highlight.anchorPoint = CGPointMake(0, 0);
        highlight.backgroundColor = LMGrey(1, 1);
        highlight.cornerRadius = 4 * k;
        rowLayers = [[NSMutableArray alloc] init];
        for (i = 0; i < ROWS; i++) {
            CALayer *bg = [CALayer layer];
            CATextLayer *t = LMPillText(28 * k, NO, 0.95);
            bg.anchorPoint = CGPointMake(0, 0);
            bg.backgroundColor = LMGrey(1, 0.08);
            bg.cornerRadius = 4 * k;
            [root addSublayer:bg];
            [rowLayers addObject:[NSArray arrayWithObjects:bg, t, nil]];
        }
        [root addSublayer:highlight];
        for (i = 0; i < ROWS; i++)
            [root addSublayer:[[rowLayers objectAtIndex:i] objectAtIndex:1]];
        picL = [CALayer layer];
        picL.anchorPoint = CGPointMake(0, 0);
        picL.hidden = YES;
        picL.magnificationFilter = kCAFilterNearest;     /* a QR code stays crisp */
        [root addSublayer:picL];
        capL = LMPillText(26 * k, NO, 0.85);
        capL.hidden = YES;
        [root addSublayer:capL];
        [self setLayer:root];
        [self setWantsLayer:YES];
        [self setHidden:YES];
    }
    return self;
}

- (void)dealloc { [root release]; [rowLayers release]; [choices release]; [super dealloc]; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)isOpaque { return YES; }

- (void)layoutRows
{
    double W = [self bounds].size.width, H = [self bounds].size.height, y0 = [subL.string length] ? FIRST : FIRST - 40;
    double bw = picL.hidden ? BTN_W : PIC_BTN;
    double bx = picL.hidden ? (W - BTN_W * k) / 2 : (W - (PIC + PIC_GAP + PIC_BTN) * k) / 2 + (PIC + PIC_GAP) * k;
    int i, n = (int)[choices count];
    if (focus < offset)
        offset = focus;
    else if (focus >= offset + ROWS)
        offset = focus - ROWS + 1;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    for (i = 0; i < ROWS; i++) {
        CALayer *bg = [[rowLayers objectAtIndex:i] objectAtIndex:0];
        CATextLayer *t = [[rowLayers objectAtIndex:i] objectAtIndex:1];
        int idx = offset + i;
        CGRect r = CGRectMake(bx, H - (y0 + i * ROW_H + BTN_H) * k, bw * k, BTN_H * k);
        bg.hidden = idx >= n;
        t.hidden = idx >= n;
        if (idx < n) {
            bg.frame = r;
            t.frame = r;
            t.string = [choices objectAtIndex:idx];
            t.foregroundColor = LMGrey(idx == focus ? 0.08 : 0.95, 1);
            if (idx == focus)
                highlight.frame = r;
        }
    }
    highlight.hidden = n == 0;
    [CATransaction commit];
}

- (void)showTitle:(NSString *)title subtitle:(NSString *)sub choices:(NSArray *)list focus:(int)f
           target:(id)t chose:(SEL)c cancelled:(SEL)x
{
    [choices autorelease];
    choices = [list retain];
    target = t;
    chose = c;
    cancelled = x;
    focus = MAX(0, MIN((int)[list count] - 1, f));
    offset = 0;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    titleL.string = title ? title : @"";
    subL.string = sub ? sub : @"";
    picL.hidden = YES;                /* a picture is for one page only (setPicture: after this) */
    picL.contents = nil;
    capL.hidden = YES;
    [CATransaction commit];
    [self layoutRows];
    [self setHidden:NO];
    [[self window] makeFirstResponder:self];
}

- (void)setPicture:(CGImageRef)img caption:(NSString *)cap
{
    double W = [self bounds].size.width, H = [self bounds].size.height;
    double y0 = [subL.string length] ? FIRST : FIRST - 40;
    double x = (W - (PIC + PIC_GAP + PIC_BTN) * k) / 2;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    picL.contents = (id)img;
    picL.frame = CGRectMake(x, H - (y0 + PIC) * k, PIC * k, PIC * k);
    picL.hidden = img == NULL;
    capL.string = cap ? cap : @"";
    capL.frame = CGRectMake(x - 60 * k, H - (y0 + PIC + 60) * k, (PIC + 120) * k, 40 * k);
    capL.hidden = img == NULL || ![cap length];
    [CATransaction commit];
    [self layoutRows];
}

- (id)target
{
    return target;
}

- (NSArray *)choices { return choices; }

- (void)setChoices:(NSArray *)list
{
    [choices autorelease];
    choices = [list retain];
    focus = MIN(focus, (int)[list count] - 1);
    [self layoutRows];
}

- (BOOL)performAction:(LMAction)a
{
    switch (a) {
    case LMActUp:
        if (focus > 0) { focus--; [self layoutRows]; }
        return YES;
    case LMActDown:
        if (focus < (int)[choices count] - 1) { focus++; [self layoutRows]; }
        return YES;
    case LMActLeft:                     /* long lists (706 channels): a page at a time */
        focus = MAX(0, focus - ROWS);
        [self layoutRows];
        return YES;
    case LMActRight:
        focus = MIN((int)[choices count] - 1, focus + ROWS);
        [self layoutRows];
        return YES;
    case LMActSelect:
        if (target && chose)
            [target performSelector:chose withObject:[NSNumber numberWithInt:focus]];
        return YES;
    case LMActBack:
    case LMActMenu:
        [self setHidden:YES];
        if (target && cancelled)
            [target performSelector:cancelled];
        return YES;
    default:
        return YES;            /* the page keeps the keyboard while it's open */
    }
}

- (void)keyDown:(NSEvent *)e
{
    [self performAction:LMActionForKey(e)];
}
@end
