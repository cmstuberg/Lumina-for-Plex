#import "LMAppController.h"
#import <Carbon/Carbon.h>
#import "LMHomeView.h"
#import "LMGridView.h"
#import "LMDetailView.h"
#import "LMTogether.h"
#import "LMNotice.h"
#import "LMDesk.h"
#import <Sparkle/Sparkle.h>
#import "LMPlayer.h"
#import "LMSidebar.h"
#import "LMChoiceView.h"
#import "LMTextEntryView.h"
#import "LMDraw.h"
#import "LMSearchView.h"
#import "LMSettingsView.h"
#import "LMPhotoView.h"
#import "LMUserView.h"
#import "LMScreenSaverView.h"
#include <sys/sysctl.h>
#import "LMPlayback.h"
#import "LMGPU.h"
#include <sys/resource.h>
#import "LMInput.h"
#import "LMArt.h"

#define SPLASH_MIN 2.5          /* seconds the splash stays up at least (as Sonora) */

/* ---- the screen: the splash (whole picture, dark bars where the screen's shape differs)
 * or a few lines of large text, centred. Plain Quartz drawing, no layers: it must work
 * on every GPU, Rage 128 included. ---- */

@interface LMScreenView : NSView {
    NSImage *splash;
    NSArray *lines;     /* NSDictionaries: text, size, bold, dim */
    LMAppController *owner;
}
- (void)setOwner:(LMAppController *)o;
- (void)setSplash:(NSImage *)i;
- (void)setLines:(NSArray *)l;
@end

@implementation LMScreenView
- (void)setOwner:(LMAppController *)o { owner = o; }
- (void)setSplash:(NSImage *)i { [splash autorelease]; splash = [i retain]; [self setNeedsDisplay:YES]; }
- (void)setLines:(NSArray *)l
{
    [lines autorelease];
    lines = [l retain];
    [splash release];
    splash = nil;
    [self setNeedsDisplay:YES];
}
- (void)dealloc { [splash release]; [lines release]; [super dealloc]; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)isOpaque { return YES; }
- (void)keyDown:(NSEvent *)e { [owner key:e]; }

- (void)drawRect:(NSRect)r
{
    NSRect b = [self bounds];
    [[NSColor blackColor] set];
    NSRectFill(b);
    if (splash) {
        /* aspect FIT: the whole splash, letterboxed (user, 2026-12-09) */
        NSSize is = [splash size];
        double scale;
        NSRect dst;
        if (is.width <= 0 || is.height <= 0)
            return;
        scale = MIN(b.size.width / is.width, b.size.height / is.height);
        dst.size = NSMakeSize(is.width * scale, is.height * scale);
        dst.origin = NSMakePoint(floor((b.size.width - dst.size.width) / 2), floor((b.size.height - dst.size.height) / 2));
        [[NSGraphicsContext currentContext] setImageInterpolation:NSImageInterpolationHigh];
        [splash drawInRect:dst fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:1.0];
        return;
    }
    {
        /* text sized for across the room: scaled to the screen height (1080 = 1.0) */
        double k = b.size.height / 1080.0, total = 0, y;
        NSMutableArray *strs = [NSMutableArray array];
        NSEnumerator *e = [lines objectEnumerator];
        NSDictionary *l;
        NSMutableParagraphStyle *ps = [[[NSMutableParagraphStyle alloc] init] autorelease];
        NSAttributedString *s;
        [ps setAlignment:NSCenterTextAlignment];
        while ((l = [e nextObject])) {
            double size = [[l objectForKey:@"size"] doubleValue] * k;
            NSFont *f = [[l objectForKey:@"bold"] boolValue] ? [NSFont boldSystemFontOfSize:size] : [NSFont systemFontOfSize:size];
            NSColor *c = [[l objectForKey:@"dim"] boolValue] ? [NSColor colorWithCalibratedWhite:0.6 alpha:1] : [NSColor whiteColor];
            s = [[[NSAttributedString alloc] initWithString:[l objectForKey:@"text"] attributes:
                  [NSDictionary dictionaryWithObjectsAndKeys:f, NSFontAttributeName, c, NSForegroundColorAttributeName,
                   ps, NSParagraphStyleAttributeName, nil]] autorelease];
            [strs addObject:s];
            total += [s size].height + 18 * k;
        }
        y = (b.size.height + total) / 2;
        e = [strs objectEnumerator];
        while ((s = [e nextObject])) {
            double h = [s size].height;
            y -= h;
            [s drawInRect:NSMakeRect(60 * k, y, b.size.width - 120 * k, h)];
            y -= 18 * k;
        }
    }
}
@end

/* borderless, yet it takes the keyboard */
@interface LMWindow : NSWindow
@end
@implementation LMWindow
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)canBecomeMainWindow { return YES; }
@end

static NSDictionary *line(NSString *text, double size, BOOL bold, BOOL dim)
{
    return [NSDictionary dictionaryWithObjectsAndKeys:text, @"text", [NSNumber numberWithDouble:size], @"size",
            [NSNumber numberWithBool:bold], @"bold", [NSNumber numberWithBool:dim], @"dim", nil];
}

@interface LMAppController (Arrange)
- (id)choicePage;
- (void)showMore;
- (void)updateSidebar;
- (NSArray *)arrangedRows:(NSArray *)rows dropHidden:(BOOL)drop;
- (void)arrangeDone;
- (void)arrangeBack;
- (void)libArrBack;
- (void)benchStart;
- (void)benchNextPhase;
- (void)libArrStart;
- (void)arrangeStart;
- (NSDictionary *)itemForLibrary:(LMEntry *)lib;
- (NSArray *)pinnedIds;
@end

@interface LMAppController (Together)
- (void)createTogether;
- (void)showTogetherRooms;
- (void)startNotices;
- (void)checkForUpdatesWithUI;
@end

@implementation LMAppController

- (void)makeMenu
{
    /* the menu bar is hidden while full screen, but Cmd-Q still has to work */
    NSMenu *bar = [[[NSMenu alloc] initWithTitle:@""] autorelease], *app = [[[NSMenu alloc] initWithTitle:@"Lumina"] autorelease];
    NSMenuItem *it = [[[NSMenuItem alloc] initWithTitle:@"Lumina" action:NULL keyEquivalent:@""] autorelease];
    [app addItemWithTitle:@"Hide Lumina" action:@selector(hide:) keyEquivalent:@"h"];
    [[app addItemWithTitle:@"Check for Updates\u2026" action:@selector(checkForUpdatesWithUI) keyEquivalent:@""] setTarget:self];
    [app addItem:[NSMenuItem separatorItem]];
    [app addItemWithTitle:@"Quit Lumina" action:@selector(terminate:) keyEquivalent:@"q"];
    [it setSubmenu:app];
    [bar addItem:it];
    [NSApp setMainMenu:bar];
}

/* Settings > Experience > Visibility: full screen, or a window at 16:9, two thirds of the
   screen wide (the screens are laid out from its size, so a change restarts Lumina) */
static BOOL windowed(void)
{
    return [[[NSUserDefaults standardUserDefaults] stringForKey:@"LMVisibility"] isEqual:@"Window"];
}

- (NSRect)playerFrame
{
    return windowed() ? [window contentRectForFrameRect:[window frame]] : [[NSScreen mainScreen] frame];
}

- (void)relaunch
{
    NSString *path = [[NSBundle mainBundle] bundlePath];
    [NSTask launchedTaskWithLaunchPath:@"/bin/sh" arguments:[NSArray arrayWithObjects:@"-c",
        [NSString stringWithFormat:@"sleep 1; /usr/bin/open \"%@\"", path], nil]];
    [NSApp terminate:nil];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)a
{
    /* Not while an update is going: Lumina's own window is hidden for Sparkle's dialogs, so when Sparkle closes its
       "Updating" window just after it starts the install on a background thread, no window is left and the app
       would quit in the middle of the install (leaving the old app and a stray copy; found 2026-12-31). Sparkle
       quits the app itself when the install is done. */
    if (updateSessionOpen || [[SUUpdater sharedUpdater] updateInProgress])
        return NO;
    return YES;
}

- (void)applicationDidFinishLaunching:(NSNotification *)n
{
    NSRect f = [[NSScreen mainScreen] frame];
    NSLog(@"Lumina: graphics: %@", LMGPUSummary());
    NSRect vis = [[NSScreen mainScreen] visibleFrame];
    if (windowed()) {
        double w = floor(vis.size.width * 2 / 3), h = floor(w * 9 / 16);
        f = NSMakeRect(vis.origin.x + (vis.size.width - w) / 2, vis.origin.y + (vis.size.height - h) / 2, w, h);
    }
    NSString *v = [[[NSBundle mainBundle] infoDictionary] objectForKey:@"CFBundleShortVersionString"];
    NSImage *img = [[[NSImage alloc] initWithContentsOfFile:
                     [[NSBundle mainBundle] pathForResource:@"splash" ofType:@"jpg"]] autorelease];
    [self makeMenu];
    window = [[LMWindow alloc] initWithContentRect:f styleMask:windowed() ? (NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask)
                                                                       : NSBorderlessWindowMask
                                           backing:NSBackingStoreBuffered defer:NO];
    if (windowed())
        [window setTitle:@"Lumina"];
    [window setBackgroundColor:[NSColor blackColor]];
    [window setOpaque:YES];
    [window setAcceptsMouseMovedEvents:YES];
    {
        /* a layer-backed container (layer-hosting views in a plain window don't refresh on
           10.5); the message screen and Home are siblings in it */
        NSView *box = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, f.size.width, f.size.height)] autorelease];
        [box setWantsLayer:YES];
        [window setContentView:box];
        screen = [[LMScreenView alloc] initWithFrame:[box bounds]];
        [screen setOwner:self];
        [screen setSplash:img];
        [box addSubview:screen];
    }
    if (!windowed())
        SetSystemUIMode(kUIModeAllHidden, kUIOptionAutoShowMenuBar);   /* full screen first */
    [window makeKeyAndOrderFront:nil];
    [window makeFirstResponder:screen];
    [NSApp activateIgnoringOtherApps:YES];
    splashShown = [NSDate timeIntervalSinceReferenceDate];
    NSLog(@"Lumina %@: screen %.0fx%.0f, splash %s, skin %s", v, f.size.width, f.size.height, img ? "shown" : "MISSING", LMSkinIsDesktop() ? "Desktop" : "HTPC");

    /* after the splash has drawn: reading the Keychain can bring up "allow Lumina to use
       this item?" (an unsigned app after an update), which waits on this thread */
    [self performSelector:@selector(startSession:) withObject:v ? v : @"0" afterDelay:0.3];
}

- (void)startSession:(NSString *)v
{
    session = [[LMSession alloc] initWithService:[[NSBundle mainBundle] bundleIdentifier]
                                         version:v delegate:self];
    if ([[NSUserDefaults standardUserDefaults] boolForKey:@"LuminaDevSignIn"])
        [session signIn];          /* developers: sign this copy in to plex.tv (an account token for tests) */
    else
        [session connect];
}

/* text goes up once the splash has been on screen long enough */
- (void)show:(NSArray *)lines
{
    double wait = SPLASH_MIN - ([NSDate timeIntervalSinceReferenceDate] - splashShown);
    [pendingLines autorelease];
    pendingLines = [lines retain];
    if (wait > 0) {
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(showPending) object:nil];
        [self performSelector:@selector(showPending) withObject:nil afterDelay:wait];
    } else {
        [self showPending];
    }
}

- (void)showPending
{
    if (pendingLines)
        [screen setLines:pendingLines];
    [pendingLines release];
    pendingLines = nil;
}

/* ---- session ---- */

- (void)session:(LMSession *)s showPin:(NSString *)code url:(NSString *)url
{
    NSLog(@"Lumina: sign-in PIN shown");
    if ([[NSUserDefaults standardUserDefaults] boolForKey:@"LuminaDevSignIn"])
        NSLog(@"Lumina: dev sign-in code %@", code);     /* developers: the code, for a sign-in over ssh */
    [self show:[NSArray arrayWithObjects:
                line(@"Sign in to Plex", 64, YES, NO),
                line(@"On a phone or computer, go to", 36, NO, YES),
                line(@"plex.tv/link", 54, YES, NO),
                line(@"and enter this code:", 36, NO, YES),
                line(code ? code : @"", 150, YES, NO),
                line(@"Esc cancels", 28, NO, YES), nil]];
}

- (void)session:(LMSession *)s failed:(NSString *)why needsSignIn:(BOOL)needsSignIn
{
    NSLog(@"Lumina: session failed (%@), needs sign-in %d", why, needsSignIn);
    if (needsSignIn) {
        [session signIn];
        return;
    }
    failedNoServer = YES;
    [self show:[NSArray arrayWithObjects:
                line(@"Can't reach your Plex Media Server", 56, YES, NO),
                line(why ? why : @"", 30, NO, YES),
                line(@"Return tries again  ·  S signs in with a different Plex account  ·  Esc quits", 30, NO, YES), nil]];
}

- (void)sessionReady:(LMSession *)s
{
    ready = YES;
    failedNoServer = NO;
    NSLog(@"Lumina: ready, server %@", [session serverName]);
    [self show:[NSArray arrayWithObjects:
                line(@"Signed in", 64, YES, NO),
                line([NSString stringWithFormat:@"Server: %@", [session serverName] ? [session serverName] : @"?"], 40, NO, YES),
                line(@"Loading Home…", 32, NO, YES), nil]];
    [[LMArt shared] setClient:[session client]];
    [[LMArt shared] setDirectory:[@"~/Library/Caches/Lumina/Art" stringByExpandingTildeInPath]];
    [library release];
    library = [[LMLibrary alloc] initWithSession:session];
    [library loadHomeFor:self selector:@selector(gotHome:)];
}

/* ---- Graphics Test (Settings > Advanced): how smoothly this Mac draws Home ---- */

#define BENCH_TICKS 180                      /* a phase: 3 s of a 60 Hz timer */

static double benchCPUSeconds(void)
{
    struct rusage ru;
    getrusage(RUSAGE_SELF, &ru);
    return ru.ru_utime.tv_sec + ru.ru_stime.tv_sec + (ru.ru_utime.tv_usec + ru.ru_stime.tv_usec) / 1e6;
}

static int benchCompare(const void *a, const void *b)
{
    double x = *(const double *)a, y = *(const double *)b;
    return x < y ? -1 : (x > y ? 1 : 0);
}

- (void)benchStart
{
    if (benchTimer || benchPhase > 0)
        return;
    [settingsView setHidden:YES];
    [screens removeAllObjects];
    [self bringToFront:homeView];
    [benchLines release];
    benchLines = [[NSMutableArray alloc] init];
    benchPhase = -1;
    NSLog(@"Lumina: graphics test starts: %@, skin %@", LMGPUSummary(), LMSkinIsDesktop() ? @"Desktop" : @"HTPC");
    [self performSelector:@selector(benchNextPhase) withObject:nil afterDelay:1.0];
}

- (void)benchTickFired:(NSTimer *)t
{
    double now = CACurrentMediaTime();
    if (benchLast > 0 && benchN < 400)
        benchDt[benchN++] = now - benchLast;
    benchLast = now;
    benchTick++;
    if (benchPhase == 1) {                                  /* Home: one row at a time, down and back up */
        if (benchTick % 12 == 0)
            [homeView performAction:benchTick < BENCH_TICKS / 2 ? LMActDown : LMActUp];
    } else if (benchPhase == 2) {                           /* Desktop: a steady scroll, as the scroll bar gives; HTPC: along a shelf */
        if (LMSkinIsDesktop())
            [(LMDeskHome *)homeView scrollBy:benchTick < BENCH_TICKS / 2 ? 14 : -14];
        else if (benchTick % 9 == 0)
            [homeView performAction:benchTick < BENCH_TICKS / 2 ? LMActRight : LMActLeft];
    }
    if (benchTick >= BENCH_TICKS) {
        double sorted[400], sum = 0, wall = benchLast - benchT0, cpu = benchCPUSeconds() - benchCpu0;
        int i, over = 0;
        NSString *names[3] = { @"Idle", @"Between shelves", LMSkinIsDesktop() ? @"Steady scroll" : @"Along a shelf" };
        [benchTimer invalidate];
        benchTimer = nil;
        memcpy(sorted, benchDt, sizeof(double) * benchN);
        qsort(sorted, benchN, sizeof(double), benchCompare);
        for (i = 0; i < benchN; i++) {
            sum += sorted[i];
            if (sorted[i] > 0.0334)
                over++;
        }
        {
            NSString *line = [NSString stringWithFormat:@"%@: %.0f fps, slowest %.0f ms, %d slow, %.0f%% CPU",
                              names[benchPhase], wall > 0 ? benchN / wall : 0, benchN ? sorted[benchN - 1] * 1000 : 0, over, wall > 0 ? 100 * cpu / wall : 0];
            NSLog(@"Lumina: bench %d: %@ (average %.1f ms, 95%% under %.1f ms)", benchPhase, line,
                  benchN ? sum / benchN * 1000 : 0, benchN ? sorted[(int)(benchN * 0.95)] * 1000 : 0);
            [benchLines addObject:line];
        }
        [self performSelector:@selector(benchNextPhase) withObject:nil afterDelay:0.6];
    }
}

- (void)benchNextPhase
{
    benchPhase++;
    if (benchPhase >= 3) {
        [[self choicePage] showTitle:@"Graphics Test" subtitle:LMGPUSummary()
                             choices:[benchLines arrayByAddingObject:@"Done"] focus:(int)[benchLines count]
                              target:self chose:@selector(benchDone:) cancelled:@selector(benchDone:)];
        NSLog(@"Lumina: graphics test done");
        benchPhase = 0;
        return;
    }
    benchTick = benchN = 0;
    benchLast = 0;
    benchT0 = CACurrentMediaTime();
    benchCpu0 = benchCPUSeconds();
    benchTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 / 60 target:self selector:@selector(benchTickFired:) userInfo:nil repeats:YES];
}

- (void)benchDone:(id)n
{
    [choice setHidden:YES];
    [window makeFirstResponder:front];
}

/* ---- Arrange Home: the user's order of the shelves, and shelves they hid (user, 2026-12-29) ---- */

static NSString *shelfKey(LMRow *r) { return [NSString stringWithFormat:@"%@|%@", [r identifier], [r title]]; }

