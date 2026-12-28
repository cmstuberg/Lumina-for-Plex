/* LMSettingsView: Lumina's Settings, laid out as Plex HTPC's (user's reference shots,
 * 2026-12-15): categories at the left, their settings at the right with values; Up/Down
 * move, Right or Return enters a category, Return changes a setting (cycles its value or
 * runs it), Left goes back to the categories, Esc closes.
 *
 * The app supplies the content (it knows the settings) through the delegate:
 *   settingsModel           NSArray of categories: title, rows (NSArray of rows:
 *                           title, value (optional), key or action (optional), note)
 *   settingsChose:          a row was chosen; the model is read again afterwards */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import "LMInput.h"

@interface NSObject (LMSettingsDelegate)
- (NSArray *)settingsModel;
- (void)settingsChose:(NSDictionary *)row;
- (void)settingsClosed;
@end

@interface LMSettingsView : NSView {
    id              delegate;
    CALayer        *root, *pane;
    CATextLayer    *titleL, *noteL;
    NSMutableArray *rowsL, *rowsR;        /* per row: bg, title, value, icon */
    NSArray        *model;
    int             col, focusL, focusR, offL, offR;
    double          k;
}
- (void)setDelegate:(id)d;
- (void)show;
- (void)showFocusing:(int)n;       /* open on category n */
- (BOOL)performAction:(LMAction)a;
@end
