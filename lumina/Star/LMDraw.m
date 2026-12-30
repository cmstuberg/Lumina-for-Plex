/* LMDraw: picture helpers shared by Lumina's screens (Core Animation contents). */
#import "LMDraw.h"
#import "qrcodegen.h"

CGColorRef LMGrey(double w, double a)
{
    return (CGColorRef)[(id)CGColorCreateGenericGray(w, a) autorelease];
}

/* An NSImage as a CGImage of exactly w x h pixels: aspect fill, rounded corners cut into
 * the picture (never cornerRadius clipping: it wedged the Cube's GeForce), own memory. */
CGImageRef LMCardImage(NSImage *img, int w, int h, double radius)
{
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef cg = CGBitmapContextCreate(NULL, w, h, 8, w * 4, cs, kCGImageAlphaPremultipliedFirst);
    CGImageRef out;
    NSGraphicsContext *gc;
    NSSize is = [img size];
    double scale;
    NSRect src;
    CGColorSpaceRelease(cs);
    if (!cg)
        return NULL;
    if (radius > 0) {
        CGMutablePathRef p = CGPathCreateMutable();
        CGPathMoveToPoint(p, NULL, radius, 0);
        CGPathAddArcToPoint(p, NULL, w, 0, w, h, radius);
        CGPathAddArcToPoint(p, NULL, w, h, 0, h, radius);
        CGPathAddArcToPoint(p, NULL, 0, h, 0, 0, radius);
        CGPathAddArcToPoint(p, NULL, 0, 0, w, 0, radius);
        CGPathCloseSubpath(p);
        CGContextAddPath(cg, p);
        CGContextClip(cg);
        CGPathRelease(p);
    }
    gc = [NSGraphicsContext graphicsContextWithGraphicsPort:cg flipped:NO];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:gc];
    [gc setImageInterpolation:NSImageInterpolationHigh];
    if (is.width > 0 && is.height > 0) {
        scale = MAX(w / is.width, h / is.height);
        src.size = NSMakeSize(w / scale, h / scale);
        src.origin = NSMakePoint((is.width - src.size.width) / 2, (is.height - src.size.height) / 2);
        [img drawInRect:NSMakeRect(0, 0, w, h) fromRect:src operation:NSCompositeCopy fraction:1.0];
    }
    [NSGraphicsContext restoreGraphicsState];
    out = CGBitmapContextCreateImage(cg);
    CGContextRelease(cg);
    return out;
}

/* a card whose picture hasn't come yet: a dark rounded tile with the title on it */
CGImageRef LMPlaceholderImage(NSString *title, int w, int h, double radius, double k)
{
    NSImage *img = [[[NSImage alloc] initWithSize:NSMakeSize(w, h)] autorelease];
    NSMutableParagraphStyle *ps = [[[NSMutableParagraphStyle alloc] init] autorelease];
    [ps setAlignment:NSCenterTextAlignment];
    [img lockFocus];
    [[NSColor colorWithCalibratedWhite:0.16 alpha:1] set];
    NSRectFill(NSMakeRect(0, 0, w, h));
    [title drawInRect:NSMakeRect(12 * k, 12 * k, w - 24 * k, h / 2 + 10 * k) withAttributes:
     [NSDictionary dictionaryWithObjectsAndKeys:[NSFont boldSystemFontOfSize:22 * k], NSFontAttributeName,
      [NSColor colorWithCalibratedWhite:0.75 alpha:1], NSForegroundColorAttributeName, ps, NSParagraphStyleAttributeName, nil]];
    [img unlockFocus];
    return LMCardImage(img, w, h, radius);
}

