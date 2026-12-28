#import "LMUserView.h"
#import "PlexKit.h"
#import "LMDraw.h"

#define FACE    180.0
#define FACE_GAP 70.0
#define KEY_W   120.0
#define KEY_H   84.0
#define KEY_GAP 16.0

static NSString *keyName(int i)              /* the keypad, row by row */
{
    static const char *k[12] = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", "Delete" };
    return [NSString stringWithUTF8String:k[i]];
}

/* a user's own colour, from their name: for the circle when there's no picture */
static NSImage *initialFace(NSString *title, int px)
{
    static const double hues[6][3] = { {0.90, 0.55, 0.20}, {0.30, 0.60, 0.85}, {0.45, 0.70, 0.40},
                                       {0.75, 0.40, 0.65}, {0.85, 0.35, 0.35}, {0.40, 0.45, 0.80} };
    unsigned h = (unsigned)[title hash] % 6;
    NSImage *img = [[[NSImage alloc] initWithSize:NSMakeSize(px, px)] autorelease];
    NSString *ini = [title length] ? [[title substringToIndex:1] uppercaseString] : @"?";
    NSDictionary *at = [NSDictionary dictionaryWithObjectsAndKeys:[NSFont boldSystemFontOfSize:px * 0.45], NSFontAttributeName,
                        [NSColor whiteColor], NSForegroundColorAttributeName, nil];
    NSSize ts = [ini sizeWithAttributes:at];
    [img lockFocus];
    [[NSColor colorWithCalibratedRed:hues[h][0] green:hues[h][1] blue:hues[h][2] alpha:1] set];
    NSRectFill(NSMakeRect(0, 0, px, px));
    [ini drawAtPoint:NSMakePoint((px - ts.width) / 2, (px - ts.height) / 2) withAttributes:at];
    [img unlockFocus];
    return img;
}

@implementation LMUserView

- (id)initWithFrame:(NSRect)f
{
    if ((self = [super initWithFrame:f])) {
        int i;
        k = f.size.height / 1080.0;
        root = [[CALayer layer] retain];
        root.frame = CGRectMake(0, 0, f.size.width, f.size.height);
        root.backgroundColor = LMSlate();
        titleL = LMPillText(56 * k, NO, 0.95);
        titleL.frame = CGRectMake(0, f.size.height - 260 * k, f.size.width, 80 * k);
        [root addSublayer:titleL];
        noteL = LMPillText(28 * k, NO, 0.75);
        noteL.frame = CGRectMake(0, 150 * k, f.size.width, 44 * k);
        [root addSublayer:noteL];
        faces = [[NSMutableArray alloc] init];
        keys = [[NSMutableArray alloc] init];
        dots = [[NSMutableArray alloc] init];
        for (i = 0; i < 12; i++) {
            CATextLayer *t = LMPillText(36 * k, NO, 0.95);
            t.string = keyName(i);
            t.cornerRadius = 8 * k;
            if (i == 11) t.fontSize = 26 * k;
            [root addSublayer:t];
            [keys addObject:t];
        }
        for (i = 0; i < 4; i++) {
            CALayer *d = [CALayer layer];
            d.bounds = CGRectMake(0, 0, 28 * k, 28 * k);
            d.cornerRadius = 14 * k;                 /* round colours: allowed */
            d.borderWidth = 3 * k;
            d.borderColor = LMGrey(1, 0.9);
            [root addSublayer:d];
            [dots addObject:d];
        }
        pin = [[NSMutableString alloc] init];
        [self setLayer:root];
        [self setWantsLayer:YES];
        [self setHidden:YES];
    }
    return self;
}

- (void)dealloc
{
    [root release]; [faces release]; [keys release]; [dots release]; [users release]; [pinFor release]; [pin release];
    [super dealloc];
}

- (void)setDelegate:(id)d { delegate = d; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)isOpaque { return YES; }

/* ---- the picker ---- */

- (void)gotFace:(NSArray *)a
{
    CALayer *l = [a objectAtIndex:0];
    NSImage *img = [a objectAtIndex:1];
    CGImageRef c = LMCardImage(img, (int)(FACE * k), (int)(FACE * k), FACE * k / 2);
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    l.contents = (id)c;
    [CATransaction commit];
    CGImageRelease(c);
}

- (void)faceThread:(NSArray *)a
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    PKHTTPResponse *r = PKHTTPPerform(@"GET", [a objectAtIndex:1], nil, nil, NULL);
    NSImage *img = [r ok] ? [[[NSImage alloc] initWithData:[r data]] autorelease] : nil;
    if (img)
        [self performSelectorOnMainThread:@selector(gotFace:) withObject:[NSArray arrayWithObjects:[a objectAtIndex:0], img, nil]
                            waitUntilDone:NO];
    [pool release];
}