/* the rows in the saved order (rows not in it keep their place after the others), the Libraries
   row last; hidden shelves dropped when asked */
- (NSArray *)arrangedRows:(NSArray *)rows dropHidden:(BOOL)drop
{
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSArray *order = [d arrayForKey:@"LMHomeOrder"], *hidden = [d arrayForKey:@"LMHomeHidden"];
    NSMutableArray *movable = [NSMutableArray array], *fixed = [NSMutableArray array], *out = [NSMutableArray array];
    NSEnumerator *e = [rows objectEnumerator];
    LMRow *r;
    int i;
    while ((r = [e nextObject]))
        [[[r identifier] isEqual:@"lumina.libraries"] ? fixed : movable addObject:r];
    for (i = 0; i < (int)[order count]; i++) {
        NSEnumerator *me = [[[movable copy] autorelease] objectEnumerator];
        while ((r = [me nextObject]))
            if ([shelfKey(r) isEqual:[order objectAtIndex:i]]) {
                [out addObject:r];
                [movable removeObject:r];
            }
    }
    [out addObjectsFromArray:movable];
    if (drop && [hidden count]) {
        for (i = (int)[out count] - 1; i >= 0; i--)
            if ([hidden containsObject:shelfKey([out objectAtIndex:i])])
                [out removeObjectAtIndex:i];
    }
    [out addObjectsFromArray:fixed];
    return out;
}

- (void)arrangeSave
{
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setObject:[NSArray arrayWithArray:arrKeys] forKey:@"LMHomeOrder"];
    [d setObject:[arrHidden allObjects] forKey:@"LMHomeHidden"];
    [d synchronize];
    [homeView setRows:[self arrangedRows:homeFull dropHidden:YES]];
}

- (void)arrangeShowList:(int)focus
{
    NSMutableArray *labels = [NSMutableArray array];
    int i;
    for (i = 0; i < (int)[arrKeys count]; i++) {
        NSString *k = [arrKeys objectAtIndex:i];
        [labels addObject:[arrHidden containsObject:k] ? [NSString stringWithFormat:@"%@  (hidden)", [arrTitles objectForKey:k]] : [arrTitles objectForKey:k]];
    }
    [labels addObject:@"Reset to the server's order and show all"];
    [labels addObject:@"Done"];
    [[self choicePage] showTitle:@"Arrange Home" subtitle:@"Choose a shelf to move it up or down, or to hide it"
                         choices:labels focus:focus target:self chose:@selector(arrangeChose:) cancelled:@selector(arrangeDone)];
}

- (void)arrangeStart
{
    NSEnumerator *e = [[self arrangedRows:homeFull dropHidden:NO] objectEnumerator];
    NSArray *hid = [[NSUserDefaults standardUserDefaults] arrayForKey:@"LMHomeHidden"];
    LMRow *r;
    [arrKeys autorelease];
    [arrTitles autorelease];
    [arrHidden autorelease];
    arrKeys = [[NSMutableArray alloc] init];
    arrTitles = [[NSMutableDictionary alloc] init];
    arrHidden = [[NSMutableSet alloc] initWithArray:hid ? hid : [NSArray array]];
    while ((r = [e nextObject])) {
        if ([[r identifier] isEqual:@"lumina.libraries"])
            continue;
        [arrKeys addObject:shelfKey(r)];
        [arrTitles setObject:[r title] forKey:shelfKey(r)];
    }
    if (![arrKeys count]) {
        [self showNoticeTitle:@"Arrange Home" text:@"Home's shelves haven't loaded yet"];
        return;
    }
    [self arrangeShowList:0];
}

- (void)arrangeChose:(NSNumber *)n
{
    int i = [n intValue];
    if (i < (int)[arrKeys count]) {
        NSString *k = [arrKeys objectAtIndex:i];
        [arrSel autorelease];
        arrSel = [k retain];
        [[self choicePage] showTitle:[arrTitles objectForKey:k] subtitle:nil
                             choices:[NSArray arrayWithObjects:@"Move Up", @"Move Down", [arrHidden containsObject:k] ? @"Show" : @"Hide", @"Back", nil]
                               focus:0 target:self chose:@selector(arrangeShelfChose:) cancelled:@selector(arrangeBack)];
    } else if (i == (int)[arrKeys count]) {                      /* reset */
        [arrHidden removeAllObjects];
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"LMHomeOrder"];
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"LMHomeHidden"];
        [arrKeys removeAllObjects];
        {
            NSEnumerator *e = [homeFull objectEnumerator];
            LMRow *r;
            while ((r = [e nextObject]))
                if (![[r identifier] isEqual:@"lumina.libraries"])
                    [arrKeys addObject:shelfKey(r)];
        }
        [homeView setRows:[self arrangedRows:homeFull dropHidden:YES]];
        [self arrangeShowList:0];
    } else
        [self arrangeDone];
}

- (void)arrangeBack { [self arrangeShowList:(int)[arrKeys indexOfObject:arrSel]]; }

- (void)arrangeDone
{
    [choice setHidden:YES];
    [window makeFirstResponder:front];
}

- (void)arrangeShelfChose:(NSNumber *)n
{
    int at = (int)[arrKeys indexOfObject:arrSel], i = [n intValue];
    if (at == NSNotFound) {
        [self arrangeDone];
        return;
    }
    if (i == 0 && at > 0) {
        [arrKeys exchangeObjectAtIndex:at withObjectAtIndex:at - 1];
        at--;
    } else if (i == 1 && at < (int)[arrKeys count] - 1) {
        [arrKeys exchangeObjectAtIndex:at withObjectAtIndex:at + 1];
        at++;
    } else if (i == 2) {
        if ([arrHidden containsObject:arrSel])
            [arrHidden removeObject:arrSel];
        else
            [arrHidden addObject:arrSel];
    }
    [self arrangeSave];
    if (i == 3)
        [self arrangeShowList:at];
    else
        [self arrangeChose:[NSNumber numberWithInt:at]];              /* stay on the shelf: move it again */
}

- (void)gotHome:(NSArray *)rows
{
    double wait = SPLASH_MIN - ([NSDate timeIntervalSinceReferenceDate] - splashShown);
    if (wait > 0) {             /* the splash keeps its time */
        [self performSelector:@selector(gotHome:) withObject:rows afterDelay:wait];
        return;
    }
    [homeFull autorelease];
    homeFull = [rows retain];
    rows = [self arrangedRows:rows dropHidden:YES];       /* the user's order, without shelves they hid */
    if (!homeView) {
        homeView = [[LMSkinHomeClass() alloc] initWithFrame:[[window contentView] bounds]];
        [homeView setDelegate:self];
        [[window contentView] addSubview:homeView];
    }
    if (player) {               /* later: the player's bar and menus draw on the main thread */
        [pendingHome autorelease];
        pendingHome = [rows retain];
    } else
        [homeView setRows:rows];
    {
        static BOOL tabbed;
        if (!tabbed) {
            tabbed = YES;
            [self startNotices];
            [homeView setTabs:[NSArray arrayWithObjects:@"Home", @"Trending", @"Activity", @"Find Friends", @"Profile", @"Watch Together", nil] active:0];
        }
    }
    {   /* the libraries go to the rail */
        NSEnumerator *re = [rows objectEnumerator];
        LMRow *r;
        while ((r = [re nextObject]))
            if ([[r identifier] isEqual:@"lumina.libraries"]) {
                [libraryEntries autorelease];
                libraryEntries = [[r entries] retain];
            }
    }
    if (!sidebar) {
        NSRect cb = [[window contentView] bounds];
        sidebar = [[LMSkinSidebarClass() alloc] initWithFrame:NSMakeRect(0, 0, cb.size.height / 1080.0 * 440, cb.size.height)];
        [sidebar setDelegate:self];
        [[window contentView] addSubview:sidebar positioned:NSWindowAbove relativeTo:nil];
        [sidebar setAccountName:@"Lumina"];
        [NSThread detachNewThreadSelector:@selector(accountThread) toTarget:self withObject:nil];
    }
    [self updateSidebar];
    if (front && front != homeView)
        return;                 /* the shared libraries arrived while a library is open */
    [self bringToFront:homeView];
    NSLog(@"Lumina: Home shown, %u rows", (unsigned)[rows count]);
    if (!saverTimer) {
        lastAct = [NSDate timeIntervalSinceReferenceDate];
        saverTimer = [[NSTimer scheduledTimerWithTimeInterval:5 target:self selector:@selector(saverCheck:) userInfo:nil repeats:YES] retain];
    }
    {
        static BOOL asked;
        if (!asked && [LMPref(@"LMAskUser", @"Off") isEqual:@"On"]) {
            asked = YES;
            [self showUserPicker];
        }
    }
    {   /* developers: defaults write <bundle id> LuminaTestScript "down*7 select wait shot:grid ..." */
        static BOOL started;
        NSString *script = [[NSUserDefaults standardUserDefaults] stringForKey:@"LuminaTestScript"];
        if (script && !started) {
            started = YES;
            [self performSelector:@selector(testStep:) withObject:
             [NSMutableArray arrayWithArray:[script componentsSeparatedByString:@" "]] afterDelay:3];
        }
    }
}

- (LMLibrary *)library { return library; }

- (void)accountThread
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSDictionary *a = [session fetchAccount];
    NSString *name = [a objectForKey:@"title"] ? [a objectForKey:@"title"] : [a objectForKey:@"username"];
    if ([name isKindOfClass:[NSString class]]) {
        [[NSUserDefaults standardUserDefaults] setObject:name forKey:@"LMAccountName"];
        [sidebar performSelectorOnMainThread:@selector(setAccountName:) withObject:name waitUntilDone:NO];
    }
    if ([[a objectForKey:@"thumb"] isKindOfClass:[NSString class]]) {     /* the plex.tv picture */
        PKHTTPResponse *r = PKHTTPPerform(@"GET", [a objectForKey:@"thumb"], nil, nil, NULL);
        NSImage *img = [r ok] ? [[[NSImage alloc] initWithData:[r data]] autorelease] : nil;
        if (img)
            [sidebar performSelectorOnMainThread:@selector(setAvatar:) withObject:img waitUntilDone:NO];
    }
    [pool release];
}

static NSDictionary *navItem(NSString *kind, NSString *title, NSString *icon)
{
    return [NSDictionary dictionaryWithObjectsAndKeys:kind, @"kind", title, @"title", icon, @"icon", nil];
}

/* the rail shows the pinned libraries, in the user's order (LMPinned: sidebar ids);
   by default your own server's. Every library, shared ones too, is under More. */
- (NSArray *)pinnedIds
{
    NSArray *p = [[NSUserDefaults standardUserDefaults] arrayForKey:@"LMPinned"];
    NSMutableArray *own = [NSMutableArray array];
    NSEnumerator *e;
    LMEntry *lib;
    if (p)
        return p;
    e = [libraryEntries objectEnumerator];
    while ((lib = [e nextObject]))
        if ([[lib server] owned])
            [own addObject:[LMSidebar idOf:[self itemForLibrary:lib]]];
    return own;
}

- (NSDictionary *)itemForLibrary:(LMEntry *)lib
{
    NSString *t = [[lib item] typeName];
    NSMutableDictionary *d = [NSMutableDictionary dictionaryWithObjectsAndKeys:@"library", @"kind", [lib title], @"title",
                              [t isEqual:@"show"] ? @"tv" : ([t isEqual:@"photo"] ? @"photo" : @"film"), @"icon", lib, @"entry", nil];
    if (![[lib server] owned])
        [d setObject:[[lib server] name] forKey:@"sub"];
    return d;
}

- (void)updateSidebar
{
    NSMutableArray *items = [NSMutableArray array];
    NSEnumerator *e = [[self pinnedIds] objectEnumerator];
    NSString *pid;
    [items addObject:navItem(@"search", @"Search", @"search")];
    [items addObject:navItem(@"home", @"Home", @"home")];
    while ((pid = [e nextObject])) {
        NSEnumerator *le = [libraryEntries objectEnumerator];
        LMEntry *lib;
        while ((lib = [le nextObject]))
            if ([[LMSidebar idOf:[self itemForLibrary:lib]] isEqual:pid])
                [items addObject:[self itemForLibrary:lib]];
    }
    [items addObject:navItem(@"watchlist", @"Watchlist", @"bookmark")];
    [items addObject:navItem(@"live", @"Live TV", @"live")];
    [items addObject:navItem(@"discover", @"Discover", @"compass")];
    [items addObject:navItem(@"more", @"More", @"more")];
    [items addObject:navItem(@"settings", @"Settings", @"gear")];
    [items addObject:navItem(@"power", @"Power", @"power")];
    [sidebar setItems:items];
}

- (void)setPinned:(NSArray *)ids
{
    [[NSUserDefaults standardUserDefaults] setObject:ids forKey:@"LMPinned"];
    [self updateSidebar];
}

/* ---- the choice page (Options, More) ---- */

- (id)choicePage
{
    if (!choice) {
        choice = [[LMSkinChoiceClass() alloc] initWithFrame:[[window contentView] bounds]];
        [[window contentView] addSubview:choice positioned:NSWindowAbove relativeTo:nil];
    }
    return choice;
}

- (void)choiceCancelled
{
    [choiceFor release];
    choiceFor = nil;
    [window makeFirstResponder:[sidebar isOpen] ? (NSView *)sidebar : front];
}

/* Options on a pinned library: Unpin, Reorder */
- (void)sidebarOptions:(NSDictionary *)item
{
    [choiceFor release];
    choiceFor = [item retain];
    [[self choicePage] showTitle:@"Options" subtitle:[item objectForKey:@"title"]
                         choices:[NSArray arrayWithObjects:@"Unpin", @"Reorder", nil] focus:0
                          target:self chose:@selector(optionChosen:) cancelled:@selector(choiceCancelled)];
}

- (void)optionChosen:(NSNumber *)n
{
    NSString *pid = [LMSidebar idOf:choiceFor];
    [choice setHidden:YES];
    if ([n intValue] == 0) {
        NSMutableArray *p = [NSMutableArray arrayWithArray:[self pinnedIds]];
        [p removeObject:pid];
        [self setPinned:p];
        [window makeFirstResponder:sidebar];
    } else {
        [window makeFirstResponder:sidebar];
        [sidebar startReorder];
    }
    [choiceFor release];
    choiceFor = nil;
}

/* ---- Arrange Libraries: the rail's order, from Settings (the Desktop rail has no Reorder) ---- */

- (NSString *)libraryTitleForId:(NSString *)pid
{
    NSEnumerator *le = [libraryEntries objectEnumerator];
    LMEntry *lib;
    while ((lib = [le nextObject]))
        if ([[LMSidebar idOf:[self itemForLibrary:lib]] isEqual:pid])
            return [[lib server] owned] ? [lib title] : [NSString stringWithFormat:@"%@  (%@)", [lib title], [[lib server] name]];
    return nil;
}

- (void)libArrShowList:(int)focus
{
    NSMutableArray *labels = [NSMutableArray array];
    int i;
    for (i = 0; i < (int)[arrKeys count]; i++)
        [labels addObject:[self libraryTitleForId:[arrKeys objectAtIndex:i]]];
    [labels addObject:@"Add or remove libraries (More)"];
    [labels addObject:@"Done"];
    [[self choicePage] showTitle:@"Arrange Libraries" subtitle:@"The order of the libraries down the side; choose one to move it"
                         choices:labels focus:focus target:self chose:@selector(libArrChose:) cancelled:@selector(arrangeDone)];
}

- (void)libArrStart
{
    NSEnumerator *e = [[self pinnedIds] objectEnumerator];
    NSString *pid;
    [arrKeys autorelease];
    arrKeys = [[NSMutableArray alloc] init];
    while ((pid = [e nextObject]))
        if ([self libraryTitleForId:pid])
            [arrKeys addObject:pid];
    [self libArrShowList:0];
}

- (void)libArrChose:(NSNumber *)n
{
    int i = [n intValue];
    if (i < (int)[arrKeys count]) {
        [arrSel autorelease];
        arrSel = [[arrKeys objectAtIndex:i] retain];
        [[self choicePage] showTitle:[self libraryTitleForId:arrSel] subtitle:nil
                             choices:[NSArray arrayWithObjects:@"Move Up", @"Move Down", @"Remove from the side", @"Back", nil]
                               focus:0 target:self chose:@selector(libArrShelfChose:) cancelled:@selector(libArrBack)];
    } else if (i == (int)[arrKeys count]) {
        [choice setHidden:YES];
        [self showMore];
    } else
        [self arrangeDone];
}

- (void)libArrBack { [self libArrShowList:MAX(0, (int)[arrKeys indexOfObject:arrSel])]; }

- (void)libArrShelfChose:(NSNumber *)n
{
    int at = (int)[arrKeys indexOfObject:arrSel], i = [n intValue];
    if (at == NSNotFound) {
        [self arrangeDone];
        return;
    }
    if (i == 0 && at > 0) {
        [arrKeys exchangeObjectAtIndex:at withObjectAtIndex:at - 1];
        at--;
    } else if (i == 1 && at < (int)[arrKeys count] - 1) {
        [arrKeys exchangeObjectAtIndex:at withObjectAtIndex:at + 1];
        at++;
    } else if (i == 2) {
        [arrKeys removeObjectAtIndex:at];
        [[NSUserDefaults standardUserDefaults] setObject:[NSArray arrayWithArray:arrKeys] forKey:@"LMPinned"];
        [self updateSidebar];
        [self libArrShowList:MIN(at, MAX(0, (int)[arrKeys count] - 1))];
        return;
    }
    [[NSUserDefaults standardUserDefaults] setObject:[NSArray arrayWithArray:arrKeys] forKey:@"LMPinned"];
    [self updateSidebar];
    if (i == 3)
        [self libArrShowList:at];
    else
        [self libArrChose:[NSNumber numberWithInt:at]];
}

- (void)sidebarReordered:(NSArray *)items
{
    NSMutableArray *p = [NSMutableArray array];
    NSEnumerator *e = [items objectEnumerator];
    NSDictionary *it;
    while ((it = [e nextObject]))
        if ([[it objectForKey:@"kind"] isEqual:@"library"])
            [p addObject:[LMSidebar idOf:it]];
    [[NSUserDefaults standardUserDefaults] setObject:p forKey:@"LMPinned"];
}

