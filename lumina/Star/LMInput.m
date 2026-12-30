#import "LMInput.h"
#include <IOKit/IOKitLib.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/hid/IOHIDLib.h>
#include <IOKit/hid/IOHIDKeys.h>

LMAction LMActionForKey(NSEvent *e)
{
    NSString *c = [e charactersIgnoringModifiers];
    switch ([e keyCode]) {
    case 126: return LMActUp;
    case 125: return LMActDown;
    case 123: return LMActLeft;
    case 124: return LMActRight;
    case 36: case 76: return LMActSelect;          /* Return, Enter */
    case 53: case 51: return LMActBack;            /* Esc, Delete */
    case 49: return LMActPlayPause;                /* space */
    case 48: return LMActMenu;                     /* Tab */
    }
    if ([c isEqualToString:@"m"])
        return LMActMenu;
    return LMActNone;
}

NSString *LMSkin(void)
{
    NSString *s = [[NSUserDefaults standardUserDefaults] stringForKey:@"LMSkin"];
    return [[s lowercaseString] isEqual:@"desktop"] ? @"desktop" : @"htpc";
}

BOOL LMMouseEnabled(void)
{
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([LMSkin() isEqual:@"htpc"])               /* off unless turned on in Settings */
        return [ud boolForKey:@"LMMouseEnabled"];
    return [ud objectForKey:@"LMMouseEnabled"] ? [ud boolForKey:@"LMMouseEnabled"] : YES;
}

/* ---- the Apple Remote ----
 * The IR receiver is the HID device AppleIRController. A button press arrives as a burst
 * of element cookies; the burst (as "c_c_c_") names the button. Mac OS X 10.4 and 10.5
 * use different numbers: both tables are here. A burst not in them is logged, so a new
 * mapping can be read from the log (Lumina.log: "remote: unknown ..."). */

static LMRemote *sharedRemote;

static void remoteCallback(void *target, IOReturn result, void *refcon, void *sender);

@implementation LMRemote

+ (LMRemote *)shared
{
    if (!sharedRemote)
        sharedRemote = [[LMRemote alloc] init];
    return sharedRemote;
}

- (id)init
{
    if ((self = [super init])) {
        NSNumber *up = [NSNumber numberWithInt:LMActUp], *down = [NSNumber numberWithInt:LMActDown],
                 *left = [NSNumber numberWithInt:LMActLeft], *right = [NSNumber numberWithInt:LMActRight],
                 *sel = [NSNumber numberWithInt:LMActSelect], *back = [NSNumber numberWithInt:LMActBack],
                 *pp = [NSNumber numberWithInt:LMActPlayPause], *menu = [NSNumber numberWithInt:LMActMenu];
        seq = [[NSMutableString alloc] init];
        table = [[NSDictionary alloc] initWithObjectsAndKeys:
                 /* Mac OS X 10.5 */
                 up, @"31_29_28_19_18_", down, @"31_29_28_20_18_",
                 left, @"31_29_28_16_18_", right, @"31_29_28_17_18_",
                 sel, @"31_29_28_23_18_", back, @"31_29_28_22_18_",
                 pp, @"35_31_29_28_18_35_31_29_28_18_", menu, @"31_29_28_18_31_29_28_18_",
                 left, @"31_29_28_13_6_5_18_31_29_28_13_6_5_18_", right, @"31_29_28_14_6_5_18_31_29_28_14_6_5_18_",
                 /* Mac OS X 10.4 */
                 up, @"14_12_11_6_", down, @"14_13_11_6_",
                 left, @"14_9_11_6_", right, @"14_10_11_6_",
                 sel, @"14_8_11_6_", back, @"14_7_6_14_7_6_",
                 nil];
    }
    return self;
}