- (void)layoutPicker
{
    double W = [self bounds].size.width, H = [self bounds].size.height;
    int i, n = (int)[faces count];
    double x0 = (W - (n * FACE + (n - 1) * FACE_GAP) * k) / 2, cy = H / 2 + 20 * k;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    for (i = 0; i < n; i++) {
        NSArray *f = [faces objectAtIndex:i];
        CALayer *pic = [f objectAtIndex:0], *lock = [f objectAtIndex:2];
        CATextLayer *name = [f objectAtIndex:1];
        BOOL on = i == focus;
        double cx = x0 + (i * (FACE + FACE_GAP) + FACE / 2) * k;
        pic.position = CGPointMake(cx, cy);
        if (on)
            [pic setTransform:CATransform3DMakeScale(1.1, 1.1, 1)];
        else
            [pic setTransform:CATransform3DIdentity];
        pic.borderWidth = on ? 6 * k : 0;
        name.frame = CGRectMake(cx - 160 * k, cy - (FACE / 2 + 80) * k, 320 * k, 44 * k);
        name.foregroundColor = LMGrey(on ? 1 : 0.7, 1);
        lock.position = CGPointMake(cx + FACE * 0.36 * k, cy - FACE * 0.36 * k);
        pic.hidden = name.hidden = NO;
    }
    for (i = 0; i < 12; i++)
        ((CALayer *)[keys objectAtIndex:i]).hidden = YES;
    for (i = 0; i < 4; i++)
        ((CALayer *)[dots objectAtIndex:i]).hidden = YES;
    [CATransaction commit];
}

- (void)showUsers:(NSArray *)list current:(NSString *)uuid
{
    int i;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    for (i = 0; i < (int)[faces count]; i++) {
        NSArray *f = [faces objectAtIndex:i];
        [[f objectAtIndex:0] removeFromSuperlayer];
        [[f objectAtIndex:1] removeFromSuperlayer];
        [[f objectAtIndex:2] removeFromSuperlayer];
    }
    [faces removeAllObjects];
    [users autorelease];
    users = [list retain];
    focus = 0;
    for (i = 0; i < (int)[list count]; i++) {
        NSDictionary *u = [list objectAtIndex:i];
        CALayer *pic = [CALayer layer], *lock = [CALayer layer];
        CATextLayer *name = LMPillText(30 * k, NO, 0.9);
        CGImageRef c = LMCardImage(initialFace([u objectForKey:@"title"], 160), (int)(FACE * k), (int)(FACE * k), FACE * k / 2);
        pic.bounds = CGRectMake(0, 0, FACE * k, FACE * k);
        pic.contents = (id)c;
        CGImageRelease(c);
        pic.cornerRadius = FACE * k / 2;         /* for the focus ring only: the picture is cut already */
        pic.borderColor = LMGrey(1, 1);
        name.string = [u objectForKey:@"title"];
        lock.bounds = CGRectMake(0, 0, 44 * k, 44 * k);
        lock.cornerRadius = 22 * k;
        lock.backgroundColor = LMGrey(0.1, 0.9);
        lock.hidden = ![[u objectForKey:@"protected"] boolValue];
        {
            CGImageRef li = LMIconImage(@"text:PIN", (int)(44 * k), 1, 1, 1, 1);
            lock.contents = (id)li;
            CGImageRelease(li);
        }
        [root addSublayer:pic];
        [root addSublayer:name];
        [root addSublayer:lock];
        [faces addObject:[NSArray arrayWithObjects:pic, name, lock, nil]];
        if ([[u objectForKey:@"uuid"] isEqual:uuid])
            focus = i;
        if ([u objectForKey:@"thumb"])
            [NSThread detachNewThreadSelector:@selector(faceThread:) toTarget:self withObject:
             [NSArray arrayWithObjects:pic, [u objectForKey:@"thumb"], nil]];
    }
    titleL.string = @"Who's watching?";
    noteL.string = [list count] ? @"" : @"This Plex account has no Home users";
    [pinFor release];
    pinFor = nil;
    busy = NO;
    [CATransaction commit];
    [self layoutPicker];
    [self setHidden:NO];
    [[self window] makeFirstResponder:self];
}

/* ---- the PIN pad ---- */