/* a round, dark button with a white chevron: the mouse's way to page a row */
CGImageRef LMArrowImage(int size, BOOL right)
{
    NSImage *img = [[[NSImage alloc] initWithSize:NSMakeSize(size, size)] autorelease];
    NSBezierPath *p = [NSBezierPath bezierPath];
    double c = size / 2.0, a = size * 0.16;
    CGImageRef out;
    [img lockFocus];
    [[NSColor colorWithCalibratedWhite:0 alpha:0.6] set];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(0, 0, size, size)] fill];
    [p moveToPoint:NSMakePoint(c + (right ? -a / 2 : a / 2), c + a)];
    [p lineToPoint:NSMakePoint(c + (right ? a / 2 : -a / 2), c)];
    [p lineToPoint:NSMakePoint(c + (right ? -a / 2 : a / 2), c - a)];
    [p setLineWidth:size * 0.07];
    [p setLineCapStyle:NSRoundLineCapStyle];
    [p setLineJoinStyle:NSRoundLineJoinStyle];
    [[NSColor whiteColor] set];
    [p stroke];
    [img unlockFocus];
    out = LMCardImage(img, size, size, 0);
    return out;
}


/* ---- the HTPC skin ---- */

CGColorRef LMSlate(void) { return (CGColorRef)[(id)CGColorCreateGenericRGB(0.165, 0.17, 0.2, 1) autorelease]; }
CGColorRef LMAccent(void) { return (CGColorRef)[(id)CGColorCreateGenericRGB(0.96, 0.67, 0.16, 1) autorelease]; }

CGImageRef LMSlateImage(int w, int h)
{
    NSImage *img = [[[NSImage alloc] initWithSize:NSMakeSize(w, h)] autorelease];
    NSGradient *g = [[[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedRed:0.20 green:0.205 blue:0.235 alpha:1]
                                                  endingColor:[NSColor colorWithCalibratedRed:0.11 green:0.115 blue:0.135 alpha:1]] autorelease];
    [img lockFocus];
    [g drawInRect:NSMakeRect(0, 0, w, h) angle:-35];
    [img unlockFocus];
    return LMCardImage(img, w, h, 0);
}

static void line(NSBezierPath *p, double x0, double y0, double x1, double y1) { [p moveToPoint:NSMakePoint(x0, y0)]; [p lineToPoint:NSMakePoint(x1, y1)]; }