/* More: every library (yours and shared); choosing one offers Open and Pin/Unpin */
- (void)showMore
{
    NSMutableArray *labels = [NSMutableArray array];
    NSEnumerator *e = [libraryEntries objectEnumerator];
    LMEntry *lib;
    NSArray *pins = [self pinnedIds];
    [moreList autorelease];
    moreList = [libraryEntries retain];
    while ((lib = [e nextObject])) {
        NSString *pid = [LMSidebar idOf:[self itemForLibrary:lib]];
        [labels addObject:[NSString stringWithFormat:@"%@%@%@", [lib title],
                           [[lib server] owned] ? @"" : [NSString stringWithFormat:@"  \u00b7  %@", [[lib server] name]],
                           [pins containsObject:pid] ? @"  \u00b7  pinned" : @""]];
    }
    if (![labels count])
        [labels addObject:@"No libraries yet"];
    [[self choicePage] showTitle:@"More" subtitle:@"Every library you can open, yours and shared"
                         choices:labels focus:0 target:self chose:@selector(moreChosen:) cancelled:@selector(choiceCancelled)];
}

- (void)moreChosen:(NSNumber *)n
{
    LMEntry *lib;
    NSString *pid;
    if ([n intValue] >= (int)[moreList count])
        return;
    lib = [moreList objectAtIndex:[n intValue]];
    pid = [LMSidebar idOf:[self itemForLibrary:lib]];
    [choiceFor release];
    choiceFor = [[self itemForLibrary:lib] retain];
    [[self choicePage] showTitle:[lib title] subtitle:[[lib server] owned] ? nil : [[lib server] name]
                         choices:[NSArray arrayWithObjects:@"Open",
                                  [[self pinnedIds] containsObject:pid] ? @"Unpin from Menu" : @"Pin to Menu", nil] focus:0
                          target:self chose:@selector(libraryChoice:) cancelled:@selector(showMore)];
}

- (void)libraryChoice:(NSNumber *)n
{
    NSDictionary *item = [[choiceFor retain] autorelease];
    NSString *pid = [LMSidebar idOf:item];
    if ([n intValue] == 0) {
        [choice setHidden:YES];
        [choiceFor release];
        choiceFor = nil;
        [screens removeAllObjects];
        [self bringToFront:homeView];
        [self homeOpen:[item objectForKey:@"entry"]];
        return;
    }
    {
        NSMutableArray *p = [NSMutableArray arrayWithArray:[self pinnedIds]];
        if ([p containsObject:pid])
            [p removeObject:pid];
        else
            [p addObject:pid];
        [self setPinned:p];
    }
    [self showMore];               /* back to the list, its "pinned" marks updated */
}

/* the rail: Left at the start of a screen opens it */
- (void)edgeLeft
{
    if (!sidebar || player)
        return;
    [sidebar openPanel];
    [window makeFirstResponder:sidebar];
}

- (void)sidebarClosed
{
    [window makeFirstResponder:front];
}

- (void)sidebarChose:(NSDictionary *)item
{
    NSString *kind = [item objectForKey:@"kind"];
    if ([kind isEqual:@"home"]) {
        [screens removeAllObjects];
        [self bringToFront:homeView];
    } else if ([kind isEqual:@"library"]) {
        [screens removeAllObjects];
        [self bringToFront:homeView];
        [self homeOpen:[item objectForKey:@"entry"]];
    } else if ([kind isEqual:@"more"]) {
        [self showMore];
    } else if ([kind isEqual:@"search"]) {
        if (!searchView) {
            searchView = [[LMSkinSearchClass() alloc] initWithFrame:[[window contentView] bounds]];
            [searchView setDelegate:self];
            [searchView setLibrary:library];
            [self addScreen:searchView];
        }
        [screens removeAllObjects];
        [self bringToFront:searchView];
        [searchView takeFocus];
        if (LMSkinIsDesktop() && [sidebar respondsToSelector:@selector(beginSearch)])
            [sidebar beginSearch];                       /* the top bar's box takes the typing */
    } else if ([kind isEqual:@"watchlist"] || [kind isEqual:@"discover"] || [kind isEqual:@"live"]) {
        [self showOnline:kind];
    } else if ([kind isEqual:@"power"]) {
        [[self choicePage] showTitle:@"Power" subtitle:nil
                             choices:[NSArray arrayWithObjects:@"Quit Lumina", @"Sleep", @"Cancel", nil] focus:0
                              target:self chose:@selector(powerChosen:) cancelled:@selector(choiceCancelled)];
    } else if ([kind isEqual:@"settings"]) {
        [self showSettings:0];
    } else {
        [window makeFirstResponder:front];
        [(id)front note:[NSString stringWithFormat:@"%@ is coming in a later build", [item objectForKey:@"title"]]];
    }
}

- (void)bringToFront:(NSView *)v
{
    [screen setHidden:v != screen];
    [homeView setHidden:v != homeView];
    [gridView setHidden:v != gridView];
    [recView setHidden:v != recView];
    [detailView setHidden:v != detailView];
    [listView setHidden:v != listView];
    [searchView setHidden:v != searchView];
    [onlineView setHidden:v != onlineView];
    front = v;
    [window makeFirstResponder:v];
    if (LMSkinIsDesktop() && [sidebar respondsToSelector:@selector(endSearch)]) {
        if (v == searchView)
            [sidebar resumeSearch:[searchView queryText]];     /* back from an item: the box shows the search again */
        else
            [sidebar endSearch];
    }
    if (v == homeView)
        [sidebar setCurrent:@"home"];
    else if (v == searchView)
        [sidebar setCurrent:@"search"];
    else if (v == onlineView && onlineKind)
        [sidebar setCurrent:[@"watchlist discover live" rangeOfString:onlineKind].location != NSNotFound ? onlineKind : @"home"];
    else if (v == recView && recLibrary)
        [sidebar setCurrent:[LMSidebar idOf:[self itemForLibrary:recLibrary]]];
    else if (v == gridView && [gridView currentLibrary])
        [sidebar setCurrent:[LMSidebar idOf:[NSDictionary dictionaryWithObjectsAndKeys:@"library", @"kind",
                                             [gridView currentLibrary], @"entry", nil]]];
}

/* a screen on top of the one in front; Back goes down the stack */
- (void)goTo:(NSView *)v
{
    if (!screens)
        screens = [[NSMutableArray alloc] init];
    if (front && front != screen && front != v)
        [screens addObject:front];
    [self bringToFront:v];
}

- (void)goBack
{
    NSView *v = [screens lastObject];
    if (!v) {
        [self bringToFront:homeView];
        return;
    }
    [[v retain] autorelease];
    [screens removeLastObject];
    if (front == detailView && v != detailView)
        [detailView stopTheme];
    [self bringToFront:v];
}

/* screens go under the rail, which stays on top of all of them */
- (void)addScreen:(NSView *)v
{
    if (sidebar)
        [[window contentView] addSubview:v positioned:NSWindowBelow relativeTo:sidebar];
    else
        [[window contentView] addSubview:v];
}

- (id)makeGrid
{
    id g = [[LMSkinGridClass() alloc] initWithFrame:[[window contentView] bounds]];
    [g setDelegate:self];
    [g setLibrary:library];
    [self addScreen:g];
    return g;
}

- (void)openDetail:(LMEntry *)e
{
    if (!detailView) {
        detailView = [[LMSkinDetailClass() alloc] initWithFrame:[[window contentView] bounds]];
        [detailView setDelegate:self];
        [self addScreen:detailView];
    }
    [detailView setLibrary:library];
    [detailView showEntry:e];
    [self goTo:detailView];
}

- (void)detailBack
{
    [self goBack];
}

- (void)detailOpenList:(NSString *)title path:(NSString *)path query:(NSDictionary *)q server:(LMServer *)srv
{
    if (!listView)
        listView = [self makeGrid];
    [listView showList:title path:path query:q server:srv];
    [self goTo:listView];
}

- (void)startPlayer:(LMEntry *)e fromStart:(BOOL)fromStart queue:(NSArray *)q
{
    if (player)
        return;
    [detailView stopTheme];
    NSLog(@"Lumina: play %@ %@ (%@%@)", [e title], [e subtitle], fromStart ? @"from the start" : @"resume",
          q ? [NSString stringWithFormat:@", %lu queued", (unsigned long)[q count]] : @"");
    player = [[LMPlayer alloc] initWithEntry:e fromStart:fromStart queue:q delegate:self];
}

/* a show or season: Play Next Episode (what's on deck, else the first unwatched) */
- (void)upNextThread:(LMEntry *)x
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    LMEntry *ep = [LMPlayback upNextIn:x];
    [self performSelectorOnMainThread:@selector(gotUpNext:) withObject:ep ? (id)ep : (id)[NSNull null] waitUntilDone:NO];
    [pool release];
}

- (void)gotUpNext:(id)ep
{
    if (![ep isKindOfClass:[LMEntry class]]) {
        [(id)front note:@"Nothing to play here"];
        return;
    }
    [self startPlayer:ep fromStart:[ep progress] <= 0.01 queue:nil];
}

- (void)detailPlay:(LMEntry *)e fromStart:(BOOL)fromStart
{
    NSString *t = [[e item] typeName];
    if (player)
        return;
    if ([t isEqual:@"show"] || [t isEqual:@"season"]) {
        [NSThread detachNewThreadSelector:@selector(upNextThread:) toTarget:self withObject:e];
        return;
    }
    if (![t isEqual:@"movie"] && ![t isEqual:@"episode"] && ![t isEqual:@"clip"]) {
        [(id)front note:@"This can't be played yet"];
        return;
    }
    if ([t isEqual:@"movie"] && (fromStart || [e progress] <= 0.01) &&
        [LMPref(@"LMCinemaTrailers", @"Off") intValue] > 0) {
        [NSThread detachNewThreadSelector:@selector(cinemaThread:) toTarget:self withObject:e];
        return;                         /* trailers first (Settings > Cinema Trailers) */
    }
    [self startPlayer:e fromStart:fromStart queue:nil];
}

- (void)cinemaThread:(LMEntry *)movie
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSArray *q = [LMPlayback cinemaQueueFor:movie count:[LMPref(@"LMCinemaTrailers", @"Off") intValue]];
    [self performSelectorOnMainThread:@selector(gotCinema:) withObject:q ? q : [NSArray arrayWithObject:movie] waitUntilDone:NO];
    [pool release];
}

- (void)gotCinema:(NSArray *)q
{
    if ([q count] == 1)                 /* no trailers: just the movie */
        [self startPlayer:[q objectAtIndex:0] fromStart:YES queue:nil];
    else
        [self startPlayer:[q objectAtIndex:0] fromStart:YES queue:[q subarrayWithRange:NSMakeRange(1, [q count] - 1)]];
}

/* Shuffle Season: the season's episodes in a random order, one after another */
- (void)shuffleThread:(LMEntry *)season
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSMutableArray *eps = [NSMutableArray arrayWithArray:[LMPlayback episodesOf:season]];
    int i;
    for (i = (int)[eps count] - 1; i > 0; i--)
        [eps exchangeObjectAtIndex:i withObjectAtIndex:random() % (i + 1)];
    [self performSelectorOnMainThread:@selector(gotShuffle:) withObject:eps waitUntilDone:NO];
    [pool release];
}

- (void)gotShuffle:(NSArray *)eps
{
    if (![eps count]) {
        [(id)front note:@"Nothing to shuffle here"];
        return;
    }
    [self startPlayer:[eps objectAtIndex:0] fromStart:YES
                queue:[eps subarrayWithRange:NSMakeRange(1, [eps count] - 1)]];
}

- (void)detailShuffle:(LMEntry *)season
{
    if (player || !season)
        return;
    srandom((unsigned)time(NULL));
    [NSThread detachNewThreadSelector:@selector(shuffleThread:) toTarget:self withObject:season];
}

/* the player finished one and goes on to the next (Up Next, a shuffle) */
- (void)playerNext:(LMEntry *)e queue:(NSArray *)rest
{
    [player autorelease];
    player = nil;
    [self startPlayer:e fromStart:rest != nil || [e progress] <= 0.01 queue:rest];
}

/* ---- Audio & Subtitles from a detail page (the choice page) ---- */

- (void)tracksLoadThread:(LMEntry *)e
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSDictionary *s = LMStreamsOf(e);
    if (s)
        s = LMApplyRememberedTracks(e, s);
    [self performSelectorOnMainThread:@selector(gotTracks:) withObject:
     [NSArray arrayWithObjects:e, s ? s : [NSDictionary dictionary], nil] waitUntilDone:NO];
    [pool release];
}

- (void)gotTracks:(NSArray *)a
{
    LMEntry *e = [a objectAtIndex:0];
    NSDictionary *s = [a objectAtIndex:1], *d;
    NSMutableArray *labels = [NSMutableArray array], *rows = [NSMutableArray array];
    NSEnumerator *en;
    BOOL anySub = NO;
    int f;
    en = [[s objectForKey:@"audio"] objectEnumerator];
    while ((d = [en nextObject])) {
        [labels addObject:[NSString stringWithFormat:@"%@Audio: %@", [[d objectForKey:@"selected"] boolValue] ? @"\u2713 " : @"", [d objectForKey:@"title"]]];
        [rows addObject:[NSArray arrayWithObjects:@"audio", d, nil]];
    }
    en = [[s objectForKey:@"subs"] objectEnumerator];
    while ((d = [en nextObject]))
        anySub |= [[d objectForKey:@"selected"] boolValue];
    f = (int)[labels count];
    [labels addObject:[NSString stringWithFormat:@"%@Subtitles: Off", anySub ? @"" : @"\u2713 "]];
    [rows addObject:[NSArray arrayWithObjects:@"sub", [NSNull null], nil]];
    en = [[s objectForKey:@"subs"] objectEnumerator];
    while ((d = [en nextObject])) {
        [labels addObject:[NSString stringWithFormat:@"%@Subtitles: %@", [[d objectForKey:@"selected"] boolValue] ? @"\u2713 " : @"", [d objectForKey:@"title"]]];
        [rows addObject:[NSArray arrayWithObjects:@"sub", d, nil]];
    }
    [trackRows release];
    trackRows = [[NSArray alloc] initWithObjects:e, s, rows, nil];
    [[self choicePage] showTitle:@"Audio & Subtitles"
                        subtitle:[[[e item] typeName] isEqual:@"episode"] ? @"Remembered for every episode of this show" : [e title]
                         choices:labels focus:f target:self chose:@selector(trackChosen:) cancelled:@selector(choiceCancelled)];
}

- (void)trackPickThread:(NSArray *)a
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    LMEntry *e = [a objectAtIndex:0];
    NSString *part = [[a objectAtIndex:1] objectForKey:@"partId"], *what = [a objectAtIndex:2];
    id d = [a objectAtIndex:3];
    if ([what isEqual:@"audio"]) {
        LMSelectStreams(e, part, [d objectForKey:@"id"], nil);
        LMRememberTracks(e, d, nil);
    } else {
        LMSelectStreams(e, part, nil, d == [NSNull null] ? @"0" : [d objectForKey:@"id"]);
        LMRememberTracks(e, nil, d == [NSNull null] ? nil : d);
    }
    [self performSelectorOnMainThread:@selector(tracksLoadAgain:) withObject:e waitUntilDone:NO];
    [pool release];
}

- (void)tracksLoadAgain:(LMEntry *)e
{
    if (!choice || [choice isHidden])
        return;                         /* the page was closed meanwhile */
    [NSThread detachNewThreadSelector:@selector(tracksLoadThread:) toTarget:self withObject:e];
}

- (void)trackChosen:(NSNumber *)n
{
    NSArray *rows = [trackRows objectAtIndex:2], *r;
    if ([n intValue] >= (int)[rows count])
        return;
    r = [rows objectAtIndex:[n intValue]];
    [NSThread detachNewThreadSelector:@selector(trackPickThread:) toTarget:self withObject:
     [NSArray arrayWithObjects:[trackRows objectAtIndex:0], [trackRows objectAtIndex:1], [r objectAtIndex:0], [r objectAtIndex:1], nil]];
}

- (void)detailTracks:(LMEntry *)e
{
    [NSThread detachNewThreadSelector:@selector(tracksLoadThread:) toTarget:self withObject:e];
}

/* ---- Settings: a first page (the choice page), Select changes a value ---- */

/* Settings rows: key, label, values (cycled by Return; the first is the default).
   Quality, Subtitle Size and Frame Rate have their own rules below. */
