#import "LMDeskEntry.h"
#import "LMDeskStyle.h"
#import "LMDraw.h"

#define CARD_W   620.0
#define CARD_H   400.0
#define PAD      28.0
#define FIELD_H  190.0
#define MAX_LEN  1000
#define BTN_W    130.0
#define BTN_H    40.0

enum { KNone = 0, KSend, KCancel, KClose, KOutside, KField };

@interface LMDeskEntry (Private)
- (void)layoutAll;
- (void)showText;
- (void)send;
- (void)cancel;
@end

@implementation LMDeskEntry

- (id)initWithFrame:(NSRect)f
{
    if ((self = [super initWithFrame:f])) {
        text = [[NSMutableString alloc] init];
        hot = -1;
        root = [[CALayer layer] retain];
        root.frame = CGRectMake(0, 0, f.size.width, f.size.height);
        root.backgroundColor = LMGrey(0.05, 0.72);
        card = [CALayer layer];
        card.anchorPoint = CGPointMake(0, 0);
        card.backgroundColor = LMDeskPanel();
        card.cornerRadius = 6;
        [root addSublayer:card];
        titleL = LMDeskLabel(22, YES, 0.98);
        subL = LMDeskLabel(14, NO, 0.65);
        [card addSublayer:titleL];
        [card addSublayer:subL];
        field = [CALayer layer];
        field.anchorPoint = CGPointMake(0, 0);
        field.backgroundColor = LMGrey(0.12, 1);
        field.cornerRadius = 4;
        field.borderWidth = 1;
        field.borderColor = LMDeskGold();
        [card addSublayer:field];
        textL = LMDeskLabel(15, NO, 0.96);
        textL.wrapped = YES;
        textL.truncationMode = kCATruncationNone;
        [card addSublayer:textL];
        caret = [CALayer layer];
        caret.anchorPoint = CGPointMake(0, 0);
        caret.backgroundColor = LMGrey(1, 0.9);
        [card addSublayer:caret];
        countL = LMDeskLabel(13, NO, 0.5);
        countL.alignmentMode = kCAAlignmentRight;
        [card addSublayer:countL];
        noteL = LMDeskLabel(14, NO, 0.85);
        noteL.foregroundColor = LMDeskGold();
        [card addSublayer:noteL];
        sendBg = [CALayer layer];
        sendBg.anchorPoint = CGPointMake(0, 0);
        sendBg.backgroundColor = LMDeskGold();
        sendBg.cornerRadius = 4;
        [card addSublayer:sendBg];
        cancelBg = [CALayer layer];
        cancelBg.anchorPoint = CGPointMake(0, 0);
        cancelBg.backgroundColor = LMGrey(1, 0.1);
        cancelBg.cornerRadius = 4;
        [card addSublayer:cancelBg];
        sendT = LMPillText(15, YES, 0.08);
        cancelT = LMPillText(15, NO, 0.95);
        cancelT.string = @"Cancel";
        [card addSublayer:sendT];
        [card addSublayer:cancelT];
        {
            CGImageRef c = LMDeskCircle(30, 1, 1, 1, 0.14, 0, 1, 1, 1), x = LMIconImage(@"close", 14, 0.95, 0.95, 0.95, 1);
            closeBtn = [CALayer layer];
            closeBtn.anchorPoint = CGPointMake(0, 0);
            closeBtn.bounds = CGRectMake(0, 0, 30, 30);
            closeBtn.contents = (id)c;
            if (c) CGImageRelease(c);
            if (x) {
                CALayer *g = [CALayer layer];
                g.frame = CGRectMake(8, 8, 14, 14);
                g.contents = (id)x;
                [closeBtn addSublayer:g];
                CGImageRelease(x);
            }
            [card addSublayer:closeBtn];
        }
        [self setLayer:root];
        [self setWantsLayer:YES];
        [self setHidden:YES];
    }
    return self;
}

- (void)dealloc
{
    [root release]; [text release]; [sendLabel release]; [tracking release];
    [super dealloc];
}

- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)isOpaque { return NO; }
- (NSString *)text { return [[text copy] autorelease]; }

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
    [self layoutAll];
}

- (CGRect)cardRect
{
    double W = [self bounds].size.width, H = [self bounds].size.height;
    return CGRectMake(floor((W - CARD_W) / 2), floor((H - CARD_H) / 2), CARD_W, CARD_H);
}

- (CGRect)sendRect { return CGRectMake(CARD_W - PAD - BTN_W, PAD, BTN_W, BTN_H); }
- (CGRect)cancelRect { return CGRectMake(CARD_W - PAD - BTN_W * 2 - 12, PAD, BTN_W, BTN_H); }
- (CGRect)fieldRect { return CGRectMake(PAD, CARD_H - PAD - 30 - 24 - 14 - FIELD_H, CARD_W - PAD * 2, FIELD_H); }

- (void)layoutAll
{
    CGRect fr = [self fieldRect];
    CGRect c = [self cardRect];
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    card.frame = c;
    titleL.frame = CGRectMake(PAD, CARD_H - PAD - 30, CARD_W - PAD * 2 - 40, 28);
    subL.frame = CGRectMake(PAD, CARD_H - PAD - 30 - 22, CARD_W - PAD * 2, 18);
    closeBtn.frame = CGRectMake(CARD_W - 14 - 30, CARD_H - 14 - 30, 30, 30);
    field.frame = fr;
    textL.frame = CGRectMake(fr.origin.x + 14, fr.origin.y + 10, fr.size.width - 28, fr.size.height - 20);
    countL.frame = CGRectMake(fr.origin.x, fr.origin.y - 24, fr.size.width, 18);
    noteL.frame = CGRectMake(PAD, PAD + BTN_H + 18, CARD_W - PAD * 2 - 80, 18);
    sendBg.frame = [self sendRect];
    cancelBg.frame = [self cancelRect];
    sendT.frame = [self sendRect];
    cancelT.frame = [self cancelRect];
    sendBg.backgroundColor = hot == KSend && !busy ? LMDeskColor(0.96, 0.69, 0.1, 1) : LMDeskGold();
    sendBg.opacity = busy ? 0.5 : 1;
    cancelBg.backgroundColor = LMGrey(1, hot == KCancel ? 0.2 : 0.1);
    [CATransaction commit];
    [self showText];
}

- (void)showText
{
    CGRect fr = [self fieldRect];
    double tw = fr.size.width - 28, lineH = 20;
    NSString *s = [text length] ? [NSString stringWithString:text] : @"";
    int lines = 1;
    double h, lastW = 0;
    NSArray *words;
    int i;
    /* a rough wrap, to put the caret at the end of the last line */
    {
        NSMutableString *line = [NSMutableString string];
        words = [s componentsSeparatedByString:@" "];
        for (i = 0; i < (int)[words count]; i++) {
            NSString *w = [words objectAtIndex:i], *t = [line length] ? [NSString stringWithFormat:@"%@ %@", line, w] : w;
            if ([w rangeOfString:@"\n"].location != NSNotFound) {
                NSArray *parts = [w componentsSeparatedByString:@"\n"];
                int j;
                for (j = 0; j < (int)[parts count] - 1; j++) { lines++; [line setString:@""]; }
                [line setString:[parts lastObject]];
                continue;
            }
            if (LMTextWidth(t, 15, NO) > tw && [line length]) {
                lines++;
                [line setString:w];
            } else
                [line setString:t];
        }
        lastW = MIN(tw, LMTextWidth(line, 15, NO));
    }
    h = fr.size.height - 20;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    textL.string = s;
    textL.frame = CGRectMake(fr.origin.x + 14, fr.origin.y + 10, tw, h);
    textL.foregroundColor = LMGrey(0.96, 1);
    caret.frame = CGRectMake(fr.origin.x + 14 + lastW + 1, fr.origin.y + fr.size.height - 10 - lineH * lines + 2, 1.5, 17);
    caret.hidden = busy || lines * lineH > h;
    countL.string = [NSString stringWithFormat:@"%d / %d", (int)[text length], MAX_LEN];
    [CATransaction commit];
}

