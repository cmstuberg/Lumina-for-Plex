/* LMDeskSettings: Lumina's Settings in the Desktop skin (Plex Web's settings page, from the
 * user's screenshots): the top bar stays; categories are listed at the left (the chosen one in
 * amber), its settings at the right, each with its note under it and its value at the right
 * edge. A click on a setting changes it (cycles its value, or runs it); a click on a category
 * shows it. A visible bar scrolls long lists (no wheel needed). Esc closes.
 *
 * It takes its content from the same delegate as LMSettingsView (settingsModel,
 * settingsChose:, settingsClosed), so LMAppController uses either one. */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import "LMInput.h"
#import "LMSettingsView.h"

@interface LMDeskSettings : NSView {
    id              delegate;
    CALayer        *backBtn, *root, *ct, *thumb, *vTrack, *hi, *catHi;
    CATextLayer    *titleL;
    NSMutableArray *catLayers, *rowLayers;   /* rowLayers: per row [bg, title, note, value] */
    NSArray        *model;
    NSTrackingArea *tracking;
    int             cat, hotRow, hotCat, focusRow, downKind, downIndex;
    BOOL            dragging;
    double          scrollY, totalH, dragOffset;
}
- (void)setDelegate:(id)d;
- (void)show;
- (void)showFocusing:(int)n;
- (void)reload;
- (BOOL)performAction:(LMAction)a;
- (void)scrollBy:(double)px;
@end