static NSArray *settingRows(void)
{
    static NSArray *rows;
    if (!rows)
        rows = [[NSArray alloc] initWithObjects:
            [NSArray arrayWithObjects:@"LMSkipIntro", @"Skip Intro", [NSArray arrayWithObjects:@"Manual", @"Automatic", @"Off", nil], nil],
            [NSArray arrayWithObjects:@"LMSkipCredits", @"Skip Credits", [NSArray arrayWithObjects:@"Manual", @"Automatic", @"Off", nil], nil],
            [NSArray arrayWithObjects:@"LMAutoplay", @"Autoplay Next Episode", [NSArray arrayWithObjects:@"On", @"Off", nil], nil],
            [NSArray arrayWithObjects:@"LMAutoplaySeconds", @"Autoplay Countdown (seconds)", [NSArray arrayWithObjects:@"10", @"15", @"30", @"5", nil], nil],
            [NSArray arrayWithObjects:@"LMQuality", @"Quality", [NSArray array], nil],
            [NSArray arrayWithObjects:@"LMFrameRate", @"Frame Rate", [NSArray arrayWithObjects:@"30", @"Original", nil], nil],
            [NSArray arrayWithObjects:@"LMRefreshMatch", @"Match Display Refresh Rate", [NSArray arrayWithObjects:@"Off", @"On", nil], nil],
            [NSArray arrayWithObjects:@"LMVideoOutput", @"Video Output", [NSArray arrayWithObjects:@"Auto", @"Compatible", nil], nil],
            [NSArray arrayWithObjects:@"LMSubtitleSize", @"Subtitle Size", [NSArray array], nil],
            [NSArray arrayWithObjects:@"LMCinemaTrailers", @"Cinema Trailers before Movies", [NSArray arrayWithObjects:@"Off", @"1", @"2", @"3", nil], nil],
            [NSArray arrayWithObjects:@"LMThemeMusic", @"Theme Music", [NSArray arrayWithObjects:@"On", @"Off", nil], nil],
            [NSArray arrayWithObjects:@"LMPassthrough", @"Surround Passthrough (alpha)", [NSArray arrayWithObjects:@"Off", @"On", nil], nil],
            [NSArray arrayWithObjects:@"LMMouseEnabled", @"Mouse in the Player", [NSArray arrayWithObjects:@"Off", @"On", nil], nil],
            [NSArray arrayWithObjects:@"LMSkin", @"Skin", [NSArray arrayWithObjects:@"HTPC", @"Desktop", nil], nil],
            [NSArray arrayWithObjects:@"LMClock", @"Clock", [NSArray arrayWithObjects:@"On", @"Off", nil], nil],
            [NSArray arrayWithObjects:@"LMTimeFormat", @"Time Format", [NSArray arrayWithObjects:@"12", @"24", nil], nil],
            [NSArray arrayWithObjects:@"LMShowEndTime", @"Show End Time for Video Playback", [NSArray arrayWithObjects:@"Off", @"On", nil], nil],
            [NSArray arrayWithObjects:@"LMPassout", @"Passout Protection", [NSArray arrayWithObjects:@"Off", @"2", @"3", @"4", nil], nil],
            [NSArray arrayWithObjects:@"LMRewindResume", @"Rewind on Resume", [NSArray arrayWithObjects:@"0", @"5", @"10", @"30", nil], nil],
            [NSArray arrayWithObjects:@"LMSlideSeconds", @"Slideshow Speed", [NSArray arrayWithObjects:@"5", @"10", @"15", @"30", @"3", nil], nil],
            [NSArray arrayWithObjects:@"LMSlideOrder", @"Slideshow Order", [NSArray arrayWithObjects:@"In Order", @"Shuffle", nil], nil],
            [NSArray arrayWithObjects:@"LMAskUser", @"Ask Who's Watching at Start", [NSArray arrayWithObjects:@"Off", @"On", nil], nil],
            [NSArray arrayWithObjects:@"LMAudioBoost", @"Boost Surround Sound in Stereo", [NSArray arrayWithObjects:@"200", @"100", nil], nil],
            [NSArray arrayWithObjects:@"LMVolumeBoost", @"Volume Boost", [NSArray arrayWithObjects:@"18", @"22", @"14", @"10", @"0", nil], nil],
            [NSArray arrayWithObjects:@"LMScreenSaver", @"Screen Saver", [NSArray arrayWithObjects:@"5", @"10", @"20", @"30", @"0", nil], nil],
            [NSArray arrayWithObjects:@"LMVisibility", @"Visibility", [NSArray arrayWithObjects:@"Full Screen", @"Window", nil], nil],
            [NSArray arrayWithObjects:@"LMNoticeTo", @"Show Notices In", [NSArray arrayWithObjects:@"Lumina", @"Growl", @"Both", nil], nil],
            [NSArray arrayWithObjects:@"LMNotifyInvite", @"Watch Together Invitations", [NSArray arrayWithObjects:@"On", @"Off", nil], nil],
            [NSArray arrayWithObjects:@"LMNotifyUpdate", @"Updates Available", [NSArray arrayWithObjects:@"On", @"Off", nil], nil],
            [NSArray arrayWithObjects:@"LMNotifyProblem", @"Playback Problems", [NSArray arrayWithObjects:@"On", @"Off", nil], nil],
            [NSArray arrayWithObjects:@"LMUpdateChecks", @"Check for Updates Automatically", [NSArray arrayWithObjects:@"On", @"Off", nil], nil], nil];
    return rows;
}

/* booleans are stored as BOOLs (LMAutoplay, LMMouseEnabled), the rest as strings */
static NSString *settingValue(NSArray *row)
{
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSString *key = [row objectAtIndex:0];
    NSArray *vals = [row objectAtIndex:2];
    id v = [d objectForKey:key];
    if ([key isEqual:@"LMAutoplay"] || [key isEqual:@"LMMouseEnabled"])
        return v ? ([d boolForKey:key] ? @"On" : @"Off") : [vals objectAtIndex:0];
    if ([key isEqual:@"LMQuality"])
        return [d dictionaryForKey:@"LMQuality"] ? [[d dictionaryForKey:@"LMQuality"] objectForKey:@"title"]
            : [NSString stringWithFormat:@"Recommended (%@)", [LMRecommendedQuality() objectForKey:@"title"]];
    if ([key isEqual:@"LMSubtitleSize"]) {
        int sz = (int)[d integerForKey:@"LMSubtitleSize"];
        return LMSubtitleSizeName(sz > 0 ? sz : 100);
    }
    return LMPref(key, [vals objectAtIndex:0]);
}

static NSString *settingShown(NSArray *row)
{
    NSString *key = [row objectAtIndex:0], *v = settingValue(row);
    if ([key isEqual:@"LMFrameRate"])
        v = [v isEqual:@"30"] ? @"Up to 30 fps (lighter on the CPU)" : @"Original (up to 60 fps)";
    else if ([key isEqual:@"LMTimeFormat"])
        v = [v isEqual:@"24"] ? @"24 hour format" : @"12 hour format";
    else if ([key isEqual:@"LMPassout"])
        v = [v isEqual:@"Off"] ? @"Off" : [NSString stringWithFormat:@"After %@ hours", v];
    else if ([key isEqual:@"LMRewindResume"])
        v = [v isEqual:@"0"] ? @"None" : [NSString stringWithFormat:@"%@ seconds", v];
    else if ([key isEqual:@"LMScreenSaver"])
        v = [v isEqual:@"0"] ? @"Off" : [NSString stringWithFormat:@"After %@ minutes", v];
    else if ([key isEqual:@"LMAudioBoost"])
        v = [v isEqual:@"100"] ? @"Off" : @"On";
    else if ([key isEqual:@"LMVolumeBoost"])
        v = [v intValue] <= 0 ? @"Off" : [NSString stringWithFormat:@"+%@ dB", v];
    else if ([key isEqual:@"LMSlideSeconds"])
        v = [NSString stringWithFormat:@"%@ seconds a photo", v];
    else if ([key isEqual:@"LMPassthrough"] && [v isEqual:@"On"])
        v = @"On: AC3 to a receiver, volume at full";
    return [NSString stringWithFormat:@"%@: %@", [row objectAtIndex:1], v];
}

- (NSArray *)settingsLabels
{
    NSMutableArray *out = [NSMutableArray array];
    NSEnumerator *e = [settingRows() objectEnumerator];
    NSArray *row;
    while ((row = [e nextObject]))
        [out addObject:settingShown(row)];
    return out;
}

- (void)showSettings:(int)focus
{
    if (!settingsView) {
        settingsView = [[LMSkinSettingsClass() alloc] initWithFrame:[[window contentView] bounds]];
        [settingsView setDelegate:self];
        [[window contentView] addSubview:settingsView positioned:NSWindowAbove relativeTo:nil];
    }
    [settingsView showFocusing:focus];
}

/* one Settings row for a key of the table (its label without the value; the value apart) */
- (NSDictionary *)settingRow:(NSString *)key note:(NSString *)note
{
    NSEnumerator *e = [settingRows() objectEnumerator];
    NSArray *row;
    while ((row = [e nextObject]))
        if ([[row objectAtIndex:0] isEqual:key]) {
            NSString *shown = settingShown(row);
            NSRange r = [shown rangeOfString:@": "];
            NSMutableDictionary *d = [NSMutableDictionary dictionaryWithObjectsAndKeys:[row objectAtIndex:1], @"title",
                                      r.location != NSNotFound ? [shown substringFromIndex:NSMaxRange(r)] : @"", @"value", nil];
            if ([[row objectAtIndex:2] count] || [key isEqual:@"LMQuality"] || [key isEqual:@"LMSubtitleSize"])
                [d setObject:key forKey:@"key"];
            if (note)
                [d setObject:note forKey:@"note"];
            return d;
        }
    return [NSDictionary dictionaryWithObjectsAndKeys:key, @"title", nil];
}

static NSDictionary *infoRow(NSString *title, NSString *value)
{
    return [NSDictionary dictionaryWithObjectsAndKeys:title, @"title", value ? value : @"", @"value", nil];
}

static NSDictionary *category(NSString *title, NSArray *rows)
{
    return [NSDictionary dictionaryWithObjectsAndKeys:title, @"title", rows, @"rows", nil];
}

/* Settings as Plex HTPC groups them (Lumina's own settings in each) */
- (NSArray *)settingsModel
{
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    char model[64] = "PowerPC";
    size_t len = sizeof model;
    NSString *ver = [[[NSBundle mainBundle] infoDictionary] objectForKey:@"CFBundleShortVersionString"];
    NSString *build = [[[NSBundle mainBundle] infoDictionary] objectForKey:@"CFBundleVersion"];
    sysctlbyname("hw.model", model, &len, NULL, 0);
    return [NSArray arrayWithObjects:
        category(@"Account", [NSArray arrayWithObjects:
            infoRow(@"Watching As", [d stringForKey:@"LMAccountName"]),
            [NSDictionary dictionaryWithObjectsAndKeys:@"Switch User", @"title", @"switchuser", @"action",
             @"Plex Home: choose who's watching (their Home, On Deck and watched marks).", @"note", nil],
            [self settingRow:@"LMAskUser" note:@"Show \u201cWho's watching?\u201d each time Lumina starts."],
            infoRow(@"Server", [session serverName]),
            [NSDictionary dictionaryWithObjectsAndKeys:@"Sign Out", @"title", @"signout", @"action",
             @"Forget this Mac's sign-in; Lumina asks for a new code at once.", @"note", nil], nil]),
        category(@"Experience", [NSArray arrayWithObjects:
            [self settingRow:@"LMClock" note:nil], [self settingRow:@"LMTimeFormat" note:nil],
            [self settingRow:@"LMThemeMusic" note:nil],
            [self settingRow:@"LMShowEndTime" note:@"The time a show or movie will end, beside its length on the player bar."],
            [self settingRow:@"LMScreenSaver" note:@"The art of what's on Home, after this long without a key press (never during a video)."],
            [self settingRow:@"LMVisibility" note:@"Full screen, or a window on the desktop. Lumina restarts to change it."], nil]),
        category(@"Player Experience", [NSArray arrayWithObjects:
            [self settingRow:@"LMAutoplay" note:nil], [self settingRow:@"LMAutoplaySeconds" note:nil],
            [self settingRow:@"LMCinemaTrailers" note:@"Your server's own cinema trailers, played before a movie that starts from the beginning."],
            [self settingRow:@"LMPassout" note:@"Stop playing the next episode on its own after this long without a key press."],
            [self settingRow:@"LMRewindResume" note:@"Go back a little when resuming, to pick up the thread."],
            [self settingRow:@"LMSkipIntro" note:nil], [self settingRow:@"LMSkipCredits" note:nil], nil]),
        category(@"Appearance", [NSArray arrayWithObjects:
            infoRow(@"Theme", @"Dark"),
            [NSDictionary dictionaryWithObjectsAndKeys:@"Arrange Home", @"title", @"arrangehome", @"action",
             @"Move Home's shelves up or down, or hide the ones you don't want.", @"note", nil],
            [NSDictionary dictionaryWithObjectsAndKeys:@"Arrange Libraries", @"title", @"arrangelibs", @"action",
             @"Change the order of the libraries down the side, or take one off.", @"note", nil],
            [self settingRow:@"LMSkin" note:@"HTPC: for a TV, with a remote or keyboard. Desktop: for a Mac with a mouse, laid out like Plex Web. Lumina restarts to change it."], nil]),
        category(@"Audio", [NSArray arrayWithObjects:
            [self settingRow:@"LMVolumeBoost" note:@"Films and TV are mixed much quieter than music. This raises them to about the level of music; a limiter keeps loud moments from distorting. Lower it if it is too much."],
            [self settingRow:@"LMAudioBoost" note:@"5.1 shows mixed down to stereo by your server come out much quieter than stereo ones; this evens them out."],
            [self settingRow:@"LMPassthrough" note:@"Alpha: AC3 5.1 to a receiver on the optical out. Set the Mac's volume to full and the output to 48 kHz."], nil]),
        category(@"Video", [NSArray arrayWithObjects:
            [self settingRow:@"LMQuality" note:@"Recommended is what this Mac plays smoothly."],
            [self settingRow:@"LMFrameRate" note:@"60 fps shows (sports, some TV) as 30 fps: half the work for the CPU."],
            [self settingRow:@"LMRefreshMatch" note:@"Switch the display to a refresh rate that suits the video (TVs and CRTs with more modes)."],
            [self settingRow:@"LMVideoOutput" note:@"Auto lets the graphics chip do the colour conversion where it can. Compatible converts every picture to RGB on the processor instead: try it if the picture looks wrong (green, garbled) on an older graphics chip. Takes effect on the next video."], nil]),
        category(@"Photos", [NSArray arrayWithObjects:
            [self settingRow:@"LMSlideSeconds" note:@"How long each photo shows in a slideshow (Return starts one in the photo viewer)."],
            [self settingRow:@"LMSlideOrder" note:nil], nil]),
        category(@"Subtitles", [NSArray arrayWithObjects:
            [self settingRow:@"LMSubtitleSize" note:@"Subtitles are drawn into the picture by your server."], nil]),
        category(@"Advanced", [NSArray arrayWithObjects:
            [self settingRow:@"LMMouseEnabled" note:@"Move the mouse to show the bar; click the scrubber to go there."],
            [NSDictionary dictionaryWithObjectsAndKeys:@"Graphics Test", @"title", @"graphicstest", @"action",
             @"Moves around Home for about ten seconds and measures how smoothly this Mac's graphics chip draws it. The numbers are shown and written to the log.", @"note", nil], nil]),
        category(@"Notifications", [NSArray arrayWithObjects:
            [self settingRow:@"LMNoticeTo" note:@"Lumina shows a banner (or a line during a video); Growl sends it to Growl or Poke if it is running (otherwise Lumina shows it)."],
            [self settingRow:@"LMNotifyInvite" note:@"A friend invites you to Watch Together."],
            [self settingRow:@"LMNotifyUpdate" note:@"A new version of Lumina is available."],
            [self settingRow:@"LMNotifyProblem" note:@"A video can't play."], nil]),
        category(@"Updates", [NSArray arrayWithObjects:
            infoRow(@"Lumina", updateVersion ? [NSString stringWithFormat:@"Version %@ is available", updateVersion] : @"Up to date as far as Lumina knows"),
            updateVersion ? [NSDictionary dictionaryWithObjectsAndKeys:@"Install Update", @"title", @"checkupdates", @"action",
                             @"Lumina steps out of full screen for the installer, then starts again.", @"note", nil]
                          : [NSDictionary dictionaryWithObjectsAndKeys:@"Check for Updates", @"title", @"checkupdates", @"action",
                             @"Asks GitHub whether there is a newer Lumina.", @"note", nil],
            [self settingRow:@"LMUpdateChecks" note:@"Look for updates in the background (about every six hours)."], nil]),
        category(@"About", [NSArray arrayWithObjects:
            infoRow(@"App Name", @"Lumina"),
            infoRow(@"Version", [NSString stringWithFormat:@"%@ (%@)", ver ? ver : @"", build ? build : @""]),
            infoRow(@"Platform", [NSString stringWithFormat:@"Mac OS X %@, %s",
                                  [[NSDictionary dictionaryWithContentsOfFile:@"/System/Library/CoreServices/SystemVersion.plist"] objectForKey:@"ProductVersion"], model]),
            infoRow(@"Graphics", LMGPUSummary()),
            infoRow(@"Server Version", [[session client] serverVersion]), nil]),
        nil];
}

- (void)settingsChose:(NSDictionary *)row
{
    NSString *key = [row objectForKey:@"key"];
    int i;
    if ([[row objectForKey:@"action"] isEqual:@"switchuser"]) {
        [settingsView setHidden:YES];
        [self showUserPicker];
        return;
    }
    if ([[row objectForKey:@"action"] isEqual:@"arrangehome"]) {
        [settingsView setHidden:YES];
        [self arrangeStart];
        return;
    }
    if ([[row objectForKey:@"action"] isEqual:@"arrangelibs"]) {
        [settingsView setHidden:YES];
        [self libArrStart];
        return;
    }
    if ([[row objectForKey:@"action"] isEqual:@"graphicstest"]) {
        [self benchStart];
        return;
    }
    if ([[row objectForKey:@"action"] isEqual:@"checkupdates"]) {
        [self checkForUpdatesWithUI];
        return;
    }
    if ([[row objectForKey:@"action"] isEqual:@"signout"]) {
        [settingsView setHidden:YES];
        NSLog(@"Lumina: signing out");
        [session signOut];
        [session connect];               /* no token: the sign-in code page */
        return;
    }
    for (i = 0; key && i < (int)[settingRows() count]; i++)
        if ([[[settingRows() objectAtIndex:i] objectAtIndex:0] isEqual:key])
            [self settingChosen:[NSNumber numberWithInt:i]];
    if ([key isEqual:@"LMVisibility"] || [key isEqual:@"LMSkin"])
        [self performSelector:@selector(relaunch) withObject:nil afterDelay:0.4];
}

- (void)settingsClosed
{
    [window makeFirstResponder:[sidebar isOpen] ? (NSView *)sidebar : front];
}