- (void)note:(NSString *)n
{
    noteL.string = n ? n : @"";
}

- (void)showTitle:(NSString *)title subtitle:(NSString *)sub text:(NSString *)initial
             send:(NSString *)label allowEmpty:(BOOL)empty
           target:(id)t sent:(SEL)s cancelled:(SEL)x
{
    target = t;
    sent = s;
    cancelled = x;
    allowEmpty = empty;
    busy = NO;
    hot = -1;
    [sendLabel autorelease];
    sendLabel = [label copy];
    [text setString:initial ? initial : @""];
    titleL.string = title ? title : @"";
    subL.string = sub ? sub : @"";
    sendT.string = label ? label : @"Send";
    [self note:nil];
    [self layoutAll];
    [self setHidden:NO];
    [[self window] makeFirstResponder:self];
}

- (void)setBusy:(BOOL)b note:(NSString *)n
{
    busy = b;
    [self note:n];
    [self layoutAll];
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
    if (busy)
        return;
    if (![t length] && !allowEmpty) {
        [self note:@"Write a message first"];
        return;
    }
    if (target && sent)
        [target performSelector:sent withObject:t];
}

/* ---- the mouse ---- */

- (int)kindAt:(NSPoint)p
{
    CGRect c = [self cardRect];
    NSPoint q;
    if (!CGRectContainsPoint(c, NSPointToCGPoint(p)))
        return KOutside;
    q = NSMakePoint(p.x - c.origin.x, p.y - c.origin.y);
    if (NSPointInRect(q, NSRectFromCGRect(CGRectInset(closeBtn.frame, -4, -4)))) return KClose;
    if (NSPointInRect(q, NSRectFromCGRect([self sendRect]))) return KSend;
    if (NSPointInRect(q, NSRectFromCGRect([self cancelRect]))) return KCancel;
    return KNone;
}

- (void)mouseMoved:(NSEvent *)e
{
    int k = [self kindAt:[self convertPoint:[e locationInWindow] fromView:nil]];
    int nh = (k == KSend || k == KCancel) ? k : -1;
    if (nh != hot) {
        hot = nh;
        [self layoutAll];
    }
}

- (void)mouseExited:(NSEvent *)e
{
    if (hot >= 0) {
        hot = -1;
        [self layoutAll];
    }
}

- (void)mouseDown:(NSEvent *)e
{
    downKind = [self kindAt:[self convertPoint:[e locationInWindow] fromView:nil]];
}

- (void)mouseUp:(NSEvent *)e
{
    int k = [self kindAt:[self convertPoint:[e locationInWindow] fromView:nil]];
    if (k != downKind)
        return;
    if (k == KSend)
        [self send];
    else if (k == KCancel || k == KClose || k == KOutside) {
        if (!busy)
            [self cancel];
    }
}

/* ---- keys ---- */

- (BOOL)performAction:(LMAction)a
{
    if (a == LMActBack || a == LMActMenu) {
        if (!busy)
            [self cancel];
    }
    return YES;                                     /* the page keeps the keyboard while it's open */
}

- (void)keyDown:(NSEvent *)e
{
    NSString *ch = [e characters];
    unichar c = [ch length] ? [ch characterAtIndex:0] : 0;
    if (busy)
        return;
    if (c == 0x1b) {
        [self cancel];
        return;
    }
    if (c == 0x7f || c == 0x08) {
        if ([text length])
            [text deleteCharactersInRange:NSMakeRange([text length] - 1, 1)];
        [self showText];
        return;
    }
    if ((c == 0x0d || c == 0x03) && ([e modifierFlags] & NSCommandKeyMask)) {      /* Cmd-Return sends */
        [self send];
        return;
    }
    if (c == 0x0d || c == 0x03) {
        [self append:@"\n"];
        return;
    }
    if (c >= 0x20 && c < 0xF700 && c != 0x7f && !([e modifierFlags] & NSCommandKeyMask)) {
        [self append:ch];
        return;
    }
}

@end
