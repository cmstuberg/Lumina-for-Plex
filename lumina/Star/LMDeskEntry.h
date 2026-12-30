/* LMDeskEntry: the Desktop skin's "write a message" dialog (Share's Send to Friends and Post
 * to Activity, Report Issue): a card over the dimmed page with a title, the line saying where
 * it goes, a text area you type into (the keyboard types straight in, Backspace deletes, Return
 * is a new line, Cmd-Return sends), a count, and Send / Cancel buttons you click. Same API as
 * LMTextEntryView, so the controller uses either. */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import "LMInput.h"

@interface LMDeskEntry : NSView {
    CALayer         *root, *card, *field, *caret, *sendBg, *cancelBg, *closeBtn;
    CATextLayer     *titleL, *subL, *textL, *countL, *noteL, *sendT, *cancelT;
    NSMutableString *text;
    NSString        *sendLabel;
    NSTrackingArea  *tracking;
    id               target;
    SEL              sent, cancelled;
    BOOL             allowEmpty, busy;
    int              hot, downKind;
}
- (void)showTitle:(NSString *)title subtitle:(NSString *)sub text:(NSString *)initial
             send:(NSString *)label allowEmpty:(BOOL)empty
           target:(id)t sent:(SEL)s cancelled:(SEL)x;
- (void)setBusy:(BOOL)b note:(NSString *)note;
- (NSString *)text;
- (void)typeText:(NSString *)s;
- (BOOL)performAction:(LMAction)a;
@end
