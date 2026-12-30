#import "LMDeskStyle.h"
#import "LMDraw.h"

CGColorRef LMDeskColor(double r, double g, double b, double a)
{
    return (CGColorRef)[(id)CGColorCreateGenericRGB(r, g, b, a) autorelease];
}
CGColorRef LMDeskPage(void) { return LMDeskColor(0.157, 0.157, 0.157, 1); }
CGColorRef LMDeskBar(void) { return LMDeskColor(0.051, 0.051, 0.051, 1); }
CGColorRef LMDeskPanel(void) { return LMDeskColor(0.165, 0.18, 0.196, 1); }
CGColorRef LMDeskField(void) { return LMDeskColor(0.196, 0.196, 0.196, 1); }
CGColorRef LMDeskGold(void) { return LMDeskColor(0.898, 0.627, 0.051, 1); }
CGColorRef LMDeskGrey(double white, double alpha) { return LMGrey(white, alpha); }

CATextLayer *LMDeskLabel(double size, BOOL bold, double white)
{
    CATextLayer *t = [CATextLayer layer];
    t.font = (CFTypeRef)(bold ? [NSFont boldSystemFontOfSize:size] : [NSFont systemFontOfSize:size]);
    t.fontSize = size;
    t.foregroundColor = LMGrey(white, 1);
    t.anchorPoint = CGPointMake(0, 0);
    t.truncationMode = kCATruncationEnd;
    return t;
}

static void freePixels(void *info, const void *data, size_t size)
{
    free((void *)data);
}

CGImageRef LMDeskCircle(int d, double fr, double fg, double fb, double fa, double lineWidth, double lr, double lg, double lb)
{
    size_t n = (size_t)d * d * 4;
    unsigned char *px = calloc(1, n);
    CGColorSpaceRef cs;
    CGContextRef cg;
    CGDataProviderRef prov;
    CGImageRef out;
    if (!px)
        return NULL;
    cs = CGColorSpaceCreateDeviceRGB();
    cg = CGBitmapContextCreate(px, d, d, 8, d * 4, cs, kCGImageAlphaPremultipliedLast);
    if (!cg) {
        CGColorSpaceRelease(cs);
        free(px);
        return NULL;
    }
    if (fa > 0) {
        CGContextSetRGBFillColor(cg, fr, fg, fb, fa);
        CGContextFillEllipseInRect(cg, CGRectMake(lineWidth, lineWidth, d - 2 * lineWidth, d - 2 * lineWidth));
    }
    if (lineWidth > 0) {
        CGContextSetRGBStrokeColor(cg, lr, lg, lb, 1);
        CGContextSetLineWidth(cg, lineWidth);
        CGContextStrokeEllipseInRect(cg, CGRectMake(lineWidth / 2, lineWidth / 2, d - lineWidth, d - lineWidth));
    }
    CGContextRelease(cg);                       /* the pixels stay ours: the provider frees them */
    prov = CGDataProviderCreateWithData(NULL, px, n, freePixels);
    out = CGImageCreate(d, d, 8, 32, d * 4, cs, kCGImageAlphaPremultipliedLast, prov, NULL, false, kCGRenderingIntentDefault);
    CGDataProviderRelease(prov);
    CGColorSpaceRelease(cs);
    return out;
}