- (void)settingChosen:(NSNumber *)n
{
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSArray *row;
    NSString *key;
    if ([n intValue] >= (int)[settingRows() count])
        return;
    row = [settingRows() objectAtIndex:[n intValue]];
    key = [row objectAtIndex:0];
    if ([key isEqual:@"LMQuality"]) {           /* Recommended, then each quality, then Recommended */
        NSArray *qs = LMQualityChoices();
        NSDictionary *cur = [d dictionaryForKey:@"LMQuality"];
        int at = -1, j;
        for (j = 0; cur && j < (int)[qs count]; j++)
            if ([[[qs objectAtIndex:j] objectForKey:@"title"] isEqual:[cur objectForKey:@"title"]])
                at = j;
        LMSetChosenQuality(at + 1 < (int)[qs count] ? [qs objectAtIndex:at + 1] : nil);
    } else if ([key isEqual:@"LMSubtitleSize"]) {
        int sizes[] = { 100, 125, 150, 200, 75 }, cur = (int)[d integerForKey:@"LMSubtitleSize"], j, next = 125;
        for (j = 0; j < 5; j++)
            if (sizes[j] == (cur > 0 ? cur : 100))
                next = sizes[(j + 1) % 5];
        [d setInteger:next forKey:@"LMSubtitleSize"];
    } else if ([[row objectAtIndex:2] count]) {
        NSArray *vals = [row objectAtIndex:2];
        NSUInteger at = [vals indexOfObject:settingValue(row)];
        NSString *next = [vals objectAtIndex:at == NSNotFound ? 0 : (at + 1) % [vals count]];
        if ([key isEqual:@"LMAutoplay"] || [key isEqual:@"LMMouseEnabled"])
            [d setBool:[next isEqual:@"On"] forKey:key];
        else
            [d setObject:next forKey:key];
    }
    if (choice && ![choice isHidden])
        [choice setChoices:[self settingsLabels]];
}

- (void)playerDone:(LMEntry *)e
{
    [player autorelease];
    player = nil;
    if (hostedRoom) {                             /* our Watch Together room ends with us */
        [NSThread detachNewThreadSelector:@selector(closeRoomThread:) toTarget:self withObject:[hostedRoom autorelease]];
        hostedRoom = nil;
    }
    if (pendingHome) {
        [homeView performSelector:@selector(setRows:) withObject:[pendingHome autorelease] afterDelay:0.5];
        pendingHome = nil;
    }
    [window makeKeyAndOrderFront:nil];
    [window makeFirstResponder:front];
    /* what you watched changes Up Next: Continue Watching and On Deck (user, 2026-12-18), and
       the page's resume point or next episode. Wait a moment so the server has taken the
       player's last timeline report (stopped, or watched) before asking again. Home skips
       rows that came back unchanged. */
    if (front == detailView)
        [detailView performSelector:@selector(reload) withObject:nil afterDelay:2.0];
    [self performSelector:@selector(refreshHomeAfterPlay) withObject:nil afterDelay:2.0];
}

- (void)refreshHomeAfterPlay
{
    if (player || !library)                       /* another video started meanwhile */
        return;
    NSLog(@"Lumina: refreshing Home after playback");
    [library loadHomeFor:self selector:@selector(gotHome:)];
}

/* ---- Plex online: Watchlist and Discover (slice 8) ---- */

- (void)showOnline:(NSString *)which
{
    if (!onlineView) {
        onlineView = [[LMSkinHomeClass() alloc] initWithFrame:[[window contentView] bounds]];
        [onlineView setDelegate:self];
        [self addScreen:onlineView];
    }
    [onlineKind autorelease];
    onlineKind = [which copy];
    if ([which isEqual:@"live"])
        [onlineView setTabs:[NSArray arrayWithObjects:@"What's On Now", @"All Channels", nil] active:0];
    else
        [onlineView setTabs:[NSArray arrayWithObject:[which isEqual:@"watchlist"] ? @"Watchlist" : @"Discover"] active:0];
    [onlineView setRows:[NSArray array]];
    [onlineView note:[which isEqual:@"watchlist"] ? @"Loading your Watchlist\u2026"
                     : ([which isEqual:@"live"] ? @"Loading Live TV\u2026" : @"Loading Discover\u2026")];
    [screens removeAllObjects];
    [self bringToFront:onlineView];
    if ([which isEqual:@"live"])
        [library loadLiveFor:self selector:@selector(gotOnline:)];
    else if ([which isEqual:@"watchlist"])
        [library loadWatchlistFor:self selector:@selector(gotOnline:)];
    else
        [library loadDiscoverFor:self selector:@selector(gotOnline:)];
}

- (void)gotOnline:(NSDictionary *)r
{
    if (![[r objectForKey:@"which"] isEqual:onlineKind])
        return;
    if ([r objectForKey:@"channels"]) {
        [liveChannels autorelease];
        liveChannels = [[r objectForKey:@"channels"] retain];
    }
    [onlineView setRows:[r objectForKey:@"rows"]];
    if (![[r objectForKey:@"rows"] count])
        [onlineView note:[onlineKind isEqual:@"watchlist"] ? @"Your Watchlist is empty (add from a show or movie page)"
                         : ([onlineKind isEqual:@"profile"] ? @"No recent activity of yours on plex.tv"
                         : ([onlineKind isEqual:@"friends"] ? @"No recent activity from your friends" : @"plex.tv didn't answer"))];
    else if ([onlineKind isEqual:@"friends"] && [[r objectForKey:@"friends"] count])
        [onlineView note:[NSString stringWithFormat:@"%lu friends; a row for each with recent activity", (unsigned long)[[r objectForKey:@"friends"] count]]];
}

/* ---- Home's social tabs: Trending, Activity, Find Friends, Profile ---- */

- (void)showSocial:(NSString *)tab
{
    NSArray *tabs = [NSArray arrayWithObjects:@"home", @"trending", @"activity", @"friends", @"profile", nil];
    if (!onlineView) {
        onlineView = [[LMSkinHomeClass() alloc] initWithFrame:[[window contentView] bounds]];
        [onlineView setDelegate:self];
        [self addScreen:onlineView];
    }
    [onlineKind autorelease];
    onlineKind = [tab copy];
    [onlineView setTabs:[NSArray arrayWithObjects:@"Home", @"Trending", @"Activity", @"Find Friends", @"Profile", @"Watch Together", nil]
                 active:(int)[tabs indexOfObject:tab]];
    [onlineView setRows:[NSArray array]];
    [onlineView note:@"Loading\u2026"];
    [screens removeAllObjects];
    [self bringToFront:onlineView];
    [sidebar setCurrent:@"home"];
    [library loadSocial:tab for:self selector:@selector(gotOnline:)];
}

/* ---- Live TV: play a channel ---- */

- (void)liveThread:(NSArray *)a
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSDictionary *h = [library plexTVHeaders];
    [self performSelectorOnMainThread:@selector(playLive:) withObject:
     [NSArray arrayWithObjects:[a objectAtIndex:0], [a objectAtIndex:1], [a objectAtIndex:2], h ? (id)h : (id)[NSNull null], nil]
                        waitUntilDone:NO];
    [pool release];
}

/* title, part key, program (or ""), headers */
- (void)playLive:(NSArray *)a
{
    NSDictionary *h = [a objectAtIndex:3];
    NSMutableDictionary *d;
    if (![h isKindOfClass:[NSDictionary class]]) {
        [(id)front note:@"Lumina isn't signed in to plex.tv"];
        return;
    }
    d = [NSMutableDictionary dictionaryWithObjectsAndKeys:[a objectAtIndex:0], @"title", @"clip", @"type",
         [@"https://epg.provider.plex.tv" stringByAppendingString:[a objectAtIndex:1]], @"luminaLiveURL", h, @"luminaLiveHeaders",
         @"live", @"ratingKey", nil];
    if ([[a objectAtIndex:2] length])
        [d setObject:[a objectAtIndex:2] forKey:@"luminaProgram"];
    [self startPlayer:[LMEntry entryWithItem:[PKItem itemWithDictionary:d] server:[library homeServer] library:NO] fromStart:YES queue:nil];
}

- (void)liveChannelChosen:(NSNumber *)n
{
    NSDictionary *c;
    [choice setHidden:YES];
    [self choiceCancelled];
    if ([n intValue] >= (int)[liveChannels count])
        return;
    c = [liveChannels objectAtIndex:[n intValue]];
    [NSThread detachNewThreadSelector:@selector(liveThread:) toTarget:self
                           withObject:[NSArray arrayWithObjects:[c objectForKey:@"title"], [c objectForKey:@"key"], @"", nil]];
}

- (void)showChannelList
{
    NSMutableArray *names = [NSMutableArray array];
    NSEnumerator *e = [liveChannels objectEnumerator];
    NSDictionary *c;
    while ((c = [e nextObject]))
        [names addObject:[c objectForKey:@"title"]];
    if (![names count]) {
        [(id)front note:@"The channels are still loading"];
        return;
    }
    [[self choicePage] showTitle:@"All Channels" subtitle:[NSString stringWithFormat:@"%lu free channels from Plex  \u00b7  Left/Right: a page at a time",
                                                            (unsigned long)[names count]]
                         choices:names focus:0 target:self chose:@selector(liveChannelChosen:) cancelled:@selector(choiceCancelled)];
}

/* a plex.tv item: open it if one of your servers has it */
- (void)providerOpenThread:(LMEntry *)e
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    LMEntry *on = [library localFor:[[e item] string:@"guid"]];
    [self performSelectorOnMainThread:@selector(providerOpened:) withObject:
     [NSArray arrayWithObjects:e, on ? (id)on : (id)[NSNull null], nil] waitUntilDone:NO];
    [pool release];
}

- (void)providerOpened:(NSArray *)a
{
    id on = [a objectAtIndex:1];
    NSLog(@"Lumina: %@ %@", [[a objectAtIndex:0] title], [on isKindOfClass:[LMEntry class]] ? @"is on a server" : @"isn't on your servers");
    if ([on isKindOfClass:[LMEntry class]])
        [self openDetail:on];
    else
        [(id)front note:[NSString stringWithFormat:@"%@ isn't on your servers", [[a objectAtIndex:0] title]]];
}

/* the Watchlist button: on if it's off, off if it's on */
- (void)watchlistThread:(LMEntry *)e
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    PKItem *it = [e item];
    NSString *guid = [[it typeName] isEqual:@"episode"] ? [it string:@"grandparentGuid"]
                   : ([[it typeName] isEqual:@"season"] ? [it string:@"parentGuid"] : [it string:@"guid"]);
    int on = [library onWatchlist:guid];
    NSString *msg;
    if (on < 0)
        msg = @"plex.tv doesn't know this one (only items matched by Plex's own agent can go on the Watchlist)";
    else if ([library setWatchlist:guid on:!on])
        msg = on ? @"Taken off your Watchlist" : @"Added to your Watchlist";
    else
        msg = @"plex.tv didn't change the Watchlist";
    [self performSelectorOnMainThread:@selector(watchlistDone:) withObject:msg waitUntilDone:NO];
    [pool release];
}

- (void)watchlistDone:(NSString *)msg
{
    watchlistBusy = NO;
    [(id)front note:msg];
}

- (void)detailWatchlist:(LMEntry *)e
{
    if (watchlistBusy) {               /* one at a time: two quick presses both read "on" and both
                                          removed it (seen in a test, 2026-12-15) */
        [(id)front note:@"Updating the Watchlist\u2026"];
        return;
    }
    watchlistBusy = YES;
    [(id)front note:@"Updating the Watchlist\u2026"];
    [NSThread detachNewThreadSelector:@selector(watchlistThread:) toTarget:self withObject:e];
}

/* ---- Share (a QR code + link, Send to Friends, Post to Activity) and Report Issue (to the
   server's owner). Nothing here deletes anything: the user wants no Delete in Lumina. ---- */

- (id)entryPage
{
    if (!entry) {
        entry = [[LMSkinEntryClass() alloc] initWithFrame:[[window contentView] bounds]];
        [[window contentView] addSubview:entry positioned:NSWindowAbove relativeTo:nil];
    }
    [entry removeFromSuperview];                /* above the choice page whenever it opens */
    [[window contentView] addSubview:entry positioned:NSWindowAbove relativeTo:nil];
    return entry;
}

- (void)shareDone
{
    [choice setHidden:YES];
    [entry setHidden:YES];
    [shareItem release];
    shareItem = nil;
    [shareLink release];
    shareLink = nil;
    [shareFriends release];
    shareFriends = nil;
    [sharePicked release];
    sharePicked = nil;
    [entryMode release];
    entryMode = nil;
    [reportTo release];
    reportTo = nil;
    [self choiceCancelled];
}

- (NSArray *)shareChoices
{
    return [NSArray arrayWithObjects:@"Send to Friends", @"Post to Activity", @"Close", nil];
}

- (void)detailShare:(LMEntry *)e
{
    BOOL linked = [library plexIDOf:e] != nil;
    [shareItem release];
    shareItem = [e retain];
    [shareLink release];
    shareLink = nil;
    [[self choicePage] showTitle:[NSString stringWithFormat:@"Share %@", [e title]]
                        subtitle:linked ? @"Getting a link\u2026" : @"Plex has no page for this item, so it can't be shared"
                         choices:linked ? [self shareChoices] : [NSArray arrayWithObject:@"Close"]
                           focus:0 target:self chose:@selector(shareChosen:) cancelled:@selector(shareDone)];
    if (linked)
        [NSThread detachNewThreadSelector:@selector(shareLinkThread:) toTarget:self withObject:e];
}

- (void)shareLinkThread:(LMEntry *)e
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSString *link = [library shareLinkFor:e];
    [self performSelectorOnMainThread:@selector(gotShareLink:)
                           withObject:[NSArray arrayWithObjects:e, link ? link : (id)[NSNull null],
                                       [library lastError] ? [library lastError] : @"", nil]
                        waitUntilDone:NO];
    [pool release];
}

- (void)gotShareLink:(NSArray *)a
{
    NSString *link = [a objectAtIndex:1] != [NSNull null] ? [a objectAtIndex:1] : nil;
    CGImageRef qr;
    if ([a objectAtIndex:0] != shareItem || [choice isHidden])
        return;                                   /* closed, or another item since */
    if (!link) {
        [[self choicePage] showTitle:[NSString stringWithFormat:@"Share %@", [shareItem title]]
                            subtitle:[NSString stringWithFormat:@"No link: %@", [a objectAtIndex:2]]
                             choices:[self shareChoices] focus:0 target:self
                               chose:@selector(shareChosen:) cancelled:@selector(shareDone)];
        return;
    }
    shareLink = [link retain];
    [[self choicePage] showTitle:[NSString stringWithFormat:@"Share %@", [shareItem title]]
                        subtitle:@"Scan the code with your phone, or send it to friends"
                         choices:[self shareChoices] focus:0 target:self
                           chose:@selector(shareChosen:) cancelled:@selector(shareDone)];
    qr = LMQRImage(link);
    [choice setPicture:qr caption:[link hasPrefix:@"https://"] ? [link substringFromIndex:8] : link];
    if (qr)
        CGImageRelease(qr);
    NSLog(@"Lumina: share link ready");
}

- (void)shareChosen:(NSNumber *)n
{
    NSString *what = [[choice choices] objectAtIndex:[n intValue]];
    if ([what isEqual:@"Close"]) {
        [self shareDone];
    } else if ([what isEqual:@"Send to Friends"]) {
        [[self choicePage] showTitle:@"Send to Friends" subtitle:@"Finding your friends\u2026"
                             choices:[NSArray array] focus:0 target:self
                               chose:@selector(friendChosen:) cancelled:@selector(shareDone)];
        [NSThread detachNewThreadSelector:@selector(friendsThread) toTarget:self withObject:nil];
    } else if ([what isEqual:@"Post to Activity"]) {
        [entryMode release];
        entryMode = @"post";
        [[self entryPage] showTitle:[NSString stringWithFormat:@"Post %@", [shareItem title]]
                           subtitle:@"On your Plex activity, for your friends to see. A message is optional."
                               text:@"" send:@"Post" allowEmpty:YES target:self
                               sent:@selector(entrySent:) cancelled:@selector(entryCancelled)];
    }
}

- (void)friendsThread
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSArray *f = [library friends];
    [self performSelectorOnMainThread:@selector(gotFriends:) withObject:f waitUntilDone:NO];
    [pool release];
}

- (NSArray *)friendChoices
{
    BOOL wt = [entryMode isEqual:@"together"];
    NSMutableArray *c = [NSMutableArray arrayWithObject:[sharePicked count]
                         ? [NSString stringWithFormat:wt ? @"Start Watch Together (%d invited)" : @"Next: Write a Message (%d chosen)", (int)[sharePicked count]]
                         : (wt ? @"Choose who to invite below" : @"Choose friends below")];
    NSEnumerator *en = [shareFriends objectEnumerator];
    NSDictionary *f;
    while ((f = [en nextObject]))
        [c addObject:[NSString stringWithFormat:@"%@ %@", [sharePicked containsObject:[f objectForKey:@"id"]] ? @"\u2713" : @"   ",
                      [f objectForKey:@"title"]]];
    return c;
}

- (void)gotFriends:(NSArray *)f
{
    if (!shareItem || [choice isHidden])
        return;
    [shareFriends release];
    shareFriends = [f retain];
    [sharePicked release];
    sharePicked = [[NSMutableSet alloc] init];
    BOOL wt = [entryMode isEqual:@"together"];
    [[self choicePage] showTitle:wt ? [NSString stringWithFormat:@"Watch Together: %@", [shareItem title]] : @"Send to Friends"
                        subtitle:![f count] ? @"No Plex friends found"
                                 : (wt ? @"Return ticks who to invite (they need access to this server); then Start"
                                       : @"Return ticks a friend; then choose Next")
                         choices:[self friendChoices] focus:[f count] ? 1 : 0 target:self
                           chose:@selector(friendChosen:) cancelled:@selector(shareDone)];
}

- (void)friendChosen:(NSNumber *)n
{
    int i = [n intValue];
    if (i == 0) {
        if (![sharePicked count])
            return;
        if ([entryMode isEqual:@"together"]) {
            [self createTogether];
            return;
        }
        [entryMode release];
        entryMode = @"friends";
        [[self entryPage] showTitle:[NSString stringWithFormat:@"Send %@", [shareItem title]]
                           subtitle:[NSString stringWithFormat:@"To %d friend%@. A message is optional.",
                                     (int)[sharePicked count], [sharePicked count] == 1 ? @"" : @"s"]
                               text:@"" send:@"Send" allowEmpty:YES target:self
                               sent:@selector(entrySent:) cancelled:@selector(entryCancelled)];
        return;
    }
    if (i - 1 < (int)[shareFriends count]) {
        NSString *fid = [[shareFriends objectAtIndex:i - 1] objectForKey:@"id"];
        if ([sharePicked containsObject:fid])
            [sharePicked removeObject:fid];
        else
            [sharePicked addObject:fid];
        [choice setChoices:[self friendChoices]];
    }
}

