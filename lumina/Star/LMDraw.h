/* LMDraw: picture helpers shared by Lumina's screens. Every CGImage returned is new
 * (CGImageRelease it); corners are cut into pictures, never clipped by layers. */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>

CGColorRef LMGrey(double white, double alpha);                       /* autoreleased */
/* the image cropped to fill w x h pixels, with rounded corners of radius px */
CGImageRef LMCardImage(NSImage *img, int w, int h, double radius);
/* a dark tile with the title on it, while the real picture loads */
CGImageRef LMPlaceholderImage(NSString *title, int w, int h, double radius, double k);
/* a round dark button with a white chevron (the mouse's way to page) */
CGImageRef LMArrowImage(int size, BOOL right);

/* ---- the HTPC skin ---- */
/* the slate the HTPC skin is drawn on (a soft diagonal gradient), w x h pixels */
CGImageRef LMSlateImage(int w, int h);
CGColorRef LMSlate(void);                                              /* its middle colour */
CGColorRef LMAccent(void);                                             /* amber */
/* a line icon (white, on transparent) of `size` px: "home", "search", "tv", "film",
   "photo", "gear", "more", "bookmark", "compass", "live", "user", "check", "play",
   "restart", "dots", "share", "people" */
CGImageRef LMIconImage(NSString *name, int size, double r, double g, double b, double a);
/* a small rounded badge: text (a number) or a check mark when text is nil */
CGImageRef LMBadgeImage(NSString *text, int h, double k);

/* A text layer that centres its (single) line vertically in its bounds: CATextLayer draws
   from the top, so text in pills, chips and tabs sat high (user, 2026-12-11). The
   background colour is the layer's own; only the text moves. */
@interface LMCenteredTextLayer : CATextLayer
@end
/* a centred, single-line text layer of `size` points (already scaled) */
CATextLayer *LMPillText(double size, BOOL bold, double white);
/* the drawn width of a string at `size` points (for tabs and pills) */
double LMTextWidth(NSString *s, double size, BOOL bold);

/* the clock as Settings asks: "" when the clock is off (LMClock "Off"), else 12-hour
   ("7:42 PM") or 24-hour ("19:42", LMTimeFormat "24") */
NSString *LMClockString(void);

/* a QR code of text, one pixel per module with a quiet zone (scale it up crisply); NULL if
   the text is too long. The caller releases it. */
CGImageRef LMQRImage(NSString *text);