CGImageRef LMDeskArrowButton(int d, BOOL right, double bgAlpha)
{
    size_t n = (size_t)d * d * 4;
    unsigned char *px = calloc(1, n);
    CGColorSpaceRef cs;
    CGContextRef cg;
    CGDataProviderRef prov;
    CGImageRef out;
    double c = d / 2.0, a = d * 0.2, dir = right ? 1 : -1;
    if (!px)
        return NULL;
    cs = CGColorSpaceCreateDeviceRGB();
    cg = CGBitmapContextCreate(px, d, d, 8, d * 4, cs, kCGImageAlphaPremultipliedLast);
    if (!cg) {
        CGColorSpaceRelease(cs);
        free(px);
        return NULL;
    }
    CGContextSetRGBFillColor(cg, 1, 1, 1, bgAlpha);
    CGContextFillEllipseInRect(cg, CGRectMake(0, 0, d, d));
    CGContextSetRGBStrokeColor(cg, 1, 1, 1, 0.96);
    CGContextSetLineWidth(cg, d * 0.075);
    CGContextSetLineCap(cg, kCGLineCapRound);
    CGContextSetLineJoin(cg, kCGLineJoinRound);
    /* the chevron's bounding box is centred on the disc: its tip a/2 one way, its ends a/2 the other */
    CGContextMoveToPoint(cg, c - dir * a / 2, c + a * 1.05);
    CGContextAddLineToPoint(cg, c + dir * a / 2, c);
    CGContextAddLineToPoint(cg, c - dir * a / 2, c - a * 1.05);
    CGContextStrokePath(cg);
    CGContextRelease(cg);
    prov = CGDataProviderCreateWithData(NULL, px, n, freePixels);
    out = CGImageCreate(d, d, 8, 32, d * 4, cs, kCGImageAlphaPremultipliedLast, prov, NULL, false, kCGRenderingIntentDefault);
    CGDataProviderRelease(prov);
    CGColorSpaceRelease(cs);
    return out;
}

/* ---- tooltips: a small dark label that appears under (or beside) a button after the mouse
   has rested on it for half a second, like Plex Web's. One at a time, no shadow, no fade. ---- */

@interface LMDeskTipper : NSObject {
    NSView      *view;
    NSString    *text;
    NSRect       anchor;
    int          side;
    CALayer     *bg;
    CATextLayer *label;
}
- (void)setView:(NSView *)v text:(NSString *)s anchor:(NSRect)a side:(int)sd;
@end

@implementation LMDeskTipper

- (void)hideNow
{
    [bg removeFromSuperlayer];
}

- (void)showNow
{
    double w, h = 26, x, y, W, H;
    if (!view || !text)
        return;
    if (!bg) {
        bg = [[CALayer layer] retain];
        bg.anchorPoint = CGPointMake(0, 0);
        bg.backgroundColor = LMDeskColor(0.04, 0.04, 0.04, 0.97);
        bg.cornerRadius = 4;
        bg.zPosition = 100;
        label = [LMDeskLabel(13, NO, 0.95) retain];
        [bg addSublayer:label];
    }
    label.string = text;
    w = ceil(LMTextWidth(text, 13, NO)) + 22;
    label.frame = CGRectMake(11, 4, w - 22, 18);
    W = [view bounds].size.width;
    H = [view bounds].size.height;
    if (side == 1) {
        x = NSMaxX(anchor) + 8;
        y = NSMidY(anchor) - h / 2;
    } else {
        x = NSMidX(anchor) - w / 2;
        y = anchor.origin.y - h - 6;
        if (y < 6)
            y = NSMaxY(anchor) + 6;
    }
    x = MAX(8, MIN(W - w - 8, x));
    y = MAX(6, MIN(H - h - 6, y));
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    bg.frame = CGRectMake(x, y, w, h);
    [bg removeFromSuperlayer];
    [[view layer] addSublayer:bg];
    [CATransaction commit];
}

- (void)setView:(NSView *)v text:(NSString *)s anchor:(NSRect)a side:(int)sd
{
    BOOL same = v == view && s && text && [s isEqual:text] && fabs(a.origin.x - anchor.origin.x) < 30 && fabs(a.origin.y - anchor.origin.y) < 30;
    if (same)
        return;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(showNow) object:nil];
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    [self hideNow];
    [CATransaction commit];
    view = v;
    [text autorelease];
    text = [s copy];
    anchor = a;
    side = sd;
    if (s && v)
        [self performSelector:@selector(showNow) withObject:nil afterDelay:0.5];
}

@end

void LMDeskTip(NSView *v, NSString *text, NSRect anchor, int side)
{
    static LMDeskTipper *tipper = nil;
    if (!tipper)
        tipper = [[LMDeskTipper alloc] init];
    [tipper setView:v text:text anchor:anchor side:side];
}
