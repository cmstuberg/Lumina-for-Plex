/* LMDeskNav: the Desktop skin's shell, above every screen: a top bar (hamburger, the app's
 * name, a search pill, settings, your avatar) and an icon rail down the left edge (Home and
 * your libraries; the current one in amber). The hamburger opens a labelled panel with every
 * entry (Home, libraries, Watchlist, Discover, Live TV, More, Settings), as in Plex Web.
 *
 * It answers LMSidebar's calls (the HTPC skin's rail), so LMAppController drives either one the
 * same way; its frame is the whole window and clicks outside the bars pass to the screen
 * underneath. Mouse first; arrows, Return and Esc work in the panel. Core Animation under
 * the Cube's rules (LMHomeView.h). */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import "LMInput.h"
#import "LMSidebar.h"

@interface LMDeskNav : NSView {
    id              delegate;
    CALayer        *root, *barBg, *railBg, *panelBg, *panelHi, *railHi, *railBar, *avatarL, *searchPill, *searchIcon, *burger[3];
    CATextLayer    *logoL, *searchText, *nameL;
    NSArray        *items;
    NSMutableArray *railLayers, *panelLayers;     /* icon layers; per panel row: [icon, title, sub] */
    NSString       *current, *accountName;
    CGImageRef      avatarImg;
    int             hover, focus;                 /* hover: an item index, or one of the specials below */
    BOOL            open;
    NSTrackingArea *tracking;
    NSMutableArray *railMap;                       /* rail slot -> index into items */
    NSMutableString *query;                        /* the search box's text */
    BOOL            searching;                     /* the box has the keyboard */
    CALayer        *caret;
}
- (void)setDelegate:(id)d;
- (void)setItems:(NSArray *)list;
- (void)setAccountName:(NSString *)name;
- (void)setAvatar:(NSImage *)img;
- (void)setCurrent:(NSString *)idOfItem;
+ (NSString *)idOf:(NSDictionary *)item;
- (BOOL)isOpen;
- (void)openPanel;
- (void)closePanel;
- (BOOL)performAction:(LMAction)a;
- (void)startReorder;                              /* the HTPC rail's Reorder: not needed here */
/* the search box: Search opens the page and calls -beginSearch; typing goes to the delegate as
   -sidebarSearchChanged:, Return or Down hands the keys to the results (-sidebarSearchDone),
   Esc leaves (-sidebarSearchCancelled) */
- (void)beginSearch;
- (void)endSearch;
- (void)resumeSearch:(NSString *)q;
- (void)typeText:(NSString *)s;                    /* tests */
@end
