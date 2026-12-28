/* LMNotice: Lumina's notices (user, 2026-12-28): a Watch Together invitation, an update
 * available, a playback problem. Each type can be switched off on its own (Settings >
 * Notifications), and the notices go to Lumina itself (a banner while you browse, a line
 * in the player while a video plays), to Growl (Growl.framework in the app; Growl 1.2.x on
 * 10.5, which Poke also uses), or both. "Growl" falls back to Lumina's own notice when Growl
 * isn't running, so one is never lost. Main thread only; manual retain/release.
 *
 *   LMNoticeTo  "Lumina" (default) | "Growl" | "Both"
 *   LMNotifyInvite / LMNotifyUpdate / LMNotifyProblem  "On" (default) | "Off"
 *
 * The banner (LMToastView) sits above every screen but never takes a click or a key. */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>

extern NSString *const LMNoteInvite;     /* Watch Together invitation */
extern NSString *const LMNoteUpdate;     /* Update available */
extern NSString *const LMNoteProblem;    /* Playback problem */

@interface NSObject (LMNoticeDelegate)
/* the in-Lumina side of a notice (a banner, or the player's line) */
- (void)showNoticeTitle:(NSString *)title text:(NSString *)text;
@end

@interface LMNotice : NSObject {
    id  delegate;
    int posted;                          /* notes handed to Growl (tests) */
}
+ (NSArray *)allTypes;
+ (NSString *)describe:(NSString *)type;
+ (NSString *)keyFor:(NSString *)type;   /* its defaults key */
+ (BOOL)isEnabled:(NSString *)type;
- (id)initWithDelegate:(id)d;
- (BOOL)isGrowlInstalled;
- (BOOL)isGrowlRunning;
/* YES when something was shown (NO: the type is switched off) */
- (BOOL)post:(NSString *)type title:(NSString *)title text:(NSString *)text;
- (int)posted;
@end

/* the banner: top right, about 7 seconds, one at a time. The app adds it to its window's
   content view, last, before each -showTitle:text: (it must be above whatever opened). */
@interface LMToastView : NSView {
    CALayer     *root, *panel, *bar;
    CATextLayer *titleL, *textL;
    double       k;
    int          generation;
}
- (void)showTitle:(NSString *)title text:(NSString *)text;
- (void)hideToast;
@end
