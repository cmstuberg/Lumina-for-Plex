/* LMGridView: a library as a wall of posters, HTPC skin (Plex HTPC's library pages).
 * Tabs across the top (Recommended, Library, Categories; user 2026-12-11), the library's name and count with
 * Sort and Filter beside them, then posters with their titles under them. Collections and
 * playlists open as walls of their own; Back steps out of them, then back to where you
 * came from. Up from the grid reaches Sort/Filter, then the tabs; Left at the first
 * column opens the rail. Keyboard and remote only (the mouse wall is in git: 6adbb9c).
 *
 * Big libraries: items load in pages of 60 as the focus moves, and a fixed pool of card
 * layers is moved around as the wall scrolls (layers are made once and reused: the
 * Cube's GeForce rules). One instance serves every library. */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import "LMInput.h"

@class LMEntry, LMLibrary, LMServer;

@interface NSObject (LMGridViewDelegate)
- (void)edgeLeft;
- (void)gridOpen:(LMEntry *)e;
- (void)gridBack;
- (void)gridRecommended:(LMEntry *)section;     /* the Recommended tab: the library's home */
- (void)gridPhotos:(id)grid index:(int)i;       /* a photo: the viewer, from this wall */
@end

enum { LMGridArea = 0, LMPillArea = 1, LMTabArea = 2 };

@interface LMGridView : NSView {
    id              delegate;
    LMLibrary      *library;
    CALayer        *root, *backA, *backB, *gridLayer, *menuPanel, *menuHighlight, *underline, *headerBar;
    CATextLayer    *titleLayer, *countLayer, *clockLayer, *noteLayer;
    NSMutableArray *tabs, *pills;    /* CATextLayers */
    NSMutableArray *pool;            /* card layers, reused as the wall scrolls */
    NSMutableArray *captions;        /* a caption (title, year) under each pooled card */
    NSMutableArray *poolLoaders;     /* their LMGridLoaders */
    NSMutableArray *menuItems;       /* CATextLayers of the open menu */
    NSMutableArray *stack;           /* states: NSMutableDictionary (title, path, query, server, focus, tab) */
    NSMutableArray *items;           /* LMEntry or NSNull while its page loads */
    NSMutableSet   *pagesAsked;
    NSArray        *menuOptions;     /* NSDictionaries: title, and what choosing it does */
    int             total, generation, cols, focus, area, pill, tab, menuFocus;
    BOOL            menuOpen, frontIsA;
    double          k, cardW, cardH, stepX, stepY, gridTop, gridLeft;
    LMEntry        *backdropFor;
}
- (void)setDelegate:(id)d;
- (void)setLibrary:(LMLibrary *)lib;
- (void)showLibrary:(LMEntry *)section;      /* a library from the rail */
- (void)showLibrary:(LMEntry *)section tab:(int)t;    /* 1 Library, 2 Categories */
- (void)showList:(NSString *)title path:(NSString *)path query:(NSDictionary *)q server:(LMServer *)srv;
- (BOOL)performAction:(LMAction)a;
- (void)note:(NSString *)text;
- (LMEntry *)currentLibrary;
- (int)photoCount;
- (LMEntry *)photoAt:(int)i;
- (void)focusIndex:(int)i;
@end