/* icons on a 24-unit grid, drawn with strokes (y up) */
CGImageRef LMIconImage(NSString *name, int size, double r, double g, double b, double a)
{
    NSImage *img = [[[NSImage alloc] initWithSize:NSMakeSize(size, size)] autorelease];
    NSBezierPath *p = [NSBezierPath bezierPath];
    NSAffineTransform *t = [NSAffineTransform transform];
    BOOL fill = NO;
    if ([name hasPrefix:@"text:"]) {              /* a short label drawn as an icon ("HD") */
        NSString *txt = [name substringFromIndex:5];
        NSDictionary *at = [NSDictionary dictionaryWithObjectsAndKeys:[NSFont boldSystemFontOfSize:size * 0.5], NSFontAttributeName,
                            [NSColor colorWithCalibratedRed:r green:g blue:b alpha:a], NSForegroundColorAttributeName, nil];
        NSSize ts = [txt sizeWithAttributes:at];
        [img lockFocus];
        [txt drawAtPoint:NSMakePoint((size - ts.width) / 2, (size - ts.height) / 2) withAttributes:at];
        [img unlockFocus];
        return LMCardImage(img, size, size, 0);
    }
    [t scaleBy:size / 24.0];
    if ([name isEqual:@"home"]) {
        [p moveToPoint:NSMakePoint(4, 11)]; [p lineToPoint:NSMakePoint(12, 19)]; [p lineToPoint:NSMakePoint(20, 11)];
        [p appendBezierPathWithRect:NSMakeRect(6.5, 4, 11, 8.5)];
    } else if ([name isEqual:@"search"]) {
        [p appendBezierPathWithOvalInRect:NSMakeRect(4, 9, 10, 10)];
        line(p, 12.6, 10.4, 19.5, 3.5);
    } else if ([name isEqual:@"tv"]) {
        [p appendBezierPathWithRect:NSMakeRect(3, 7, 18, 12)];
        line(p, 8, 4, 16, 4);
    } else if ([name isEqual:@"film"]) {
        [p appendBezierPathWithRect:NSMakeRect(4, 4, 16, 16)];
        line(p, 8, 4, 8, 20); line(p, 16, 4, 16, 20); line(p, 4, 12, 8, 12); line(p, 16, 12, 20, 12);
    } else if ([name isEqual:@"photo"]) {
        [p appendBezierPathWithRect:NSMakeRect(3, 5, 18, 14)];
        [p moveToPoint:NSMakePoint(5, 7)]; [p lineToPoint:NSMakePoint(10, 13)]; [p lineToPoint:NSMakePoint(13, 10)];
        [p lineToPoint:NSMakePoint(15, 12)]; [p lineToPoint:NSMakePoint(19, 7)];
    } else if ([name isEqual:@"gear"]) {
        int i;
        [p appendBezierPathWithOvalInRect:NSMakeRect(9, 9, 6, 6)];
        [p appendBezierPathWithOvalInRect:NSMakeRect(5.5, 5.5, 13, 13)];
        for (i = 0; i < 8; i++) {
            double an = i * M_PI / 4;
            line(p, 12 + cos(an) * 6.5, 12 + sin(an) * 6.5, 12 + cos(an) * 9, 12 + sin(an) * 9);
        }
    } else if ([name isEqual:@"more"] || [name isEqual:@"dots"]) {
        [p appendBezierPathWithOvalInRect:NSMakeRect(4, 10.5, 3, 3)];
        [p appendBezierPathWithOvalInRect:NSMakeRect(10.5, 10.5, 3, 3)];
        [p appendBezierPathWithOvalInRect:NSMakeRect(17, 10.5, 3, 3)];
        fill = YES;
    } else if ([name isEqual:@"close"]) {
        line(p, 6, 6, 18, 18);
        line(p, 6, 18, 18, 6);
    } else if ([name isEqual:@"bookmark"]) {
        [p moveToPoint:NSMakePoint(7, 20)]; [p lineToPoint:NSMakePoint(17, 20)]; [p lineToPoint:NSMakePoint(17, 4)];
        [p lineToPoint:NSMakePoint(12, 8)]; [p lineToPoint:NSMakePoint(7, 4)]; [p closePath];
    } else if ([name isEqual:@"compass"]) {
        [p appendBezierPathWithOvalInRect:NSMakeRect(3.5, 3.5, 17, 17)];
        [p moveToPoint:NSMakePoint(15.5, 15.5)]; [p lineToPoint:NSMakePoint(13.5, 10.5)]; [p lineToPoint:NSMakePoint(8.5, 8.5)];
        [p lineToPoint:NSMakePoint(10.5, 13.5)]; [p closePath];
    } else if ([name isEqual:@"live"]) {
        [p appendBezierPathWithRect:NSMakeRect(3, 6, 18, 12)];
        [p appendBezierPathWithOvalInRect:NSMakeRect(10, 10, 4, 4)];
    } else if ([name isEqual:@"user"] || [name isEqual:@"people"]) {
        [p appendBezierPathWithOvalInRect:NSMakeRect(8.5, 12, 7, 7)];
        [p moveToPoint:NSMakePoint(4.5, 4)];
        [p curveToPoint:NSMakePoint(19.5, 4) controlPoint1:NSMakePoint(5, 12) controlPoint2:NSMakePoint(19, 12)];
    } else if ([name isEqual:@"check"]) {
        [p appendBezierPathWithOvalInRect:NSMakeRect(3.5, 3.5, 17, 17)];
        [p moveToPoint:NSMakePoint(8, 12)]; [p lineToPoint:NSMakePoint(11, 9)]; [p lineToPoint:NSMakePoint(16.5, 15)];
    } else if ([name isEqual:@"play"]) {
        [p moveToPoint:NSMakePoint(8, 5)]; [p lineToPoint:NSMakePoint(19, 12)]; [p lineToPoint:NSMakePoint(8, 19)]; [p closePath];
        fill = YES;
    } else if ([name isEqual:@"restart"]) {
        [p appendBezierPathWithArcWithCenter:NSMakePoint(12, 12) radius:7 startAngle:120 endAngle:440];
        [p moveToPoint:NSMakePoint(5, 17)]; [p lineToPoint:NSMakePoint(8.5, 18.1)]; [p lineToPoint:NSMakePoint(8.6, 14.4)];
        [p moveToPoint:NSMakePoint(10.5, 9)]; [p lineToPoint:NSMakePoint(15, 12)]; [p lineToPoint:NSMakePoint(10.5, 15)]; [p closePath];
    } else if ([name isEqual:@"pause"]) {
        [p appendBezierPathWithRect:NSMakeRect(7, 5, 3.5, 14)];
        [p appendBezierPathWithRect:NSMakeRect(13.5, 5, 3.5, 14)];
        fill = YES;
    } else if ([name isEqual:@"stop"]) {
        [p appendBezierPathWithRect:NSMakeRect(6.5, 6.5, 11, 11)];
        fill = YES;
    } else if ([name isEqual:@"back10"] || [name isEqual:@"fwd30"]) {
        BOOL fwd = [name isEqual:@"fwd30"];
        NSString *num = fwd ? @"30" : @"10";
        [p appendBezierPathWithArcWithCenter:NSMakePoint(12, 12) radius:8 startAngle:fwd ? 60 : 120 endAngle:fwd ? 420 : -180 clockwise:!fwd];
        if (fwd) { [p moveToPoint:NSMakePoint(19.5, 17.5)]; [p lineToPoint:NSMakePoint(16, 20)]; [p moveToPoint:NSMakePoint(19.5, 17.5)]; [p lineToPoint:NSMakePoint(16.5, 14.5)]; }
        else { [p moveToPoint:NSMakePoint(4.5, 17.5)]; [p lineToPoint:NSMakePoint(8, 20)]; [p moveToPoint:NSMakePoint(4.5, 17.5)]; [p lineToPoint:NSMakePoint(7.5, 14.5)]; }
        [img lockFocus];
        [num drawAtPoint:NSMakePoint(size * 0.29, size * 0.28) withAttributes:[NSDictionary dictionaryWithObjectsAndKeys:
            [NSFont boldSystemFontOfSize:size * 0.27], NSFontAttributeName,
            [NSColor colorWithCalibratedRed:r green:g blue:b alpha:a], NSForegroundColorAttributeName, nil]];
        [img unlockFocus];
    } else if ([name isEqual:@"cc"]) {
        [p appendBezierPathWithRect:NSMakeRect(3, 6, 18, 12)];
        line(p, 6, 10, 10, 10); line(p, 12, 10, 18, 10); line(p, 6, 14, 13, 14); line(p, 15, 14, 18, 14);
    } else if ([name isEqual:@"next"] || [name isEqual:@"prev"]) {
        BOOL nx = [name isEqual:@"next"];
        [p moveToPoint:NSMakePoint(nx ? 6 : 18, 6)]; [p lineToPoint:NSMakePoint(nx ? 15 : 9, 12)]; [p lineToPoint:NSMakePoint(nx ? 6 : 18, 18)]; [p closePath];
        [p appendBezierPathWithRect:NSMakeRect(nx ? 16 : 6, 6, 2, 12)];
        fill = YES;
    } else if ([name isEqual:@"rew"] || [name isEqual:@"ff"]) {          /* the stepped skips */
        BOOL ff = [name isEqual:@"ff"];
        double x0 = ff ? 3 : 21, dx = ff ? 9 : -9;
        [p moveToPoint:NSMakePoint(x0, 6)]; [p lineToPoint:NSMakePoint(x0 + dx, 12)]; [p lineToPoint:NSMakePoint(x0, 18)]; [p closePath];
        [p moveToPoint:NSMakePoint(x0 + dx, 6)]; [p lineToPoint:NSMakePoint(x0 + 2 * dx, 12)]; [p lineToPoint:NSMakePoint(x0 + dx, 18)]; [p closePath];
        fill = YES;
    } else if ([name isEqual:@"queue"]) {                               /* Plex's play queue: lines and a triangle */
        [p appendBezierPathWithRect:NSMakeRect(3, 16.5, 12, 1.6)];
        [p appendBezierPathWithRect:NSMakeRect(3, 11.2, 12, 1.6)];
        [p appendBezierPathWithRect:NSMakeRect(3, 5.9, 8, 1.6)];
        [p moveToPoint:NSMakePoint(15, 4)]; [p lineToPoint:NSMakePoint(21, 7.5)]; [p lineToPoint:NSMakePoint(15, 11)]; [p closePath];
        fill = YES;
    } else if ([name isEqual:@"vdots"]) {
        [p appendBezierPathWithOvalInRect:NSMakeRect(10.5, 4, 3, 3)];
        [p appendBezierPathWithOvalInRect:NSMakeRect(10.5, 10.5, 3, 3)];
        [p appendBezierPathWithOvalInRect:NSMakeRect(10.5, 17, 3, 3)];
        fill = YES;
    } else if ([name isEqual:@"power"]) {
        [p appendBezierPathWithArcWithCenter:NSMakePoint(12, 11) radius:7.5 startAngle:125 endAngle:415 clockwise:NO];
        [p moveToPoint:NSMakePoint(12, 12)]; [p lineToPoint:NSMakePoint(12, 21)];
    } else if ([name isEqual:@"chevron"]) {
        [p moveToPoint:NSMakePoint(9, 5)]; [p lineToPoint:NSMakePoint(16, 12)]; [p lineToPoint:NSMakePoint(9, 19)];
    } else if ([name isEqual:@"tick"]) {
        [p moveToPoint:NSMakePoint(5, 12)]; [p lineToPoint:NSMakePoint(10, 7)]; [p lineToPoint:NSMakePoint(19, 17)];
    } else if ([name isEqual:@"share"]) {
        [p appendBezierPathWithRect:NSMakeRect(6, 4, 12, 10)];
        line(p, 12, 9, 12, 21); line(p, 8.5, 17.5, 12, 21); line(p, 15.5, 17.5, 12, 21);
    }
    [p transformUsingAffineTransform:t];
    [img lockFocus];
    [[NSColor colorWithCalibratedRed:r green:g blue:b alpha:a] set];
    [p setLineWidth:size / 24.0 * 1.8];
    [p setLineCapStyle:NSRoundLineCapStyle];
    [p setLineJoinStyle:NSRoundLineJoinStyle];
    if (fill)
        [p fill];
    else
        [p stroke];
    [img unlockFocus];
    return LMCardImage(img, size, size, 0);
}

