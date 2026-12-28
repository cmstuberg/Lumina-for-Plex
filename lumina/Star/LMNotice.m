#import "LMNotice.h"
#import "LMDraw.h"
#import <Growl/Growl.h>

NSString *const LMNoteInvite = @"Watch Together invitation";
NSString *const LMNoteUpdate = @"Update available";
NSString *const LMNoteProblem = @"Playback problem";

@interface LMNotice (Growl) <GrowlApplicationBridgeDelegate>
@end

@implementation LMNotice

+ (NSArray *)allTypes
{
    return [NSArray arrayWithObjects:LMNoteInvite, LMNoteUpdate, LMNoteProblem, nil];
}

+ (NSString *)describe:(NSString *)t
{
    if ([t isEqualToString:LMNoteInvite]) return @"A friend invites you to watch together";
    if ([t isEqualToString:LMNoteUpdate]) return @"A new version of Lumina is available";
    if ([t isEqualToString:LMNoteProblem]) return @"A video couldn't play, or the server couldn't be reached";
    return t;
}

+ (NSString *)keyFor:(NSString *)t
{
    if ([t isEqualToString:LMNoteInvite]) return @"LMNotifyInvite";
    if ([t isEqualToString:LMNoteUpdate]) return @"LMNotifyUpdate";
    return @"LMNotifyProblem";
}

+ (BOOL)isEnabled:(NSString *)t
{
    return ![[[NSUserDefaults standardUserDefaults] stringForKey:[self keyFor:t]] isEqual:@"Off"];
}

- (id)initWithDelegate:(id)d
{
    if ((self = [super init])) {
        delegate = d;
        /* register again whenever Growl (re)starts, or it drops our notes */
        [GrowlApplicationBridge setWillRegisterWhenGrowlIsReady:YES];
        [GrowlApplicationBridge setGrowlDelegate:self];
    }
    return self;
}

- (BOOL)isGrowlInstalled { return [GrowlApplicationBridge isGrowlInstalled]; }
- (BOOL)isGrowlRunning { return [GrowlApplicationBridge isGrowlRunning]; }
- (int)posted { return posted; }

- (BOOL)post:(NSString *)type title:(NSString *)title text:(NSString *)text
{
    NSString *to = [[NSUserDefaults standardUserDefaults] stringForKey:@"LMNoticeTo"];
    BOOL growl = [to isEqual:@"Growl"] || [to isEqual:@"Both"], here = ![to isEqual:@"Growl"];
    if (![LMNotice isEnabled:type])
        return NO;
    if (growl && [self isGrowlRunning]) {
        [GrowlApplicationBridge notifyWithTitle:title description:text notificationName:type iconData:nil
                                       priority:[type isEqualToString:LMNoteProblem] ? 1 : 0 isSticky:NO clickContext:nil];
        posted++;
    } else if (growl) {
        here = YES;                              /* Growl isn't running: Lumina says it */
    }
    if (here && [delegate respondsToSelector:@selector(showNoticeTitle:text:)])
        [delegate showNoticeTitle:title text:text];
    return YES;
}

/* ---- GrowlApplicationBridgeDelegate ---- */

- (NSDictionary *)registrationDictionaryForGrowl
{
    NSArray *all = [LMNotice allTypes];
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    unsigned i;
    for (i = 0; i < [all count]; i++)
        [d setObject:[LMNotice describe:[all objectAtIndex:i]] forKey:[all objectAtIndex:i]];
    return [NSDictionary dictionaryWithObjectsAndKeys:all, GROWL_NOTIFICATIONS_ALL, all, GROWL_NOTIFICATIONS_DEFAULT,
            d, GROWL_NOTIFICATIONS_DESCRIPTIONS, nil];
}

- (NSString *)applicationNameForGrowl { return @"Lumina"; }

@end

/* ---- the banner ---- */

#define TOAST_W    620.0
#define TOAST_H    184.0
#define TOAST_SECS 7.0

@implementation LMToastView

- (id)initWithFrame:(NSRect)f
{
    if ((self = [super initWithFrame:f])) {
        k = f.size.height / 1080.0;
        root = [[CALayer layer] retain];
        root.frame = CGRectMake(0, 0, f.size.width, f.size.height);
        panel = [CALayer layer];
        panel.anchorPoint = CGPointMake(0, 0);
        panel.frame = CGRectMake(f.size.width - (TOAST_W + 60) * k, f.size.height - (TOAST_H + 120) * k, TOAST_W * k, TOAST_H * k);   /* under the tabs and the clock */
        panel.backgroundColor = (CGColorRef)[(id)CGColorCreateGenericRGB(0.14, 0.145, 0.17, 0.97) autorelease];
        [root addSublayer:panel];
        bar = [CALayer layer];
        bar.anchorPoint = CGPointMake(0, 0);
        bar.frame = CGRectMake(0, 0, 8 * k, TOAST_H * k);
        bar.backgroundColor = LMAccent();
        [panel addSublayer:bar];
        titleL = LMPillText(30 * k, YES, 0.96);
        titleL.alignmentMode = kCAAlignmentLeft;
        titleL.frame = CGRectMake(30 * k, (TOAST_H - 56) * k, (TOAST_W - 50) * k, 40 * k);
        [panel addSublayer:titleL];
        textL = LMPillText(24 * k, NO, 0.8);
        textL.alignmentMode = kCAAlignmentLeft;
        textL.frame = CGRectMake(30 * k, 14 * k, (TOAST_W - 50) * k, 104 * k);
        textL.wrapped = YES;
        [panel addSublayer:textL];
        [self setLayer:root];
        [self setWantsLayer:YES];
        [self setHidden:YES];
    }
    return self;
}

- (void)dealloc
{
    [root release];
    [super dealloc];
}

/* never in the way: clicks and keys go to what's underneath */
- (NSView *)hitTest:(NSPoint)p { return nil; }
- (BOOL)acceptsFirstResponder { return NO; }

- (void)showTitle:(NSString *)title text:(NSString *)text
{
    int mine = ++generation;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    titleL.string = title ? title : @"";
    textL.string = text ? text : @"";
    [CATransaction commit];
    [self setHidden:NO];                           /* the app puts it above everything first */
    [self performSelector:@selector(timeUp:) withObject:[NSNumber numberWithInt:mine] afterDelay:TOAST_SECS];
}

- (void)timeUp:(NSNumber *)n
{
    if ([n intValue] == generation)
        [self hideToast];
}

- (void)hideToast
{
    generation++;
    [self setHidden:YES];
}

@end