/* ---- Watch Together: invite friends to a movie or an episode, or join a room you're
   invited to (Home > Watch Together). Rooms live on together.plex.tv; the playing is in
   step through LMTogether. A room we made closes when we stop. ---- */

- (void)detailTogether:(LMEntry *)e
{
    NSString *t = [[e item] typeName];
    if (!([t isEqual:@"movie"] || [t isEqual:@"episode"])) {
        [(id)front note:@"Pick an episode to watch together"];
        return;
    }
    if (player || togetherJoin)
        return;
    [shareItem release];
    shareItem = [e retain];
    [entryMode release];
    entryMode = @"together";
    [[self choicePage] showTitle:[NSString stringWithFormat:@"Watch Together: %@", [e title]] subtitle:@"Finding your friends\u2026"
                         choices:[NSArray array] focus:0 target:self
                           chose:@selector(friendChosen:) cancelled:@selector(shareDone)];
    [NSThread detachNewThreadSelector:@selector(friendsThread) toTarget:self withObject:nil];
}

- (void)createTogether
{
    NSMutableArray *ids = [NSMutableArray array];
    NSEnumerator *en = [shareFriends objectEnumerator];
    NSDictionary *f;
    while ((f = [en nextObject]))
        if ([sharePicked containsObject:[f objectForKey:@"id"]] && [f objectForKey:@"accountID"])
            [ids addObject:[f objectForKey:@"accountID"]];
    [choice showTitle:[NSString stringWithFormat:@"Watch Together: %@", [shareItem title]] subtitle:@"Making the room and sending the invitations\u2026"
              choices:[NSArray array] focus:0 target:self chose:@selector(friendChosen:) cancelled:@selector(shareDone)];
    [NSThread detachNewThreadSelector:@selector(createTogetherThread:) toTarget:self
                           withObject:[NSArray arrayWithObjects:shareItem, ids, nil]];
}

- (NSString *)deviceHeader:(NSString *)h
{
    id v = [[[session client] headers] objectForKey:h];
    return [v isKindOfClass:[NSString class]] ? v : nil;
}

- (void)createTogetherThread:(NSArray *)a
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSString *me = [library myAccountID];
    NSDictionary *room = me ? [library createTogetherRoom:[a objectAtIndex:0] users:[a objectAtIndex:1]] : nil;
    NSLog(@"Lumina: Watch Together room %@ for %lu friend(s)%@", room ? [room objectForKey:@"id"] : @"not made",
          (unsigned long)[[a objectAtIndex:1] count], room ? @"" : [NSString stringWithFormat:@": %@", [library lastError]]);
    [self performSelectorOnMainThread:@selector(togetherCreated:) withObject:
     [NSArray arrayWithObjects:[a objectAtIndex:0], room ? (id)room : (id)[NSNull null], me ? me : @"",
      [library lastError] ? [library lastError] : @"Plex didn't make the room", nil] waitUntilDone:NO];
    [pool release];
}

- (void)togetherCreated:(NSArray *)a
{
    LMEntry *e = [a objectAtIndex:0];
    NSDictionary *room = [a objectAtIndex:1] != [NSNull null] ? [a objectAtIndex:1] : nil;
    LMTogether *t;
    if (e != shareItem || [choice isHidden]) {          /* closed meanwhile: don't leave a room open */
        if (room)
            [NSThread detachNewThreadSelector:@selector(closeRoomThread:) toTarget:self withObject:[room objectForKey:@"id"]];
        return;
    }
    if (!room) {
        [choice showTitle:[NSString stringWithFormat:@"Watch Together: %@", [e title]]
                 subtitle:[NSString stringWithFormat:@"Didn't go: %@", [a objectAtIndex:3]]
                  choices:[self friendChoices] focus:0 target:self chose:@selector(friendChosen:) cancelled:@selector(shareDone)];
        return;
    }
    [e retain];
    [self shareDone];
    t = [[[LMTogether alloc] initWithRoom:room accountID:[a objectAtIndex:2] deviceID:[self deviceHeader:@"X-Plex-Client-Identifier"]
                               deviceName:[self deviceHeader:@"X-Plex-Device-Name"] delegate:nil] autorelease];
    if (!t) {
        [(id)front note:@"Plex's room had no sync server"];
        [e release];
        return;
    }
    [hostedRoom release];
    hostedRoom = [[room objectForKey:@"id"] copy];
    [self startPlayer:e fromStart:[e progress] <= 0.01 queue:nil];
    [player setTogether:t host:YES roomPaused:NO];
    [e release];
}

- (void)closeRoomThread:(NSString *)rid
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSLog(@"Lumina: Watch Together room %@ %@", rid, [library deleteTogetherRoom:rid] ? @"closed" : @"not closed");
    [pool release];
}

/* Home > Watch Together: the rooms you're invited to (and your own) */
- (void)showTogetherRooms
{
    [[self choicePage] showTitle:@"Watch Together" subtitle:@"Looking for invitations\u2026" choices:[NSArray array] focus:0
                          target:self chose:@selector(togetherRoomChosen:) cancelled:@selector(togetherPageClosed)];
    [NSThread detachNewThreadSelector:@selector(roomsThread) toTarget:self withObject:nil];
}

- (void)togetherPageClosed
{
    [togetherList release];
    togetherList = nil;
    [choice setHidden:YES];
    [self choiceCancelled];
}

- (void)roomsThread
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSArray *rooms = [library togetherRooms];
    NSString *me = [library myAccountID];
    [self performSelectorOnMainThread:@selector(gotRooms:) withObject:
     [NSArray arrayWithObjects:rooms ? (id)rooms : (id)[NSNull null], me ? me : @"",
      [library lastError] ? [library lastError] : @"", nil] waitUntilDone:NO];
    [pool release];
}

- (void)gotRooms:(NSArray *)a
{
    NSArray *rooms = [a objectAtIndex:0] != [NSNull null] ? [a objectAtIndex:0] : nil;
    NSString *me = [a objectAtIndex:1];
    NSMutableArray *rows = [NSMutableArray array], *keep = [NSMutableArray array];
    NSEnumerator *en = [rooms objectEnumerator];
    NSDictionary *r;
    if ([choice isHidden] || [choice target] != self)
        return;
    while ((r = [en nextObject])) {
        NSMutableArray *who = [NSMutableArray array];
        NSEnumerator *ue = [[r objectForKey:@"users"] isKindOfClass:[NSArray class]] ? [[r objectForKey:@"users"] objectEnumerator] : nil;
        NSDictionary *u;
        if (![r isKindOfClass:[NSDictionary class]] || ![r objectForKey:@"syncplayHost"])
            continue;
        NSString *by = [[r objectForKey:@"createdBy"] description];
        while ((u = [ue nextObject])) {
            if (![u isKindOfClass:[NSDictionary class]] || ![u objectForKey:@"title"])
                continue;
            if (![[[u objectForKey:@"id"] description] isEqual:me])
                [who addObject:[u objectForKey:@"title"]];
        }
        [rows addObject:[NSString stringWithFormat:@"%@%@%@", [r objectForKey:@"title"] ? [r objectForKey:@"title"] : @"A video",
                         [by isEqual:me] ? @"  \u00b7  yours" : @"",
                         [who count] ? [NSString stringWithFormat:@"  \u00b7  with %@", [who componentsJoinedByString:@", "]] : @""]];
        [keep addObject:r];
    }
    [togetherList release];
    togetherList = [keep retain];
    [rows addObject:@"Close"];
    [choice showTitle:@"Watch Together"
             subtitle:!rooms ? [NSString stringWithFormat:@"Couldn't ask Plex: %@", [a objectAtIndex:2]]
                     : ([keep count] ? @"Return joins; you'll start where everyone is"
                                     : @"No invitations right now. To start one: an episode or movie's More > Watch Together")
              choices:rows focus:0 target:self chose:@selector(togetherRoomChosen:) cancelled:@selector(togetherPageClosed)];
}

- (void)togetherRoomChosen:(NSNumber *)n
{
    int i = [n intValue];
    NSDictionary *room;
    if (i >= (int)[togetherList count]) {
        [self togetherPageClosed];
        return;
    }
    if (player || togetherJoin)
        return;
    room = [togetherList objectAtIndex:i];
    [choice showTitle:[NSString stringWithFormat:@"Joining %@", [room objectForKey:@"title"] ? [room objectForKey:@"title"] : @"the room"]
             subtitle:@"Finding it on your servers\u2026" choices:[NSArray arrayWithObject:@"Cancel"] focus:0
               target:self chose:@selector(togetherJoinCancelled) cancelled:@selector(togetherJoinCancelled)];
    [NSThread detachNewThreadSelector:@selector(joinThread:) toTarget:self withObject:room];
}

- (void)joinThread:(NSDictionary *)room
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    LMEntry *e = [library entryForRoom:room];
    NSString *me = e ? [library myAccountID] : nil;
    [self performSelectorOnMainThread:@selector(joinFound:) withObject:
     [NSArray arrayWithObjects:room, e ? (id)e : (id)[NSNull null], me ? me : @"",
      [library lastError] ? [library lastError] : @"", nil] waitUntilDone:NO];
    [pool release];
}

- (void)joinFound:(NSArray *)a
{
    NSDictionary *room = [a objectAtIndex:0];
    id e = [a objectAtIndex:1];
    if ([choice isHidden] || [choice target] != self || !togetherList)
        return;                                   /* cancelled */
    if (![e isKindOfClass:[LMEntry class]]) {
        [choice showTitle:@"Watch Together" subtitle:[NSString stringWithFormat:@"Can't join: %@", [a objectAtIndex:3]]
                  choices:[NSArray arrayWithObject:@"Close"] focus:0 target:self
                    chose:@selector(togetherJoinCancelled) cancelled:@selector(togetherJoinCancelled)];
        return;
    }
    [togetherEntry release];
    togetherEntry = [e retain];
    togetherJoin = [[LMTogether alloc] initWithRoom:room accountID:[a objectAtIndex:2]
                                           deviceID:[self deviceHeader:@"X-Plex-Client-Identifier"]
                                         deviceName:[self deviceHeader:@"X-Plex-Device-Name"] delegate:self];
    if (!togetherJoin) {
        [choice showTitle:@"Watch Together" subtitle:@"Can't join: the room has no sync server"
                  choices:[NSArray arrayWithObject:@"Close"] focus:0 target:self
                    chose:@selector(togetherJoinCancelled) cancelled:@selector(togetherJoinCancelled)];
        return;
    }
    [choice showTitle:[NSString stringWithFormat:@"Joining %@", [e title]] subtitle:@"Connecting to the room\u2026"
              choices:[NSArray arrayWithObject:@"Cancel"] focus:0 target:self
                chose:@selector(togetherJoinCancelled) cancelled:@selector(togetherJoinCancelled)];
    [togetherJoin start];
}

- (void)togetherJoinCancelled
{
    [(LMTogether *)togetherJoin stop];
    [togetherJoin release];
    togetherJoin = nil;
    [togetherEntry release];
    togetherEntry = nil;
    [self togetherPageClosed];
}

/* joining: the room's first state says where everyone is; the video starts there */
- (void)together:(id)t state:(NSDictionary *)s
{
    NSMutableDictionary *d;
    BOOL p = [[s objectForKey:@"paused"] boolValue];
    double at = [[s objectForKey:@"position"] doubleValue] + (p ? 0 : 4);   /* aim past the start-up */
    LMTogether *join;
    if (t != togetherJoin || player)
        return;
    join = [togetherJoin autorelease];
    togetherJoin = nil;
    [join setDelegate:nil];
    NSLog(@"Lumina: Watch Together: joining at %.0f s, %@", at, p ? @"paused" : @"playing");
    d = [NSMutableDictionary dictionaryWithDictionary:[[togetherEntry item] dictionary]];
    [d setObject:[NSNumber numberWithDouble:at] forKey:@"luminaStartAt"];
    [togetherList release];
    togetherList = nil;
    [choice setHidden:YES];
    [self choiceCancelled];
    [self startPlayer:[LMEntry entryWithItem:[PKItem itemWithDictionary:d] server:[togetherEntry server] library:NO]
            fromStart:NO queue:nil];
    [player setTogether:join host:NO roomPaused:p];
    [togetherEntry release];
    togetherEntry = nil;
}

- (void)together:(id)t note:(NSString *)what
{
    if (t == togetherJoin && ![choice isHidden])
        [choice showTitle:[NSString stringWithFormat:@"Joining %@", [togetherEntry title]] subtitle:what
                  choices:[NSArray arrayWithObject:@"Cancel"] focus:0 target:self
                    chose:@selector(togetherJoinCancelled) cancelled:@selector(togetherJoinCancelled)];
}

- (void)togetherClosed:(id)t why:(NSString *)why
{
    if (t != togetherJoin)
        return;
    [togetherJoin release];
    togetherJoin = nil;
    [choice showTitle:@"Watch Together" subtitle:[NSString stringWithFormat:@"Can't join: %@", why]
              choices:[NSArray arrayWithObject:@"Close"] focus:0 target:self
                chose:@selector(togetherJoinCancelled) cancelled:@selector(togetherJoinCancelled)];
}

/* ---- notices, updates and Watch Together invitations (1.0) ---- */

- (void)startNotices
{
    if (noticesStarted)
        return;
    noticesStarted = YES;
    notice = [[LMNotice alloc] initWithDelegate:self];
    toast = [[LMToastView alloc] initWithFrame:[[window contentView] bounds]];
    invitesSeen = [[NSMutableSet alloc] init];
    if ([[NSUserDefaults standardUserDefaults] stringForKey:@"LuminaTestScript"])
        return;                                        /* tests don't poll or update */
    {   /* Sparkle: Lumina keeps the schedule (its own dialogs can't show over a full-screen window) */
        SUUpdater *u = [SUUpdater sharedUpdater];
        [u setDelegate:self];
        [u setAutomaticallyChecksForUpdates:NO];
    }
    [self performSelector:@selector(updateTick) withObject:nil afterDelay:25];
    [self performSelector:@selector(inviteTick) withObject:nil afterDelay:12];
}

/* the in-Lumina side of a notice: a banner while browsing, a line in the player during a video */
- (void)showNoticeTitle:(NSString *)t text:(NSString *)s
{
    if (player) {
        [player showNoticeTitle:t text:s];
        return;
    }
    [toast removeFromSuperview];
    [[window contentView] addSubview:toast positioned:NSWindowAbove relativeTo:nil];
    [toast showTitle:t text:s];
}

/* Sparkle, quietly: only whether there's a newer version */
- (void)updateTick
{
    [self performSelector:@selector(updateTick) withObject:nil afterDelay:6 * 3600];
    if ([[[NSUserDefaults standardUserDefaults] stringForKey:@"LMUpdateChecks"] isEqual:@"Off"] || player || updateSessionOpen)
        return;
    NSLog(@"Lumina: checking for updates");
    [[SUUpdater sharedUpdater] checkForUpdateInformation];
}

- (BOOL)updaterShouldPromptForPermissionToCheckForUpdates:(SUUpdater *)u
{
    return NO;                                         /* Settings > Updates asks, in Lumina's own words */
}

- (void)updater:(SUUpdater *)u didFindValidUpdate:(SUAppcastItem *)item
{
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSString *v = [item displayVersionString];
    [updateVersion release];
    updateVersion = [v copy];
    NSLog(@"Lumina: update %@ is available", v);
    if (!updateSessionOpen && ![[d stringForKey:@"LMUpdateNotified"] isEqual:v]) {
        [d setObject:v forKey:@"LMUpdateNotified"];
        [notice post:LMNoteUpdate title:@"Lumina update available"
                text:[NSString stringWithFormat:@"Version %@ is ready. Install it from Settings > Updates.", v]];
    }
}

- (void)updaterDidNotFindUpdate:(SUUpdater *)u
{
    [updateVersion release];
    updateVersion = nil;
    NSLog(@"Lumina: no update");
}

/* Settings > Updates > Check / Install: Sparkle's own windows, so Lumina steps off the screen
   while they're up and comes back when they're done (an install quits and relaunches it) */
- (void)checkForUpdatesWithUI
{
    if (updateSessionOpen)
        return;
    updateSessionOpen = YES;
    [settingsView setHidden:YES];
    [window orderOut:nil];
    if (!windowed())
        SetSystemUIMode(kUIModeNormal, 0);
    [NSApp activateIgnoringOtherApps:YES];
    NSLog(@"Lumina: update dialogs");
    [[SUUpdater sharedUpdater] checkForUpdates:nil];
    [self performSelector:@selector(updateSessionTick) withObject:nil afterDelay:1.5];
}

- (void)updateSessionTick
{
    if ([[SUUpdater sharedUpdater] updateInProgress]) {
        [self performSelector:@selector(updateSessionTick) withObject:nil afterDelay:1.0];
        return;
    }
    updateSessionOpen = NO;
    if (!windowed())
        SetSystemUIMode(kUIModeAllHidden, kUIOptionAutoShowMenuBar);
    [window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
    [self settingsClosed];
}

/* Watch Together invitations: ask together.plex.tv now and then (not during a video, not
   while joining); each new room someone else made is announced once */
- (void)inviteTick
{
    [self performSelector:@selector(inviteTick) withObject:nil afterDelay:75];
    if (player || togetherJoin || !library || [[[NSUserDefaults standardUserDefaults] stringForKey:@"LMNotifyInvite"] isEqual:@"Off"])
        return;
    [NSThread detachNewThreadSelector:@selector(inviteThread) toTarget:self withObject:nil];
}

- (void)inviteThread
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSString *me = [[myAccountID retain] autorelease];
    NSArray *rooms;
    if (!me)
        me = [library myAccountID];
    rooms = me ? [library togetherRooms] : nil;
    [self performSelectorOnMainThread:@selector(gotInvites:) withObject:
     [NSArray arrayWithObjects:rooms ? (id)rooms : (id)[NSNull null], me ? me : @"", nil] waitUntilDone:NO];
    [pool release];
}

