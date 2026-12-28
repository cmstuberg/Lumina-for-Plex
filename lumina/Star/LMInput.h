/* LMInput: every way of driving Lumina comes down to these actions (user, 2026-12-10:
 * Apple Remote, USB/IR media remotes, keyboard, and the mouse, which can be turned off).
 *
 *   keyboard   arrows, Return/Enter (select), Esc/Delete (back), space (play/pause),
 *              Tab (menu); media keys F7-F9 (previous, play/pause, next)
 *   USB remote most act as a keyboard plus media keys: the same as above
 *   Apple Remote the IR receiver in the iMac G5 (LMRemote): +/- up/down, |<< >>| left/right,
 *              play select (hold: play/pause), menu back (hold: menu)
 *   mouse      handled by each view: hover focuses, click selects (LMMouseEnabled default) */
#import <Cocoa/Cocoa.h>

typedef enum {
    LMActNone = 0,
    LMActUp, LMActDown, LMActLeft, LMActRight,
    LMActSelect, LMActBack, LMActPlayPause, LMActMenu,
    LMActNext, LMActPrevious
} LMAction;

/* the keyboard's action for a key event (LMActNone if it isn't one of ours) */
LMAction LMActionForKey(NSEvent *e);

/* the skin (user, 2026-12-11): "htpc" (keyboard and remote, Plex HTPC's look; the default)
   or "desktop" (mouse-friendly, like Plex Web; to come). defaults: LMSkin */
NSString *LMSkin(void);
/* is mouse control on? LMMouseEnabled: HTPC skin off unless set (Settings), Desktop on unless set */
BOOL LMMouseEnabled(void);

@interface NSObject (LMActionTarget)
- (BOOL)performAction:(LMAction)a;     /* YES if the view used it */
@end

/* The Apple Remote through the iMac G5's IR receiver (IOKit HID, taken exclusively while
 * Lumina is in front so Front Row doesn't react too). Does nothing on Macs without one. */
@interface LMRemote : NSObject {
    void *hid;                 /* IOHIDDeviceInterface ** */
    void *queue;               /* IOHIDQueueInterface ** */
    NSMutableString *seq;      /* cookies of the event being read */
    NSDictionary *table;       /* cookie sequence -> action */
    id    target;
}
+ (LMRemote *)shared;
- (BOOL)present;               /* is there a receiver? */
- (void)setTarget:(id)t;       /* gets -remoteAction:(NSNumber *) on the main thread */
- (void)start;                 /* when Lumina comes to the front */
- (void)stop;                  /* when it goes to the back */
@end
