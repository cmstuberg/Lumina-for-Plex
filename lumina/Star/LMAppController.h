/* LMAppController: Lumina's app (slice 1): opens full screen with the splash, signs in
 * to Plex (PIN, shown across the room), finds the server, and says what it found.
 * Browsing arrives in slice 2. */
#import <Cocoa/Cocoa.h>
#import "LMSession.h"
#import "LMLibrary.h"
#import "LMInput.h"

@class LMScreenView, LMHomeView, LMGridView, LMDetailView, LMPlayer, LMSidebar, LMChoiceView, LMSearchView, LMSettingsView, LMPhotoView, LMUserView, LMScreenSaverView, LMTextEntryView, LMNotice, LMToastView;

@interface LMAppController : NSObject <LMSessionDelegate> {
    NSWindow     *window;
    LMScreenView *screen;           /* the one full-screen view: splash, then messages */
    LMSession    *session;
    LMLibrary    *library;
    id            homeView;         /* made once, shown once signed in (LMHomeView or LMDeskHome) */
    id            gridView;         /* made once, reused for every library (LMGridView or LMDeskGrid) */
    id            recView;          /* a library's Recommended page (Home's layout, its hubs) */
    LMEntry      *recLibrary;       /* the library recView shows */
    id            detailView;       /* made once: movie, show, season, episode pages (LMDetailView or LMDeskDetail) */
    id            listView;         /* a second wall: lists opened from a page (an actor's titles) */
    NSView       *front;            /* the screen in front: gets the remote's actions */
    NSMutableArray *screens;        /* the way back: Home, a wall, a page, ... */
    LMPlayer     *player;           /* while something plays: its own window in front */
    id            sidebar;          /* the rail (LMSidebar), or the Desktop shell (LMDeskNav), over every screen */
    NSArray      *libraryEntries;   /* every library Lumina can show (yours, shared) */
    id            settingsView;
    LMPhotoView  *photoView;
    LMUserView   *userView;
    id            onlineView;       /* Watchlist and Discover (Home's layout) */
    NSString     *onlineKind;
    BOOL          watchlistBusy;
    NSArray      *liveChannels;     /* Live TV: every channel (title, key, thumb) */
    LMScreenSaverView *saver;       /* Settings > Experience > Screen Saver */
    NSTimer      *saverTimer;
    NSTimeInterval lastAct;         /* the last remote/key action through act: */         /* Plex Home: who's watching (slice 7) */
    NSArray      *pendingHome;      /* Home rows that came while a video played */
    NSArray      *homeFull;         /* every Home row as the server sent it (before the user's order and hidden shelves) */
    NSMutableArray *arrKeys;        /* Arrange Home: the shelves' keys in the user's order */
    NSMutableDictionary *arrTitles; /* ... and their titles */
    NSMutableSet *arrHidden;        /* ... and the hidden ones */
    NSString     *arrSel;           /* the shelf being moved */
    NSTimer      *benchTimer;       /* Graphics Test (Settings > Advanced): the frame-time test of Home */
    NSMutableArray *benchLines;
    int           benchPhase, benchTick, benchN;
    double        benchLast, benchT0, benchCpu0, benchDt[400];        /* photos full screen and slideshows (slice 6) */   /* Plex HTPC's two-pane Settings */
    id            searchView;       /* made the first time Search is chosen (LMSearchView or LMDeskSearch) */
    id            choice;           /* the choice page (Options, More): LMChoiceView (HTPC) or LMDeskChoice */
    NSDictionary *choiceFor;        /* the rail item or library the page is about */
    id            entry;            /* write a message (Share, Report Issue): LMTextEntryView or LMDeskEntry */
    LMEntry      *shareItem;        /* what Share / Report Issue is about */
    NSString     *shareLink;        /* its l.plex.tv link (nil until it arrives) */
    NSArray      *shareFriends;     /* Send to Friends: NSDictionaries id, username, title */
    NSMutableSet *sharePicked;      /* their ids, ticked */
    NSString     *entryMode;        /* "friends", "post" or "report": what Send does */
    NSDictionary *reportTo;         /* Report Issue: the server's owner (id, title) */
    /* Watch Together */
    NSArray      *togetherList;     /* rooms on the Watch Together page */
    id            togetherJoin;     /* LMTogether waiting for the room's first state (joining) */
    LMEntry      *togetherEntry;    /* what it plays */
    NSString     *hostedRoom;       /* the room we made: closed when we stop */
    /* notices and updates (1.0) */
    LMNotice     *notice;
    LMToastView  *toast;
    NSString     *updateVersion;    /* a newer version Sparkle found, nil if none */
    NSMutableSet *invitesSeen;      /* Watch Together room ids already announced */
    BOOL          noticesStarted, updateSessionOpen;
    NSString     *myAccountID;
    NSArray      *moreList;         /* More: the libraries in the order shown */
    NSArray      *trackRows;        /* Audio & Subtitles page: entry, streams, rows */
    double        splashShown;
    NSArray      *pendingLines;     /* what to show once the splash has had its time */
    BOOL          ready, failedNoServer;
}
- (void)key:(NSEvent *)e;           /* from the view */
- (void)showPending;
- (void)bringToFront:(NSView *)v;
- (void)goTo:(NSView *)v;
- (void)goBack;
- (void)addScreen:(NSView *)v;
- (id)makeGrid;
- (void)openDetail:(LMEntry *)e;
- (LMLibrary *)library;
- (void)updateSidebar;
- (NSDictionary *)itemForLibrary:(LMEntry *)lib;
- (NSArray *)pinnedIds;
- (void)showMore;
- (void)showSettings:(int)focus;
- (void)showUserPicker;
- (void)showOnline:(NSString *)which;
- (void)showSocial:(NSString *)tab;
- (void)settingChosen:(NSNumber *)n;
- (void)startPlayer:(LMEntry *)e fromStart:(BOOL)fromStart queue:(NSArray *)q;
- (void)showRecommended:(LMEntry *)lib push:(BOOL)push;
- (void)act:(LMAction)a;
- (void)testStep:(NSMutableArray *)steps;
- (void)startSession:(NSString *)v;
- (void)mediaKey:(int)code;         /* from LMApplication */
@end
