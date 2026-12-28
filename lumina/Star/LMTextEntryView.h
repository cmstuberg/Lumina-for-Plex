/* LMTextEntryView: a full-screen "write a message" page for the remote: a title, a line
 * saying where the message goes, the message itself (wrapped), an on-screen keyboard with
 * letters, digits and punctuation (Shift, Space, Delete, Clear) and a Send / Cancel row.
 * A real keyboard types straight into the message (Backspace deletes). Used by Share
 * (Send to Friends, Post to Activity) and Report Issue. Esc / Back cancels.
 *
 *   [entry showTitle:@"Report Issue" subtitle:@"Goes to you, the server's owner" text:@""
 *          send:@"Send Report" allowEmpty:NO target:self sent:@selector(reportText:)
 *          cancelled:@selector(entryCancelled)];
 *   ... reportText: gets the NSString; call -setBusy:note: while it goes out, then hide. */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import "LMInput.h"

@interface LMTextEntryView : NSView {
    CALayer         *root, *fieldBg, *keyHighlight;
    CATextLayer     *titleL, *subL, *textL, *noteL, *countL;
    NSMutableArray  *keyLayers;       /* one CATextLayer per key, row by row */
    NSMutableString *text;
    NSString        *sendLabel;
    id               target;
    SEL              sent, cancelled;
    int              kr, kc;          /* focused key: row, key in that row */
    BOOL             shift, allowEmpty, busy;
    double           k;
}
- (void)showTitle:(NSString *)title subtitle:(NSString *)sub text:(NSString *)initial
             send:(NSString *)label allowEmpty:(BOOL)empty
           target:(id)t sent:(SEL)s cancelled:(SEL)x;
/* while the message goes out: keys ignored, the note shows (nil clears it) */
- (void)setBusy:(BOOL)b note:(NSString *)note;
- (NSString *)text;
- (void)typeText:(NSString *)s;          /* as if typed (test scripts) */
- (BOOL)performAction:(LMAction)a;
@end