- (BOOL)open
{
    io_service_t dev;
    IOCFPlugInInterface **plugin = NULL;
    SInt32 score = 0;
    IOHIDDeviceInterface122 **h = NULL;      /* 122: has copyMatchingElements */
    IOHIDQueueInterface **q;
    CFArrayRef elements = NULL;
    CFRunLoopSourceRef src = NULL;
    CFIndex i;
    if (hid)
        return YES;
    dev = IOServiceGetMatchingService(kIOMasterPortDefault, IOServiceMatching("AppleIRController"));
    if (!dev)
        return NO;
    if (IOCreatePlugInInterfaceForService(dev, kIOHIDDeviceUserClientTypeID, kIOCFPlugInInterfaceID, &plugin, &score) != kIOReturnSuccess) {
        IOObjectRelease(dev);
        return NO;
    }
    (*plugin)->QueryInterface(plugin, CFUUIDGetUUIDBytes(kIOHIDDeviceInterfaceID122), (LPVOID)&h);
    (*plugin)->Release(plugin);
    IOObjectRelease(dev);
    if (!h)
        return NO;
    /* exclusively: Front Row and the system don't react to the buttons while we have them */
    if ((*h)->open(h, kIOHIDOptionsTypeSeizeDevice) != kIOReturnSuccess &&
        (*h)->open(h, 0) != kIOReturnSuccess) {
        (*h)->Release(h);
        return NO;
    }
    q = (*h)->allocQueue((IOHIDDeviceInterface **)h);
    if (!q || (*q)->create(q, 0, 32) != kIOReturnSuccess) {
        (*h)->close(h);
        (*h)->Release(h);
        return NO;
    }
    if ((*h)->copyMatchingElements(h, NULL, &elements) == kIOReturnSuccess && elements) {
        for (i = 0; i < CFArrayGetCount(elements); i++) {
            CFDictionaryRef el = CFArrayGetValueAtIndex(elements, i);
            CFNumberRef n = CFDictionaryGetValue(el, CFSTR(kIOHIDElementCookieKey));
            long cookie;
            if (n && CFNumberGetValue(n, kCFNumberLongType, &cookie))
                (*q)->addElement(q, (IOHIDElementCookie)cookie, 0);
        }
        CFRelease(elements);
    }
    (*q)->createAsyncEventSource(q, &src);
    (*q)->setEventCallout(q, remoteCallback, self, NULL);
    if (src)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), src, kCFRunLoopDefaultMode);
    (*q)->start(q);
    hid = h;
    queue = q;
    NSLog(@"Lumina: Apple Remote receiver found");
    return YES;
}

- (BOOL)present
{
    io_service_t dev = IOServiceGetMatchingService(kIOMasterPortDefault, IOServiceMatching("AppleIRController"));
    if (dev)
        IOObjectRelease(dev);
    return dev != 0;
}

- (void)setTarget:(id)t { target = t; }
- (void)start { [self open]; }

- (void)stop
{
    IOHIDQueueInterface **q = queue;
    IOHIDDeviceInterface122 **h = hid;
    if (q) {
        (*q)->stop(q);
        (*q)->dispose(q);
        (*q)->Release(q);
    }
    if (h) {
        (*h)->close(h);
        (*h)->Release(h);
    }
    queue = hid = NULL;
}

- (void)readQueue
{
    IOHIDQueueInterface **q = queue;
    IOHIDEventStruct ev;
    AbsoluteTime zero = { 0, 0 };
    NSNumber *a;
    if (!q)
        return;
    [seq setString:@""];
    while ((*q)->getNextEvent(q, &ev, zero, 0) == kIOReturnSuccess)
        [seq appendFormat:@"%d_", (int)ev.elementCookie];
    if (![seq length])
        return;
    a = [table objectForKey:seq];
    if (a)
        [target performSelector:@selector(remoteAction:) withObject:a];
    else
        NSLog(@"Lumina: remote: unknown %@", seq);
}
@end

static void remoteCallback(void *target, IOReturn result, void *refcon, void *sender)
{
    [(LMRemote *)target readQueue];
}