- (void)gotInvites:(NSArray *)a
{
    NSArray *rooms = [a objectAtIndex:0] != [NSNull null] ? [a objectAtIndex:0] : nil;
    NSString *me = [a objectAtIndex:1];
    NSEnumerator *en = [rooms objectEnumerator];
    NSDictionary *r;
    if (!rooms || ![me length])
        return;
    if (!myAccountID)
        myAccountID = [me copy];
    while ((r = [en nextObject])) {
        NSString *rid = [[r objectForKey:@"id"] description], *by = [[r objectForKey:@"createdBy"] description], *who = nil;
        NSEnumerator *ue;
        NSDictionary *u;
        if (![r isKindOfClass:[NSDictionary class]] || !rid || [by isEqual:me] || [invitesSeen containsObject:rid])
            continue;
        [invitesSeen addObject:rid];
        ue = [[r objectForKey:@"users"] isKindOfClass:[NSArray class]] ? [[r objectForKey:@"users"] objectEnumerator] : nil;
        while ((u = [ue nextObject]))
            if ([u isKindOfClass:[NSDictionary class]] && [[[u objectForKey:@"id"] description] isEqual:by])
                who = [u objectForKey:@"title"];
        NSLog(@"Lumina: Watch Together invitation to %@", [r objectForKey:@"title"]);
        [notice post:LMNoteInvite title:@"Watch Together invitation"
                text:[NSString stringWithFormat:@"%@ invites you to watch %@. Home > Watch Together to join.",
                      who ? who : @"A friend", [r objectForKey:@"title"] ? [r objectForKey:@"title"] : @"a video"]];
    }
}

/* the player couldn't play it */
- (void)playerProblem:(NSString *)why entry:(LMEntry *)e
{
    [notice post:LMNoteProblem title:@"Lumina couldn't play it"
            text:[NSString stringWithFormat:@"%@: %@", [e title] ? [e title] : @"The video", why ? why : @"unknown problem"]];
}

- (void)detailReport:(LMEntry *)e
{
    [shareItem release];
    shareItem = [e retain];
    [(id)front note:@"Finding the server's owner\u2026"];
    [NSThread detachNewThreadSelector:@selector(reportToThread:) toTarget:self withObject:e];
}

- (void)reportToThread:(LMEntry *)e
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSDictionary *to = [library reportRecipientFor:e];
    [self performSelectorOnMainThread:@selector(gotReportTo:)
                           withObject:[NSArray arrayWithObjects:e, to ? to : (id)[NSNull null],
                                       [library lastError] ? [library lastError] : @"", nil]
                        waitUntilDone:NO];
    [pool release];
}

- (void)gotReportTo:(NSArray *)a
{
    NSDictionary *to = [a objectAtIndex:1] != [NSNull null] ? [a objectAtIndex:1] : nil;
    if ([a objectAtIndex:0] != shareItem)
        return;
    if (!to) {
        [(id)front note:[NSString stringWithFormat:@"Can't report: %@", [a objectAtIndex:2]]];
        return;
    }
    [reportTo release];
    reportTo = [to retain];
    [entryMode release];
    entryMode = @"report";
    [[self entryPage] showTitle:[NSString stringWithFormat:@"Report Issue with %@", [shareItem title]]
                       subtitle:[[to objectForKey:@"title"] isEqual:@"you"]
                                ? @"Goes to you, this server's owner (Reported Issues in Plex)"
                                : [NSString stringWithFormat:@"Goes to %@, who shares this server", [to objectForKey:@"title"]]
                           text:@"" send:@"Send Report" allowEmpty:NO target:self
                           sent:@selector(entrySent:) cancelled:@selector(entryCancelled)];
}

- (void)entryCancelled
{
    if ([entryMode isEqual:@"report"]) {        /* Report: back to the page it came from */
        [self shareDone];
        return;
    }
    [entryMode release];                        /* Share: back to its choice page */
    entryMode = nil;
    [window makeFirstResponder:[choice isHidden] ? front : (NSView *)choice];
}

- (void)entrySent:(NSString *)msg
{
    [entry setBusy:YES note:[entryMode isEqual:@"report"] ? @"Sending the report\u2026"
                           : [entryMode isEqual:@"post"] ? @"Posting\u2026" : @"Sending\u2026"];
    [NSThread detachNewThreadSelector:@selector(entrySendThread:) toTarget:self
                           withObject:[NSArray arrayWithObjects:[[entryMode copy] autorelease], shareItem, msg,
                                       sharePicked ? [sharePicked allObjects] : [NSArray array], nil]];
}

- (void)entrySendThread:(NSArray *)a
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSString *mode = [a objectAtIndex:0], *msg = [a objectAtIndex:2];
    LMEntry *e = [a objectAtIndex:1];
    BOOL ok;
    if ([mode isEqual:@"report"])
        ok = [library reportIssue:e message:msg];
    else if ([mode isEqual:@"post"])
        ok = [library postShare:e message:msg];
    else
        ok = [library sendShare:e to:[a objectAtIndex:3] message:msg];
    NSLog(@"Lumina: %@ %@", mode, ok ? @"sent" : [NSString stringWithFormat:@"failed: %@", [library lastError]]);
    [self performSelectorOnMainThread:@selector(entrySendDone:)
                           withObject:[NSArray arrayWithObjects:mode, [NSNumber numberWithBool:ok],
                                       [library lastError] ? [library lastError] : @"", nil]
                        waitUntilDone:NO];
    [pool release];
}

- (void)entrySendDone:(NSArray *)a
{
    NSString *mode = [a objectAtIndex:0];
    if (![[a objectAtIndex:1] boolValue]) {     /* stay on the page: the message isn't lost */
        [entry setBusy:NO note:[NSString stringWithFormat:@"Didn't go: %@", [a objectAtIndex:2]]];
        return;
    }
    [self shareDone];
    [(id)front note:[mode isEqual:@"report"] ? @"Report sent"
                   : [mode isEqual:@"post"] ? @"Posted to your activity" : @"Sent"];
}

/* the Power page: quit, or the Mac itself (System Events asks the usual questions) */
- (void)powerChosen:(NSNumber *)n
{
    NSString *what[] = { nil, @"sleep" };          /* user, 2026-12-15: quit, sleep or cancel only */
    int i = [n intValue];
    [choice setHidden:YES];
    if (i == 0) {
        [NSApp terminate:nil];
        return;
    }
    if (i == 1) {
        NSAppleScript *as = [[[NSAppleScript alloc] initWithSource:
                              [NSString stringWithFormat:@"tell application \"System Events\" to %@", what[i]]] autorelease];
        NSDictionary *err = nil;
        NSLog(@"Lumina: power: %@", what[i]);
        [as executeAndReturnError:&err];
        if (err)
            NSLog(@"Lumina: power: %@ failed: %@", what[i], err);
    }
    [self choiceCancelled];
}

/* ---- the screensaver (Settings > Experience > Screen Saver) ---- */

- (void)saverCheck:(NSTimer *)t
{
    double mins = [LMPref(@"LMScreenSaver", @"5") doubleValue];
    double idle = CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateCombinedSessionState, kCGAnyInputEventType);
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    idle = MIN(idle, now - lastAct);                        /* the remote doesn't count as input to the system */
    if (saver && [saver running]) {
        if (idle < 1.0) {                                   /* the mouse moved */
            [saver stop];
            [self saverEnded];
        }
        return;
    }
    if ([[NSUserDefaults standardUserDefaults] boolForKey:@"LuminaDevSaverLog"])
        NSLog(@"Lumina: saver check: idle %.0f s (system %.0f), active %d, player %d", idle,
              CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateCombinedSessionState, kCGAnyInputEventType), [NSApp isActive], player != nil);
    if (mins <= 0 || player || !homeView || ![NSApp isActive] || idle < mins * 60)
        return;
    if (!saver) {
        saver = [[LMScreenSaverView alloc] initWithFrame:[[window contentView] bounds]];
        [saver setOwner:self];
        [[window contentView] addSubview:saver positioned:NSWindowAbove relativeTo:nil];
    }
    {
        NSMutableArray *all = [NSMutableArray array];
        NSEnumerator *e = [[homeView allRows] objectEnumerator];
        LMRow *r;
        while ((r = [e nextObject]))
            [all addObjectsFromArray:[r entries]];
        [saver startWith:all];
    }
}

- (void)saverEnded
{
    lastAct = [NSDate timeIntervalSinceReferenceDate];
    if (userView && ![userView isHidden]) [window makeFirstResponder:userView];
    else if (settingsView && ![settingsView isHidden]) [window makeFirstResponder:settingsView];
    else if (photoView && ![photoView isHidden]) [window makeFirstResponder:photoView];
    else [window makeFirstResponder:[sidebar isOpen] ? (NSView *)sidebar : front];
}

/* ---- Plex Home users (slice 7) ---- */

- (void)homeUsersThread
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSArray *u = [session fetchHomeUsers];
    if (!u && [[NSUserDefaults standardUserDefaults] boolForKey:@"LuminaDevFakeUsers"])   /* developers: the screens without plex.tv */
        u = [NSArray arrayWithObjects:
             [NSDictionary dictionaryWithObjectsAndKeys:@"dev-a", @"uuid", @"Alex", @"title", [NSNumber numberWithBool:YES], @"admin", nil],
             [NSDictionary dictionaryWithObjectsAndKeys:@"dev-b", @"uuid", @"Sam", @"title", [NSNumber numberWithBool:YES], @"protected", nil],
             [NSDictionary dictionaryWithObjectsAndKeys:@"dev-c", @"uuid", @"Kids", @"title", [NSNumber numberWithBool:YES], @"restricted", nil], nil];
    [self performSelectorOnMainThread:@selector(gotHomeUsers:) withObject:u ? (id)u : (id)[NSNull null] waitUntilDone:NO];
    [pool release];
}

- (void)gotHomeUsers:(id)list
{
    NSString *cur = [[[NSUserDefaults standardUserDefaults] dictionaryForKey:@"LMHomeUser"] objectForKey:@"uuid"];
    if (![list isKindOfClass:[NSArray class]]) {
        [(id)front note:@"plex.tv didn't list the Home's users"];
        return;
    }
    if (!userView) {
        userView = [[LMSkinUserClass() alloc] initWithFrame:[[window contentView] bounds]];
        [userView setDelegate:self];
        [[window contentView] addSubview:userView positioned:NSWindowAbove relativeTo:nil];
    }
    [userView showUsers:list current:cur];
}

- (void)showUserPicker
{
    [NSThread detachNewThreadSelector:@selector(homeUsersThread) toTarget:self withObject:nil];
}

- (void)sidebarAccount
{
    [self showUserPicker];
}

- (void)switchThread:(NSArray *)a
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSString *why = [session switchToUser:[a objectAtIndex:0] pin:[a count] > 1 ? [a objectAtIndex:1] : nil];
    [self performSelectorOnMainThread:@selector(switched:) withObject:
     [NSArray arrayWithObjects:[a objectAtIndex:0], why ? why : @"", nil] waitUntilDone:NO];
    [pool release];
}

- (void)userChose:(NSDictionary *)user pin:(NSString *)pin
{
    [NSThread detachNewThreadSelector:@selector(switchThread:) toTarget:self
                           withObject:pin ? [NSArray arrayWithObjects:user, pin, nil] : [NSArray arrayWithObject:user]];
}

/* switched: everything again, as this user (their Home, On Deck, watched marks, libraries) */
- (void)switched:(NSArray *)a
{
    NSDictionary *user = [a objectAtIndex:0];
    NSString *why = [a objectAtIndex:1];
    if ([why length]) {
        [userView pinRefused:why];
        return;
    }
    [userView setHidden:YES];
    [screens removeAllObjects];
    [searchView removeFromSuperview];
    [searchView release];
    searchView = nil;
    [library release];
    library = [[LMLibrary alloc] initWithSession:session];
    front = nil;                                   /* Home comes to the front when it arrives */
    [[NSUserDefaults standardUserDefaults] setObject:[user objectForKey:@"title"] forKey:@"LMAccountName"];
    [sidebar setAccountName:[user objectForKey:@"title"]];
    [homeView note:[NSString stringWithFormat:@"Loading %@\u2019s Home\u2026", [user objectForKey:@"title"]]];
    [NSThread detachNewThreadSelector:@selector(accountThread) toTarget:self withObject:nil];
    [library loadHomeFor:self selector:@selector(gotHome:)];
}

- (void)userViewClosed
{
    [window makeFirstResponder:[sidebar isOpen] ? (NSView *)sidebar : front];
}

/* ---- photos (slice 6) ---- */

- (LMPhotoView *)photoPage
{
    if (!photoView) {
        photoView = [[LMSkinPhotoClass() alloc] initWithFrame:[[window contentView] bounds]];
        [photoView setDelegate:self];
        [[window contentView] addSubview:photoView positioned:NSWindowAbove relativeTo:nil];
    }
    return photoView;
}

- (void)gridPhotos:(id)grid index:(int)i
{
    NSLog(@"Lumina: photos from %d of %d", i + 1, [grid photoCount]);
    [[self photoPage] showFrom:grid list:nil index:i];
}

- (void)photosClosed:(int)i
{
    if ([front respondsToSelector:@selector(focusIndex:)])
        [(id)front focusIndex:i];                /* the wall follows to the last photo seen */
    [window makeFirstResponder:front];
}

- (void)homeOpen:(LMEntry *)e
{
    NSLog(@"Lumina: open %@ (%@%s)", [e title], [[e item] typeName], [e isLibrary] ? ", library" : "");
    if ([[[e item] dictionary] objectForKey:@"luminaLiveKey"]) {          /* an airing: its channel, live */
        NSDictionary *d = [[e item] dictionary];
        [NSThread detachNewThreadSelector:@selector(liveThread:) toTarget:self withObject:
         [NSArray arrayWithObjects:[d objectForKey:@"luminaChannel"] ? [d objectForKey:@"luminaChannel"] : [e title],
          [d objectForKey:@"luminaLiveKey"], [d objectForKey:@"grandparentTitle"] ? [d objectForKey:@"grandparentTitle"] : [[e item] title], nil]];
        return;
    }
    if ([[[e item] dictionary] objectForKey:@"luminaProvider"]) {
        [(id)front note:[NSString stringWithFormat:@"Looking for %@ on your servers\u2026", [e title]]];
        [NSThread detachNewThreadSelector:@selector(providerOpenThread:) toTarget:self withObject:e];
        return;
    }
    if (![e isLibrary] && [[[e item] typeName] isEqual:@"photo"] && [front respondsToSelector:@selector(focusedRowEntries)]) {
        [[self photoPage] showFrom:nil list:[(id)front focusedRowEntries] index:[(id)front focusedColumn]];
        return;
    }
    if ([e isLibrary]) {
        [self showRecommended:e push:YES];
        return;
    }
    [self openDetail:e];
}

- (void)gridOpen:(LMEntry *)e
{
    NSLog(@"Lumina: open %@ (%@) from a library", [e title], [[e item] typeName]);
    [self openDetail:e];
}

- (void)gridBack
{
    [self goBack];
}

/* a library's Recommended page: Home's layout with the library's own rows */
- (void)showRecommended:(LMEntry *)lib push:(BOOL)push
{
    if (!recView) {
        recView = [[LMSkinHomeClass() alloc] initWithFrame:[[window contentView] bounds]];
        [recView setDelegate:self];
        [self addScreen:recView];
    }
    [recLibrary autorelease];
    recLibrary = [lib retain];
    [recView setTabs:[NSArray arrayWithObjects:@"Recommended", @"Library", @"Categories", nil] active:0];
    [recView setRows:[NSArray array]];
    [library loadRecommended:lib for:self selector:@selector(gotRecommended:)];
    if (push)
        [self goTo:recView];
    else
        [self bringToFront:recView];
}

- (void)gotRecommended:(NSArray *)rows
{
    [recView setRows:rows];
    if (![rows count])
        [recView note:@"Nothing recommended here yet: Up, then Right for the whole library"];
}

- (void)gridRecommended:(LMEntry *)section
{
    [self showRecommended:section push:NO];      /* a tab: swaps in place, no new Back step */
}

/* a tab chosen on Home (Plex's online tabs) or on a library's Recommended page */
- (void)home:(id)view tab:(int)i
{
    if (view == onlineView && [onlineKind isEqual:@"live"]) {
        if (i == 1)
            [self showChannelList];
        [onlineView setTabs:[NSArray arrayWithObjects:@"What's On Now", @"All Channels", nil] active:0];
        return;
    }
    if (view == recView && recLibrary) {
        if (!gridView)
            gridView = [self makeGrid];
        [gridView setLibrary:library];
        [gridView showLibrary:recLibrary tab:i];
        [self bringToFront:gridView];             /* a tab: swaps in place */
        return;
    }
    if (view == homeView || (view == onlineView && [@"trending activity friends profile" rangeOfString:onlineKind ? onlineKind : @"x"].location != NSNotFound)) {
        NSArray *tabs = [NSArray arrayWithObjects:@"home", @"trending", @"activity", @"friends", @"profile", nil];
        if (i == 5) {                          /* Watch Together: a page over this tab */
            NSUInteger was = view == homeView ? 0 : [tabs indexOfObject:onlineKind];
            [(LMHomeView *)view setTabs:[NSArray arrayWithObjects:@"Home", @"Trending", @"Activity", @"Find Friends", @"Profile", @"Watch Together", nil]
                                 active:was == NSNotFound ? 0 : (int)was];
            [self showTogetherRooms];
            return;
        }
        if (i == 0) {
            [homeView setTabs:[NSArray arrayWithObjects:@"Home", @"Trending", @"Activity", @"Find Friends", @"Profile", @"Watch Together", nil] active:0];
            [self bringToFront:homeView];
            return;
        }
        [self showSocial:[tabs objectAtIndex:i]];
    }
}

/* one step of a test script: an action (up/down/left/right/select/back/menu, *N to
   repeat), wait (1 s), shot:NAME (screen picture in ~/Library/Logs/Lumina/NAME.png), quit */
- (void)testPlayThread:(NSString *)spec
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSArray *bits = [spec componentsSeparatedByString:@"@"];
    LMServer *srv = [library homeServer];
    NSDictionary *mc = [[srv client] request:@"GET" path:[NSString stringWithFormat:@"/library/metadata/%@", [bits objectAtIndex:0]] query:nil];
    NSArray *md = [mc objectForKey:@"Metadata"];
    if ([md isKindOfClass:[NSArray class]] && [md count]) {
        NSMutableDictionary *d = [NSMutableDictionary dictionaryWithDictionary:[md objectAtIndex:0]];
        double at = [bits count] > 1 ? [[bits objectAtIndex:1] doubleValue] : 0;
        [d setObject:[NSNumber numberWithDouble:at * 1000] forKey:@"viewOffset"];
        [self performSelectorOnMainThread:@selector(testPlay:) withObject:
         [LMEntry entryWithItem:[PKItem itemWithDictionary:d] server:srv library:NO] waitUntilDone:NO];
    }
    [pool release];
}

