#import "LMSettingsView.h"
#import "LMDraw.h"

#define ROWS    10
#define ROW_H   64.0
#define BOX_H   54.0
#define TOP     230.0

@implementation LMSettingsView

- (id)initWithFrame:(NSRect)f
{
    if ((self = [super initWithFrame:f])) {
        int i;
        k = f.size.height / 1080.0;
        root = [[CALayer layer] retain];
        root.frame = CGRectMake(0, 0, f.size.width, f.size.height);
        {   /* Plex HTPC's settings: a dark grey gradient */
            NSImage *g = [[[NSImage alloc] initWithSize:NSMakeSize(64, 36)] autorelease];
            NSGradient *gr = [[[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedWhite:0.24 alpha:1]
                                                           endingColor:[NSColor colorWithCalibratedWhite:0.15 alpha:1]] autorelease];
            CGImageRef gi;
            [g lockFocus];
            [gr drawInRect:NSMakeRect(0, 0, 64, 36) angle:-30];
            [g unlockFocus];
            gi = LMCardImage(g, 64, 36, 0);
            root.contents = (id)gi;
            CGImageRelease(gi);
        }
        titleL = LMPillText(56 * k, NO, 0.92);
        titleL.frame = CGRectMake(0, f.size.height - 190 * k, f.size.width, 80 * k);
        titleL.string = @"Settings";
        [root addSublayer:titleL];
        pane = [CALayer layer];
        pane.anchorPoint = CGPointMake(0, 0);
        pane.backgroundColor = LMGrey(0, 0.25);
        [root addSublayer:pane];
        noteL = [CATextLayer layer];
        noteL.anchorPoint = CGPointMake(0, 0);
        noteL.font = (CFTypeRef)[NSFont systemFontOfSize:24 * k];
        noteL.fontSize = 24 * k;
        noteL.wrapped = YES;
        noteL.foregroundColor = LMGrey(0.95, 1);
        noteL.backgroundColor = LMGrey(0, 0.55);
        noteL.hidden = YES;
        [root addSublayer:noteL];
        rowsL = [[NSMutableArray alloc] init];
        rowsR = [[NSMutableArray alloc] init];
        for (i = 0; i < 2 * ROWS; i++) {
            CALayer *bg = [CALayer layer], *ic = [CALayer layer];
            CATextLayer *t = LMPillText(27 * k, NO, 0.92), *v = LMPillText(27 * k, NO, 0.92);
            bg.anchorPoint = CGPointMake(0, 0);
            bg.cornerRadius = 3 * k;
            t.alignmentMode = kCAAlignmentLeft;
            v.alignmentMode = kCAAlignmentRight;
            ic.bounds = CGRectMake(0, 0, 26 * k, 26 * k);
            [root addSublayer:bg];
            [root addSublayer:t];
            [root addSublayer:v];
            [root addSublayer:ic];
            [i < ROWS ? rowsL : rowsR addObject:[NSArray arrayWithObjects:bg, t, v, ic, nil]];
        }
        [self setLayer:root];
        [self setWantsLayer:YES];
        [self setHidden:YES];
    }
    return self;
}

- (void)dealloc { [root release]; [rowsL release]; [rowsR release]; [model release]; [super dealloc]; }
- (void)setDelegate:(id)d { delegate = d; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)isOpaque { return YES; }

- (NSArray *)right
{
    return focusL < (int)[model count] ? [[model objectAtIndex:focusL] objectForKey:@"rows"] : nil;
}

- (void)reload
{
    [model autorelease];
    model = [[delegate settingsModel] retain];
    focusL = MIN(focusL, MAX(0, (int)[model count] - 1));
    focusR = MIN(focusR, MAX(0, (int)[[self right] count] - 1));
}