CGImageRef LMBadgeImage(NSString *text, int h, double k)
{
    NSFont *f = [NSFont boldSystemFontOfSize:h * 0.62];
    NSDictionary *at = [NSDictionary dictionaryWithObjectsAndKeys:f, NSFontAttributeName, [NSColor whiteColor], NSForegroundColorAttributeName, nil];
    double w = text ? MAX(h, [text sizeWithAttributes:at].width + h * 0.6) : h;
    NSImage *img = [[[NSImage alloc] initWithSize:NSMakeSize(w, h)] autorelease];
    [img lockFocus];
    [[NSColor colorWithCalibratedWhite:0.05 alpha:0.85] set];
    [[NSBezierPath bezierPathWithRect:NSMakeRect(0, 0, w, h)] fill];
    if (text) {
        NSSize s = [text sizeWithAttributes:at];
        [text drawAtPoint:NSMakePoint((w - s.width) / 2, (h - s.height) / 2) withAttributes:at];
    } else {
        NSBezierPath *p = [NSBezierPath bezierPath];
        [p moveToPoint:NSMakePoint(w * 0.25, h * 0.5)];
        [p lineToPoint:NSMakePoint(w * 0.43, h * 0.3)];
        [p lineToPoint:NSMakePoint(w * 0.76, h * 0.7)];
        [p setLineWidth:h * 0.11];
        [p setLineCapStyle:NSRoundLineCapStyle];
        [[NSColor whiteColor] set];
        [p stroke];
    }
    [img unlockFocus];
    return LMCardImage(img, (int)w, h, 0);
}