/* open:KEY (tests): the item's detail page */
- (void)testOpenThread:(NSString *)key
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    LMServer *srv = [library homeServer];
    NSDictionary *mc = [[srv client] request:@"GET" path:[NSString stringWithFormat:@"/library/metadata/%@", key] query:nil];
    NSArray *md = [mc objectForKey:@"Metadata"];
    NSLog(@"Lumina: test open %@: %@", key, [md isKindOfClass:[NSArray class]] && [md count] ? @"found" : @"not found");
    if ([md isKindOfClass:[NSArray class]] && [md count])
        [self performSelectorOnMainThread:@selector(homeOpen:) withObject:
         [LMEntry entryWithItem:[PKItem itemWithDictionary:[md objectAtIndex:0]] server:srv library:NO] waitUntilDone:NO];
    [pool release];
}

- (void)testTogetherThread:(NSString *)key
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    LMServer *srv = [library homeServer];
    NSDictionary *mc = [[srv client] request:@"GET" path:[NSString stringWithFormat:@"/library/metadata/%@", key] query:nil];
    NSArray *md = [mc objectForKey:@"Metadata"];
    if ([md isKindOfClass:[NSArray class]] && [md count]) {
        LMEntry *e = [LMEntry entryWithItem:[PKItem itemWithDictionary:[md objectAtIndex:0]] server:srv library:NO];
        [self performSelectorOnMainThread:@selector(testTogetherOpen:) withObject:e waitUntilDone:YES];
        [self createTogetherThread:[NSArray arrayWithObjects:e, [NSArray array], nil]];
    } else
        NSLog(@"Lumina: test together %@: not found", key);
    [pool release];
}

- (void)testTogetherOpen:(LMEntry *)e
{
    [shareItem release];
    shareItem = [e retain];
    [entryMode release];
    entryMode = @"together";
    [[self choicePage] showTitle:@"Watch Together (test)" subtitle:@"Making the room…" choices:[NSArray array] focus:0
                          target:self chose:@selector(friendChosen:) cancelled:@selector(shareDone)];
}

/* a mouse move or click at a point of the window (y from the top), sent to the view under it */
- (void)testMouse:(NSString *)step
{
    NSArray *kv = [step componentsSeparatedByString:@":"], *xy = [[kv objectAtIndex:1] componentsSeparatedByString:@","];
    NSString *kind = [kv objectAtIndex:0];
    NSView *cv = [window contentView];
    double H = [cv bounds].size.height;
    NSPoint p = NSMakePoint([[xy objectAtIndex:0] doubleValue], [xy count] > 1 ? H - [[xy objectAtIndex:1] doubleValue] : 0);
    NSView *v = [cv hitTest:p];
    NSEvent *e;
    if (player && ![kind isEqual:@"scroll"]) {            /* the player's window gets the mouse while a video plays */
        [player testMouse:[kind isEqual:@"click"] ? @"click" : @"move" x:p.x y:[[xy objectAtIndex:1] doubleValue]];
        NSLog(@"Lumina: TEST %@ in the player", kind);
        return;
    }
    if ([kind isEqual:@"scroll"]) {
        if ([front respondsToSelector:@selector(scrollBy:)])
            [(id)front scrollBy:[[xy objectAtIndex:0] doubleValue]];
        return;
    }
    if (!v)
        v = front;
    e = [NSEvent mouseEventWithType:[kind isEqual:@"click"] ? NSLeftMouseDown : NSMouseMoved location:p modifierFlags:0 timestamp:0
                       windowNumber:[window windowNumber] context:nil eventNumber:0 clickCount:1 pressure:1];
    NSLog(@"Lumina: TEST %@ %.0f,%.0f -> %@", kind, p.x, H - p.y, [v class]);
    if ([kind isEqual:@"click"]) {
        [v mouseDown:e];
        e = [NSEvent mouseEventWithType:NSLeftMouseUp location:p modifierFlags:0 timestamp:0 windowNumber:[window windowNumber]
                                context:nil eventNumber:0 clickCount:1 pressure:0];
        [v mouseUp:e];
    } else
        [v mouseMoved:e];
}

- (void)testShareThread:(NSString *)key
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    LMServer *srv = [library homeServer];
    NSDictionary *mc = [[srv client] request:@"GET" path:[NSString stringWithFormat:@"/library/metadata/%@", key] query:nil];
    NSArray *md = [mc objectForKey:@"Metadata"];
    if ([md isKindOfClass:[NSArray class]] && [md count])
        [self performSelectorOnMainThread:@selector(detailShare:) withObject:
         [LMEntry entryWithItem:[PKItem itemWithDictionary:[md objectAtIndex:0]] server:srv library:NO] waitUntilDone:NO];
    [pool release];
}

- (void)testPlay:(LMEntry *)e
{
    [self startPlayer:e fromStart:[[e item] number:@"viewOffset"] <= 0 queue:nil];
}

- (void)testStep:(NSMutableArray *)steps
{
    NSString *s, *name;
    int times = 1, i;
    LMAction a = LMActNone;
    double next = 0.6;
    if (![steps count])
        return;
    s = [[[steps objectAtIndex:0] retain] autorelease];
    [steps removeObjectAtIndex:0];
    if ([s rangeOfString:@"*"].location != NSNotFound) {
        times = [[s substringFromIndex:[s rangeOfString:@"*"].location + 1] intValue];
        s = [s substringToIndex:[s rangeOfString:@"*"].location];
    }
    NSLog(@"Lumina: TEST %@ x%d", s, times);
    if ([s isEqual:@"up"]) a = LMActUp;
    else if ([s isEqual:@"down"]) a = LMActDown;
    else if ([s isEqual:@"left"]) a = LMActLeft;
    else if ([s isEqual:@"right"]) a = LMActRight;
    else if ([s isEqual:@"select"]) a = LMActSelect;
    else if ([s isEqual:@"back"]) a = LMActBack;
    else if ([s isEqual:@"menu"]) a = LMActMenu;
    else if ([s isEqual:@"wait"]) next = 1.0 * times;
    else if ([s hasPrefix:@"pshot:"] && player) {         /* pshot:name: the player's overlay as a PNG (tests) */
        [player testShot:[[@"~/Library/Logs/Lumina" stringByExpandingTildeInPath] stringByAppendingPathComponent:
                          [[s substringFromIndex:6] stringByAppendingString:@".png"]]];
        next = 1.0;
    }
    else if ([s hasPrefix:@"shot:"]) {
        [CATransaction flush];                  /* the quad has no display: make the window draw what changed */
        [[window contentView] display];
        name = [[@"~/Library/Logs/Lumina" stringByExpandingTildeInPath] stringByAppendingPathComponent:
                [[s substringFromIndex:5] stringByAppendingString:@".png"]];
        [NSTask launchedTaskWithLaunchPath:@"/usr/sbin/screencapture" arguments:[NSArray arrayWithObjects:@"-x", name, nil]];
        next = 1.5;
    } else if ([s hasPrefix:@"type:"]) {        /* type:Some_words into the message page (_ = space) */
        if (entry && ![entry isHidden])
            [entry typeText:[[s substringFromIndex:5] stringByReplacingOccurrencesOfString:@"_" withString:@" "]];
    } else if ([s hasPrefix:@"open:"]) {        /* open:KEY: that item's page (tests) */
        [NSThread detachNewThreadSelector:@selector(testOpenThread:) toTarget:self withObject:[s substringFromIndex:5]];
        next = 3.0;
    } else if ([s hasPrefix:@"hover:"] || [s hasPrefix:@"click:"] || [s hasPrefix:@"scroll:"]) {   /* hover:x,y click:x,y scroll:px (tests; y from the top) */
        [self testMouse:s];
    } else if ([s hasPrefix:@"notice:"]) {      /* notice:invite|update|problem: post one (tests) */
        NSString *w = [s substringFromIndex:7];
        [self startNotices];
        [notice post:[w isEqual:@"update"] ? LMNoteUpdate : ([w isEqual:@"problem"] ? LMNoteProblem : LMNoteInvite)
               title:@"Watch Together invitation" text:@"Ann invites you to watch The Great British Baking Show. Home > Watch Together to join."];
    } else if ([s isEqual:@"updatecheck"]) {    /* the silent update check now (tests) */
        [self startNotices];
        [[SUUpdater sharedUpdater] setDelegate:self];
        [[SUUpdater sharedUpdater] checkForUpdateInformation];
    } else if ([s isEqual:@"updateui"]) {       /* Settings > Updates > Check (tests) */
        [self startNotices];
        [[SUUpdater sharedUpdater] setDelegate:self];
        [self checkForUpdatesWithUI];
    } else if ([s hasPrefix:@"clickbutton:"]) {  /* clickbutton:Some_title: click the button with that title in any open window (tests: Sparkle's dialogs) */
        NSString *want = [[s substringFromIndex:12] stringByReplacingOccurrencesOfString:@"_" withString:@" "];
        NSEnumerator *we = [[NSApp windows] objectEnumerator];
        NSWindow *w;
        BOOL done = NO;
        while (!done && (w = [we nextObject])) {
            NSMutableArray *todo = [NSMutableArray arrayWithObject:[w contentView]];
            while ([todo count] && !done) {
                NSView *v = [todo lastObject];
                [todo removeLastObject];
                if ([v isKindOfClass:[NSButton class]] && [[(NSButton *)v title] caseInsensitiveCompare:want] == NSOrderedSame && [(NSButton *)v isEnabled]) {
                    NSLog(@"Lumina: TEST clicking \"%@\" in a %@ window", [(NSButton *)v title], [w title]);
                    [(NSButton *)v performClick:nil];
                    done = YES;
                } else
                    [todo addObjectsFromArray:[v subviews]];
            }
        }
        if (!done)
            NSLog(@"Lumina: TEST clickbutton: no button \"%@\" in %u windows", want, (unsigned)[[NSApp windows] count]);
    } else if ([s hasPrefix:@"share:"]) {       /* share:KEY: the Share page for that item (tests) */
        [NSThread detachNewThreadSelector:@selector(testShareThread:) toTarget:self withObject:[s substringFromIndex:6]];
    } else if ([s hasPrefix:@"qr:"]) {          /* qr:TEXT: LMQRImage as a PNG in the log folder (tests) */
        CGImageRef q = LMQRImage([s substringFromIndex:3]);
        if (q) {
            NSBitmapImageRep *r = [[[NSBitmapImageRep alloc] initWithCGImage:q] autorelease];
            NSString *path = [[@"~/Library/Logs/Lumina" stringByExpandingTildeInPath] stringByAppendingPathComponent:@"qr.png"];
            [[r representationUsingType:NSPNGFileType properties:nil] writeToFile:path atomically:YES];
            CGImageRelease(q);
            NSLog(@"Lumina: TEST qr written");
        } else
            NSLog(@"Lumina: TEST qr failed");
    } else if ([s isEqual:@"graphicstest"]) {
        [self benchStart];
    } else if ([s isEqual:@"arrangelibs"]) {
        [self libArrStart];
    } else if ([s isEqual:@"arrange"]) {            /* Arrange Home's first page (tests) */
        [self arrangeStart];
    } else if ([s hasPrefix:@"search:"]) {        /* search:Some_words: open Search and type into the box (tests) */
        [self sidebarChose:[NSDictionary dictionaryWithObject:@"search" forKey:@"kind"]];
        [sidebar typeText:[[s substringFromIndex:7] stringByReplacingOccurrencesOfString:@"_" withString:@" "]];
    } else if ([s hasPrefix:@"settings:"]) {    /* settings:N: Settings, page N (tests) */
        [self showSettings:[[s substringFromIndex:9] intValue]];
    } else if ([s hasPrefix:@"together:"]) {    /* together:KEY: host a room for it, nobody invited (tests) */
        [NSThread detachNewThreadSelector:@selector(testTogetherThread:) toTarget:self withObject:[s substringFromIndex:9]];
    } else if ([s isEqual:@"rooms"]) {          /* the Watch Together page (tests) */
        [self showTogetherRooms];
    } else if ([s hasPrefix:@"play:"]) {        /* play:KEY or play:KEY@SECONDS (tests) */
        [NSThread detachNewThreadSelector:@selector(testPlayThread:) toTarget:self withObject:[s substringFromIndex:5]];
    } else if ([s isEqual:@"quit"]) {
        [NSApp terminate:nil];
        return;
    }
    for (i = 0; a != LMActNone && i < times; i++)
        [self act:a];
    [self performSelector:@selector(testStep:) withObject:steps afterDelay:next];
}

/* search: open a result (Back returns to the search with its results); Esc: Home */
- (void)searchOpen:(LMEntry *)e
{
    [self homeOpen:e];
}

/* the Desktop top bar's search box */
- (void)sidebarSearchChanged:(NSString *)q { [searchView setQuery:q]; }
- (void)sidebarSearchCancelled { [self searchBack]; }
- (void)sidebarSearchDone { [window makeFirstResponder:searchView]; }

- (void)searchBack
{
    [screens removeAllObjects];
    [self bringToFront:homeView];
}

- (void)homeBack
{
    if (front == recView) {
        [self goBack];
        return;
    }
    [self edgeLeft];            /* Back on Home: the menu (Power is at its foot); quitting is chosen there */
}

- (void)librariesThread
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSArray *secs = [[session client] videoSections];
    NSDictionary *acct = [session fetchAccount];
    NSMutableDictionary *r = [NSMutableDictionary dictionary];
    if (secs)
        [r setObject:secs forKey:@"sections"];
    if (acct)
        [r setObject:acct forKey:@"account"];
    [self performSelectorOnMainThread:@selector(showLibraries:) withObject:r waitUntilDone:NO];
    [pool release];
}

- (void)showLibraries:(NSDictionary *)r
{
    NSArray *secs = [r objectForKey:@"sections"];
    NSDictionary *acct = [r objectForKey:@"account"];
    NSMutableArray *names = [NSMutableArray array];
    NSEnumerator *e = [secs objectEnumerator];
    PKItem *it;
    NSString *who = [acct objectForKey:@"title"] ? [acct objectForKey:@"title"] : [acct objectForKey:@"username"];
    while ((it = [e nextObject]))
        [names addObject:[it title] ? [it title] : @"?"];
    NSLog(@"Lumina: %u libraries", (unsigned)[names count]);
    [self show:[NSArray arrayWithObjects:
                line(who ? [NSString stringWithFormat:@"Signed in as %@", who] : @"Signed in", 64, YES, NO),
                line([NSString stringWithFormat:@"Server: %@", [session serverName] ? [session serverName] : @"?"], 40, NO, YES),
                line([names count] ? [names componentsJoinedByString:@"  ·  "] : @"No movie, TV or photo libraries found", 36, NO, NO),
                line(@"Browsing comes in the next build.  Esc quits.", 28, NO, YES), nil]];
}

/* ---- keys ---- */

- (void)key:(NSEvent *)e
{
    unsigned short k = e ? [e keyCode] : 53;
    if (k == 53) {                     /* Esc */
        [session cancelSignIn];
        [NSApp terminate:nil];
    } else if ((k == 36 || k == 76) && failedNoServer) {     /* Return / Enter */
        failedNoServer = NO;
        [self show:[NSArray arrayWithObjects:line(@"Connecting…", 48, YES, NO), nil]];
        [session connect];
    } else if (k == 1 && failedNoServer) {                    /* S: forget this sign-in and ask for a new code (the wrong account) */
        failedNoServer = NO;
        NSLog(@"Lumina: signing out from the error screen");
        [session signOut];
        [self show:[NSArray arrayWithObjects:line(@"Connecting…", 48, YES, NO), nil]];
        [session connect];
    }
}

/* ---- input: the Apple Remote and media keys go to whatever is on screen ---- */

- (void)act:(LMAction)a
{
    lastAct = [NSDate timeIntervalSinceReferenceDate];
    if (saver && [saver running]) {          /* a key ends the screensaver, and only that */
        [saver stop];
        [self saverEnded];
        return;
    }
    if (player)
        [player performAction:a];
    else if (userView && ![userView isHidden])
        [userView performAction:a];
    else if (photoView && ![photoView isHidden])
        [photoView performAction:a];
    else if (settingsView && ![settingsView isHidden])
        [settingsView performAction:a];
    else if (entry && ![entry isHidden])          /* the message page sits over the choice page */
        [entry performAction:a];
    else if (choice && ![choice isHidden])
        [choice performAction:a];
    else if ([sidebar isOpen])
        [sidebar performAction:a];
    else if (front && front != screen) {
        if (![(id)front performAction:a] && a == LMActLeft)
            [self edgeLeft];
    }
    else if (a == LMActBack)
        [self key:nil];
}

- (void)remoteAction:(NSNumber *)a
{
    [self act:(LMAction)[a intValue]];
}

- (void)mediaKey:(int)code
{
    /* NX_KEYTYPE_PLAY 16, NEXT 17 / FAST 19, PREVIOUS 18 / REWIND 20 */
    if (code == 16)
        [self act:LMActPlayPause];
    else if (code == 17 || code == 19)
        [self act:LMActNext];
    else if (code == 18 || code == 20)
        [self act:LMActPrevious];
}

- (void)applicationDidBecomeActive:(NSNotification *)n
{
    [[LMRemote shared] setTarget:self];
    [[LMRemote shared] start];          /* only while Lumina is in front */
    if (!LMMouseEnabled())
        [NSCursor setHiddenUntilMouseMoves:YES];
}

- (void)applicationDidResignActive:(NSNotification *)n
{
    [[LMRemote shared] stop];
}

- (void)applicationWillTerminate:(NSNotification *)n
{
    SetSystemUIMode(kUIModeNormal, 0);
    if (hostedRoom)                               /* quitting mid-way: our room ends too */
        NSLog(@"Lumina: Watch Together room %@ %@ at quit", hostedRoom,
              [library deleteTogetherRoom:hostedRoom] ? @"closed" : @"not closed");
}
@end