- (void)layout
{
    double W = [self bounds].size.width, H = [self bounds].size.height;
    double x0 = (W - 1500 * k) / 2, lw = 690 * k, rx = x0 + 700 * k, rw = 800 * k;
    int side, i;
    NSString *note = nil;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    pane.frame = CGRectMake(rx, H - (TOP + ROWS * ROW_H + 30) * k, rw, (ROWS * ROW_H + 30) * k);
    for (side = 0; side < 2; side++) {
        NSArray *items = side ? [self right] : model, *layers = side ? rowsR : rowsL;
        int focus = side ? focusR : focusL, *off = side ? &offR : &offL;
        double x = side ? rx + 16 * k : x0, w = side ? rw - 32 * k : lw;
        if (focus < *off) *off = focus;
        if (focus >= *off + ROWS) *off = focus - ROWS + 1;
        for (i = 0; i < ROWS; i++) {
            NSArray *L = [layers objectAtIndex:i];
            CALayer *bg = [L objectAtIndex:0], *ic = [L objectAtIndex:3];
            CATextLayer *t = [L objectAtIndex:1], *v = [L objectAtIndex:2];
            int idx = *off + i;
            BOOL show = idx < (int)[items count], on, here;
            NSDictionary *d = show ? [items objectAtIndex:idx] : nil;
            double y = H - (TOP + 14 + i * ROW_H + BOX_H) * k;
            bg.hidden = t.hidden = v.hidden = ic.hidden = !show;
            if (!show)
                continue;
            here = col == side;
            on = idx == focus && here;
            bg.frame = CGRectMake(x, y, w, BOX_H * k);
            bg.backgroundColor = on ? LMGrey(1, 1) : LMGrey(1, side == 0 && idx == focus ? 0.22 : 0.07);
            t.string = [d objectForKey:@"title"];
            v.string = [d objectForKey:@"value"] ? [d objectForKey:@"value"] : @"";
            t.foregroundColor = LMGrey(on ? 0.1 : 0.92, side && ![d objectForKey:@"key"] && ![d objectForKey:@"action"] ? 0.6 : 1);
            v.foregroundColor = LMGrey(on ? 0.1 : 0.92, 1);
            t.frame = CGRectMake(x + 24 * k, y, w * 0.6, BOX_H * k);
            v.frame = CGRectMake(x + w * 0.3, y, w * 0.7 - (side == 0 ? 60 : 24) * k, BOX_H * k);
            {
                CGImageRef img = side == 0 && idx == focus ? LMIconImage(@"chevron", (int)(26 * k), on ? 0.1 : 0.9, on ? 0.1 : 0.9, on ? 0.12 : 0.9, 1) : NULL;
                ic.contents = (id)img;
                ic.position = CGPointMake(x + w - 30 * k, y + BOX_H * k / 2);
                if (img) CGImageRelease(img);
            }
            if (on && side == 1)
                note = [d objectForKey:@"note"];
        }
    }
    noteL.hidden = note == nil;
    if (note) {                               /* Plex's explanation box, at the pane's foot */
        noteL.string = [NSString stringWithFormat:@"  %@", note];
        noteL.frame = CGRectMake(rx, H - (TOP + ROWS * ROW_H + 30) * k, rw, 100 * k);
    }
    [CATransaction commit];
}

- (void)show { [self showFocusing:0]; }

/* the page opens on category n (0: Account) */
- (void)showFocusing:(int)n
{
    col = 0;
    focusL = focusR = offL = offR = 0;
    [self reload];
    focusL = MAX(0, MIN(n, (int)[model count] - 1));
    [self reload];
    [self layout];
    [self setHidden:NO];
    [[self window] makeFirstResponder:self];
}

- (BOOL)performAction:(LMAction)a
{
    NSArray *r = [self right];
    if (col == 0) {
        if (a == LMActUp && focusL > 0) { focusL--; focusR = 0; offR = 0; }
        else if (a == LMActDown && focusL < (int)[model count] - 1) { focusL++; focusR = 0; offR = 0; }
        else if ((a == LMActRight || a == LMActSelect) && [r count]) col = 1;
        else if (a == LMActBack || a == LMActMenu || a == LMActLeft) {
            [self setHidden:YES];
            if ([delegate respondsToSelector:@selector(settingsClosed)])
                [delegate settingsClosed];
            return YES;
        }
    } else {
        if (a == LMActUp && focusR > 0) focusR--;
        else if (a == LMActDown && focusR < (int)[r count] - 1) focusR++;
        else if (a == LMActSelect && focusR < (int)[r count]) {
            NSDictionary *d = [r objectAtIndex:focusR];
            if ([d objectForKey:@"key"] || [d objectForKey:@"action"]) {
                [delegate settingsChose:d];
                if ([self isHidden])
                    return YES;               /* the choice closed Settings (Sign Out) */
                [self reload];
            }
        }
        else if (a == LMActLeft || a == LMActBack) col = 0;
    }
    [self layout];
    return YES;
}

- (void)keyDown:(NSEvent *)e
{
    [self performAction:LMActionForKey(e)];
}
@end