@implementation LMCenteredTextLayer
- (id)init
{
    if ((self = [super init]))
        self.needsDisplayOnBoundsChange = YES;
    return self;
}
- (void)drawInContext:(CGContextRef)ctx
{
    double lineH = self.fontSize * 1.2, d = (self.bounds.size.height - lineH) / 2;
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, 0, -MAX(0, d));
    [super drawInContext:ctx];
    CGContextRestoreGState(ctx);
}
@end

CATextLayer *LMPillText(double size, BOOL bold, double white)
{
    CATextLayer *t = [LMCenteredTextLayer layer];
    t.font = (CFTypeRef)(bold ? [NSFont boldSystemFontOfSize:size] : [NSFont systemFontOfSize:size]);
    t.fontSize = size;
    t.foregroundColor = LMGrey(white, 1);
    t.anchorPoint = CGPointMake(0, 0);
    t.truncationMode = kCATruncationEnd;
    t.alignmentMode = kCAAlignmentCenter;
    return t;
}

double LMTextWidth(NSString *s, double size, BOOL bold)
{
    NSFont *f = bold ? [NSFont boldSystemFontOfSize:size] : [NSFont systemFontOfSize:size];
    return [s sizeWithAttributes:[NSDictionary dictionaryWithObject:f forKey:NSFontAttributeName]].width;
}