- (void)layoutPin
{
    double W = [self bounds].size.width, H = [self bounds].size.height;
    double padW = (3 * KEY_W + 2 * KEY_GAP) * k, x0 = (W - padW) / 2, top = H - 430 * k;
    int i;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    for (i = 0; i < (int)[faces count]; i++) {
        NSArray *f = [faces objectAtIndex:i];
        ((CALayer *)[f objectAtIndex:0]).hidden = YES;
        ((CALayer *)[f objectAtIndex:1]).hidden = YES;
        ((CALayer *)[f objectAtIndex:2]).hidden = YES;
    }
    for (i = 0; i < 4; i++) {
        CALayer *d = [dots objectAtIndex:i];
        d.hidden = NO;
        d.position = CGPointMake(W / 2 + (i - 1.5) * 60 * k, H - 330 * k);
        d.backgroundColor = i < (int)[pin length] ? LMGrey(1, 1) : LMGrey(1, 0);
    }
    for (i = 0; i < 12; i++) {
        CATextLayer *t = [keys objectAtIndex:i];
        int r = i / 3, c = i % 3;
        BOOL on = i == keyFocus;
        t.hidden = i == 9;
        t.frame = CGRectMake(x0 + c * (KEY_W + KEY_GAP) * k, top - (r + 1) * (KEY_H + KEY_GAP) * k, KEY_W * k, KEY_H * k);
        t.backgroundColor = on ? LMGrey(1, 1) : LMGrey(1, 0.08);
        t.foregroundColor = LMGrey(on ? 0.1 : 0.95, 1);
    }
    [CATransaction commit];
}

- (void)openPin:(NSDictionary *)u
{
    [pinFor autorelease];
    pinFor = [u retain];
    [pin setString:@""];
    keyFocus = 4;                                   /* "5", in the middle */
    titleL.string = [NSString stringWithFormat:@"Enter the PIN for %@", [u objectForKey:@"title"]];
    noteL.string = @"";
    [self layoutPin];
}

- (void)typed:(NSString *)d
{
    if (busy)
        return;
    if ([d isEqual:@"Delete"]) {
        if ([pin length])
            [pin deleteCharactersInRange:NSMakeRange([pin length] - 1, 1)];
    } else if ([d length] && [pin length] < 4)
        [pin appendString:d];
    noteL.string = @"";
    [self layoutPin];
    if ([pin length] == 4) {
        busy = YES;
        noteL.string = @"Switching…";
        [delegate userChose:pinFor pin:[[pin copy] autorelease]];
    }
}

- (void)pinRefused:(NSString *)why
{
    busy = NO;
    [pin setString:@""];
    noteL.string = why;
    if (pinFor)
        [self layoutPin];
    else
        [self layoutPicker];
}

/* ---- keys ---- */

- (BOOL)performAction:(LMAction)a
{
    if (busy && a != LMActBack)
        return YES;
    if (pinFor) {
        int r = keyFocus / 3, c = keyFocus % 3;
        switch (a) {
        case LMActUp: if (r > 0) keyFocus -= 3; break;
        case LMActDown: if (r < 3) keyFocus += 3; break;
        case LMActLeft: if (c > 0) keyFocus--; break;
        case LMActRight: if (c < 2) keyFocus++; break;
        case LMActSelect: [self typed:keyName(keyFocus)]; return YES;
        case LMActBack:
            busy = NO;
            [pinFor release];
            pinFor = nil;
            titleL.string = @"Who's watching?";
            noteL.string = @"";
            [self layoutPicker];
            return YES;
        default: return YES;
        }
        if (keyFocus == 9) keyFocus = a == LMActLeft ? 10 : (a == LMActUp ? 6 : 10);   /* the empty key */
        [self layoutPin];
        return YES;
    }
    switch (a) {
    case LMActLeft: if (focus > 0) focus--; break;
    case LMActRight: if (focus < (int)[users count] - 1) focus++; break;
    case LMActSelect:
        if (focus < (int)[users count]) {
            NSDictionary *u = [users objectAtIndex:focus];
            if ([[u objectForKey:@"protected"] boolValue])
                [self openPin:u];
            else {
                busy = YES;
                noteL.string = @"Switching…";
                [delegate userChose:u pin:nil];
            }
        }
        return YES;
    case LMActBack:
    case LMActMenu:
        [self setHidden:YES];
        if ([delegate respondsToSelector:@selector(userViewClosed)])
            [delegate userViewClosed];
        return YES;
    default:
        return YES;
    }
    [self layoutPicker];
    return YES;
}

- (void)keyDown:(NSEvent *)e
{
    NSString *ch = [e characters];
    unichar c = [ch length] ? [ch characterAtIndex:0] : 0;
    if (pinFor && c >= '0' && c <= '9') { [self typed:[NSString stringWithFormat:@"%C", c]]; return; }
    if (pinFor && (c == 0x7f || c == 0x08)) { [self typed:@"Delete"]; return; }
    [self performAction:LMActionForKey(e)];
}
@end
