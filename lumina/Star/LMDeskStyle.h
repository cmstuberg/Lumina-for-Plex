/* LMDeskStyle: the Desktop skin's look, measured from Plex Web 4.162 screenshots
 * (2026-12-28, ~/ppc-projects/lumina-shots): page #282828, top bar #0d0d0d, side panel and
 * menus #2a2e32, search pill #323232, Plex's amber, 2:3 posters 146 x 219 with a 28 pt gap,
 * row headings 22 pt bold, card text 14 / 13 pt grey. Points, not scaled: a Mac window is
 * laid out 1:1 (the HTPC skin scales to the screen's height instead). */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>

#define DK_BAR_H   56.0          /* the top bar */
#define DK_RAIL_W  64.0          /* the icon rail down the left edge */
#define DK_PANEL_W 264.0         /* the labelled panel the hamburger opens */
#define DK_LEFT    106.0         /* where page content starts (posters, headings) */
#define DK_RIGHT   42.0          /* right margin */

CGColorRef LMDeskColor(double r, double g, double b, double a);   /* autoreleased */
CGColorRef LMDeskPage(void);     /* #282828 */
CGColorRef LMDeskBar(void);      /* #0d0d0d */
CGColorRef LMDeskPanel(void);    /* #2a2e32 */
CGColorRef LMDeskField(void);    /* #323232 */
CGColorRef LMDeskGold(void);     /* #e5a00d */
CGColorRef LMDeskGrey(double white, double alpha);

/* a left-aligned, single-line text layer (anchor bottom left; truncates with an ellipsis) */
CATextLayer *LMDeskLabel(double size, BOOL bold, double white);

/* a circle of diameter d points, filled and/or outlined, as an image (own pixels: the
   bitmap-context-without-a-buffer shortcut only works on 10.6+) */
/* a round button of diameter d with a white chevron exactly centred in it (not a text glyph,
   whose font metrics sit off-centre); bgAlpha is the white of the disc */
CGImageRef LMDeskArrowButton(int d, BOOL right, double bgAlpha);
CGImageRef LMDeskCircle(int d, double fr, double fg, double fb, double fa, double lineWidth, double lr, double lg, double lb);

/* a tooltip for the button at `anchor` (view coordinates) after half a second of rest:
   side 0 puts it below the button, 1 to its right; text nil (or the mouse leaving) hides it */
void LMDeskTip(NSView *view, NSString *text, NSRect anchor, int side);
