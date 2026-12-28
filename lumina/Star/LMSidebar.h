/* LMSidebar: the HTPC skin's navigation (Plex HTPC's rail): a column of icons down the left
 * edge of every screen, the current section's in amber. Left at the start of a screen's
 * content opens it into a labelled panel (Search, Home, each library, the online pages,
 * More, Settings); Up/Down choose, Return opens, Right or Esc closes it again. */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import "LMInput.h"

@interface NSObject (LMSidebarDelegate)
- (void)sidebarChose:(NSDictionary *)item;       /* kind, title, icon, entry (a library) */
- (void)sidebarClosed;
- (void)sidebarOptions:(NSDictionary *)item;     /* Left (or Menu) on a library: Unpin / Reorder */
- (void)sidebarReordered:(NSArray *)items;       /* the rail's new order, after Reorder */
- (void)sidebarAccount;                          /* Up from the top item: the user picker */
@end

@interface LMSidebar : NSView {
    id              delegate;
    CALayer        *root, *panel, *highlight, *avatar, *handle;
    CATextLayer    *nameLayer;
    NSArray        *items;
    NSMutableArray *icons, *labels, *subs;
    NSString       *current;          /* kind or library key of the section shown */
    int             focus, offset;
    BOOL            open, reordering, onHandle;   /* onHandle: Left reached the library's dots */
    double          openedAt;          /* Left soon after opening doesn't reach Options */
    double          k;
}
- (void)setDelegate:(id)d;
/* NSDictionaries: kind (search, home, library, watchlist, discover, live, more, settings),
   title, icon, sub (shown small: a shared library's server), entry (LMEntry, libraries) */
- (void)setItems:(NSArray *)list;
- (void)setAccountName:(NSString *)name;
- (void)setAvatar:(NSImage *)img;                /* the account's picture (cut round here) */
- (void)setCurrent:(NSString *)idOfItem;          /* kind, or "library:<key>@<server>" */
+ (NSString *)idOf:(NSDictionary *)item;
- (BOOL)isOpen;
- (void)openPanel;
- (void)closePanel;
- (BOOL)performAction:(LMAction)a;
- (void)startReorder;                            /* Up/Down move the focused library; Return ends */
@end