NSString *LMClockString(void)
{
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSCalendarDate *n = [NSCalendarDate calendarDate];
    int h = [n hourOfDay] % 12;
    if ([[d stringForKey:@"LMClock"] isEqual:@"Off"])
        return @"";
    if ([[d stringForKey:@"LMTimeFormat"] isEqual:@"24"])
        return [NSString stringWithFormat:@"%d:%02d", [n hourOfDay], [n minuteOfHour]];
    return [NSString stringWithFormat:@"%d:%02d %@", h ? h : 12, [n minuteOfHour], [n hourOfDay] < 12 ? @"AM" : @"PM"];
}

/* a QR code of text (a share link): black modules on white with the standard 4-module quiet
   zone, one pixel per module (draw it with a nearest-neighbour filter). Uses Nayuki's
   qrcodegen (MIT, Shared/qrcodegen.c). Medium error correction, as phone scanners like. */
static void qrFree(void *info, const void *data, size_t size)
{
    free((void *)data);
}

CGImageRef LMQRImage(NSString *text)
{
    uint8_t qr[qrcodegen_BUFFER_LEN_MAX], tmp[qrcodegen_BUFFER_LEN_MAX];
    const char *s = [text UTF8String];
    CGColorSpaceRef cs;
    CGDataProviderRef prov;
    CGImageRef out;
    unsigned char *px;
    int size, n, x, y;
    if (!s || !qrcodegen_encodeText(s, tmp, qr, qrcodegen_Ecc_MEDIUM, qrcodegen_VERSION_MIN,
                                    qrcodegen_VERSION_MAX, qrcodegen_Mask_AUTO, true))
        return NULL;
    size = qrcodegen_getSize(qr);
    n = size + 8;
    /* our own pixels: CGBitmapContextCreate(NULL, ...) only allocates on 10.6 and later; on
       10.5 its data pointer is NULL (the Share page crashed there, 2026-12-28) */
    px = malloc((size_t)n * n);
    if (!px)
        return NULL;
    for (y = 0; y < n; y++)
        for (x = 0; x < n; x++)          /* the first row is the image's top */
            px[y * n + x] = (x >= 4 && y >= 4 && x < size + 4 && y < size + 4 &&
                             qrcodegen_getModule(qr, x - 4, y - 4)) ? 0 : 255;
    cs = CGColorSpaceCreateDeviceGray();
    prov = CGDataProviderCreateWithData(NULL, px, (size_t)n * n, qrFree);     /* frees px with the image */
    out = CGImageCreate(n, n, 8, 8, n, cs, kCGImageAlphaNone, prov, NULL, false, kCGRenderingIntentDefault);
    CGDataProviderRelease(prov);
    CGColorSpaceRelease(cs);
    return out;
}
