#import "LMTogether.h"
#import "PKJSON.h"
#include <curl/curl.h>
#include <sys/select.h>
#include "ppctls.h"

#define SYNCPLAY_VERSION @"1.6.4"      /* what Plex Web 4.163 says in its Hello */

static NSString *str(id v)
{
    if ([v isKindOfClass:[NSString class]])
        return v;
    if ([v isKindOfClass:[NSNumber class]])
        return [v stringValue];
    return nil;
}

static double num(id v)
{
    return [v isKindOfClass:[NSNumber class]] ? [v doubleValue] : 0;
}

static id yesno(BOOL b)
{
    return b ? (id)kCFBooleanTrue : (id)kCFBooleanFalse;
}

static double now(void)
{
    return CFAbsoluteTimeGetCurrent();
}

/* a Syncplay username is Plex's user as JSON, with underscores the server adds to tell
   two of the same apart */
static NSDictionary *userOf(id s)
{
    NSString *u = str(s);
    id j;
    while ([u hasSuffix:@"_"])
        u = [u substringToIndex:[u length] - 1];
    j = u ? PKObjectFromJSONData([u dataUsingEncoding:NSUTF8StringEncoding]) : nil;
    return [j isKindOfClass:[NSDictionary class]] ? j : nil;
}

@interface LMTogether (Session)
- (void)run:(id)unused;
- (BOOL)send:(NSDictionary *)m;
- (void)handle:(NSDictionary *)m;
- (void)deliver:(NSArray *)a;
@end

@implementation LMTogether

- (id)initWithRoom:(NSDictionary *)room accountID:(NSString *)uid deviceID:(NSString *)dev
        deviceName:(NSString *)name delegate:(id)d
{
    if ((self = [super init])) {
        NSMutableDictionary *n = [NSMutableDictionary dictionary];
        NSEnumerator *en = [[room objectForKey:@"users"] isKindOfClass:[NSArray class]] ? [[room objectForKey:@"users"] objectEnumerator] : nil;
        NSDictionary *u, *me;
        roomID = [str([room objectForKey:@"id"]) copy];
        roomTitle = [str([room objectForKey:@"title"]) copy];
        host = [str([room objectForKey:@"syncplayHost"]) copy];
        port = (int)num([room objectForKey:@"syncplayPort"]);
        sourceUri = [str([room objectForKey:@"sourceUri"]) copy];
        deviceID = [dev copy];
        while ((u = [en nextObject]))
            if ([u isKindOfClass:[NSDictionary class]] && str([u objectForKey:@"id"]) && str([u objectForKey:@"title"]))
                [n setObject:str([u objectForKey:@"title"]) forKey:str([u objectForKey:@"id"])];
        names = [n copy];
        me = [NSDictionary dictionaryWithObjectsAndKeys:dev ? dev : @"", @"deviceIdentifier",
              name ? name : @"Lumina", @"deviceName", uid ? uid : @"0", @"userID", nil];
        userString = [[[[NSString alloc] initWithData:PKJSONDataFromObject(me) encoding:NSUTF8StringEncoding] autorelease] copy];
        delegate = d;
        paused = YES;
        if (!roomID || !host || port <= 0 || !sourceUri) {
            [self release];
            return nil;
        }
    }
    return self;
}

- (void)dealloc
{
    [roomID release]; [roomTitle release]; [host release]; [sourceUri release];
    [userString release]; [deviceID release]; [names release];
    [super dealloc];
}

- (void)setDelegate:(id)d
{
    @synchronized (self) { delegate = d; }
}

- (NSString *)roomID { return roomID; }
- (NSString *)title { return roomTitle; }

- (NSString *)nameFor:(NSString *)accountID
{
    return accountID ? [names objectForKey:accountID] : nil;
}

- (void)start
{
    if (started)
        return;
    started = YES;
    [NSThread detachNewThreadSelector:@selector(run:) toTarget:[self retain] withObject:nil];   /* the thread keeps us */
}

- (void)stop
{
    @synchronized (self) {
        quit = 1;
        delegate = nil;
    }
}

- (void)setPaused:(BOOL)p position:(double)pos ready:(BOOL)r
{
    @synchronized (self) {
        paused = p;
        position = pos;
        ready = r;
        if (r)
            foreground = YES;          /* playing (or paused) in the player: our state counts */
    }
}

- (void)noteSeek
{
    @synchronized (self) { pendingSeek = YES; }
}

- (void)notePlayPause
{
    @synchronized (self) { pendingPlayPause = YES; }
}

/* ---- the session thread ---- */

- (void)deliver:(NSArray *)a          /* main thread: what, argument */
{
    id d;
    NSString *what = [a objectAtIndex:0];
    @synchronized (self) { d = [[delegate retain] autorelease]; }
    if (!d)
        return;
    if ([what isEqual:@"state"] && [d respondsToSelector:@selector(together:state:)])
        [d together:self state:[a objectAtIndex:1]];
    else if ([what isEqual:@"note"] && [d respondsToSelector:@selector(together:note:)])
        [d together:self note:[a objectAtIndex:1]];
    else if ([what isEqual:@"closed"] && [d respondsToSelector:@selector(togetherClosed:why:)])
        [d togetherClosed:self why:[a objectAtIndex:1]];
}

- (void)post:(NSString *)what arg:(id)arg
{
    [self performSelectorOnMainThread:@selector(deliver:) withObject:[NSArray arrayWithObjects:what, arg, nil] waitUntilDone:NO];
}

static void waitSocket(CURL *h, BOOL write, double seconds)
{
    curl_socket_t s = CURL_SOCKET_BAD;
    fd_set fs;
    struct timeval tv;
    curl_easy_getinfo(h, CURLINFO_ACTIVESOCKET, &s);
    if (s == CURL_SOCKET_BAD) {
        usleep((useconds_t)(seconds * 1e6));
        return;
    }
    FD_ZERO(&fs);
    FD_SET(s, &fs);
    tv.tv_sec = (long)seconds;
    tv.tv_usec = (long)((seconds - (long)seconds) * 1e6);
    select((int)s + 1, write ? NULL : &fs, write ? &fs : NULL, NULL, &tv);
}

- (BOOL)send:(NSDictionary *)m
{
    CURL *h = curl;
    NSData *d = PKJSONDataFromObject(m);
    const char *p = [d bytes];
    size_t left = [d length], sent;
    int tries = 0;
    while (left > 0 && !quit) {
        CURLcode rc = curl_ws_send(h, p, left, &sent, 0, CURLWS_TEXT);
        if (rc == CURLE_AGAIN) {
            if (++tries > 50)
                return NO;
            waitSocket(h, YES, 0.1);
            continue;
        }
        if (rc != CURLE_OK)
            return NO;
        p += sent;
        left -= sent;
    }
    return YES;
}

- (void)run:(id)unused
{
    NSAutoreleasePool *outer = [[NSAutoreleasePool alloc] init];
    NSString *why = nil;
    NSMutableData *msg = [NSMutableData data];
    char *buf = malloc(65536);
    CURL *h;
    ppctls_global_init();
    h = curl_easy_init();
    curl = h;
    if (h) {
        ppctls_curl_setup(h);
        const char *url = [[NSString stringWithFormat:@"wss://%@:%d/ws", host, port] UTF8String];
        curl_easy_setopt(h, CURLOPT_URL, url);
        curl_easy_setopt(h, CURLOPT_CONNECT_ONLY, 2L);      /* the WebSocket upgrade, then ours */
        curl_easy_setopt(h, CURLOPT_CONNECTTIMEOUT, 30L);
        curl_easy_setopt(h, CURLOPT_SSL_EC_CURVES, "X25519:P-256:X25519MLKEM768:P-384");   /* as PKHTTP */
    }
    if (!h || curl_easy_perform(h) != CURLE_OK) {
        NSLog(@"Lumina: Watch Together: can't reach %@:%d", host, port);
        why = @"Couldn't reach Watch Together";
    } else {
        NSLog(@"Lumina: Watch Together: connected to room %@", roomID);
        if (![self send:[NSDictionary dictionaryWithObject:
                         [NSDictionary dictionaryWithObjectsAndKeys:[NSDictionary dictionaryWithObject:roomID forKey:@"name"], @"room",
                          userString, @"username", SYNCPLAY_VERSION, @"version", nil] forKey:@"Hello"]])
            why = @"Lost the Watch Together connection";
    }
    while (!why && !quit) {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        size_t n = 0;
        const struct curl_ws_frame *meta = NULL;
        CURLcode rc = curl_ws_recv(h, buf, 65536, &n, &meta);
        if (rc == CURLE_AGAIN) {
            waitSocket(h, NO, 0.3);
        } else if (rc != CURLE_OK) {
            NSLog(@"Lumina: Watch Together: receive failed (%d)", (int)rc);
            why = @"Lost the Watch Together connection";
        } else if (meta && (meta->flags & CURLWS_CLOSE)) {
            why = @"The Watch Together room has closed";
        } else if (meta && (meta->flags & (CURLWS_TEXT | CURLWS_BINARY | CURLWS_CONT))) {
            [msg appendBytes:buf length:n];
            if (meta->bytesleft == 0 && !(meta->flags & CURLWS_CONT)) {
                /* one message, or a few on lines of their own (Syncplay's own framing) */
                NSString *all = [[[NSString alloc] initWithData:msg encoding:NSUTF8StringEncoding] autorelease];
                NSEnumerator *en = [[all componentsSeparatedByString:@"\n"] objectEnumerator];
                NSString *line;
                [msg setLength:0];
                while ((line = [en nextObject]) && !quit) {
                    id j;
                    line = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                    if (![line length])
                        continue;
                    j = PKObjectFromJSONData([line dataUsingEncoding:NSUTF8StringEncoding]);
                    if ([j isKindOfClass:[NSDictionary class]]) {
                        if ([j objectForKey:@"Error"]) {
                            id e = [j objectForKey:@"Error"];
                            NSLog(@"Lumina: Watch Together: server error %@", e);
                            why = [e isKindOfClass:[NSDictionary class]] && str([e objectForKey:@"message"])
                                  ? str([e objectForKey:@"message"]) : @"Watch Together refused the connection";
                            break;
                        }
                        [self handle:j];
                    }
                }
            }
        }
        [pool release];
    }
    if (h)
        curl_easy_cleanup(h);
    curl = NULL;
    free(buf);
    if (!quit) {
        NSLog(@"Lumina: Watch Together closed: %@", why);
        [self post:@"closed" arg:why ? why : @"Watch Together ended"];
    }
    [outer release];
    [self release];
}

- (NSString *)nameOf:(NSDictionary *)u
{
    NSString *n = [names objectForKey:str([u objectForKey:@"userID"]) ? str([u objectForKey:@"userID"]) : @""];
    return n ? n : (str([u objectForKey:@"deviceName"]) ? str([u objectForKey:@"deviceName"]) : @"Someone");
}

- (BOOL)isMe:(NSDictionary *)u
{
    return [str([u objectForKey:@"deviceIdentifier"]) isEqual:deviceID];
}

- (void)handle:(NSDictionary *)m
{
    if ([m objectForKey:@"Hello"]) {             /* in: ask who's here */
        [self send:[NSDictionary dictionaryWithObject:[NSDictionary dictionary] forKey:@"List"]];
        return;
    }
    if ([[m objectForKey:@"List"] isKindOfClass:[NSDictionary class]]) {
        NSDictionary *room = [[m objectForKey:@"List"] objectForKey:roomID];
        NSMutableArray *who = [NSMutableArray array];
        NSEnumerator *en = [room isKindOfClass:[NSDictionary class]] ? [room keyEnumerator] : nil;
        NSString *k;
        while ((k = [en nextObject])) {
            NSDictionary *u = userOf(k);
            if (u && ![self isMe:u] && ![who containsObject:[self nameOf:u]])
                [who addObject:[self nameOf:u]];
        }
        [self post:@"note" arg:[who count] ? [NSString stringWithFormat:@"Watching with %@", [who componentsJoinedByString:@", "]]
                                           : @"Waiting for your friends to join"];
        return;
    }
    if ([[m objectForKey:@"Set"] isKindOfClass:[NSDictionary class]]) {
        NSDictionary *s = [m objectForKey:@"Set"], *uset = [s objectForKey:@"user"];
        if ([uset isKindOfClass:[NSDictionary class]] && [uset count]) {
            NSString *k = [[uset allKeys] objectAtIndex:0];
            NSDictionary *v = [uset objectForKey:k], *ev, *u = userOf(k);
            if (![v isKindOfClass:[NSDictionary class]] || !u || [self isMe:u])
                return;
            if (![[[v objectForKey:@"room"] objectForKey:@"name"] isEqual:roomID])
                return;
            ev = [v objectForKey:@"event"];
            if ([ev isKindOfClass:[NSDictionary class]] && [[ev objectForKey:@"joined"] boolValue])
                [self post:@"note" arg:[NSString stringWithFormat:@"%@ joined", [self nameOf:u]]];
            else if ([ev isKindOfClass:[NSDictionary class]] && [[ev objectForKey:@"left"] boolValue])
                [self post:@"note" arg:[NSString stringWithFormat:@"%@ left", [self nameOf:u]]];
        }
        return;
    }
    if ([[m objectForKey:@"State"] isKindOfClass:[NSDictionary class]]) {
        NSDictionary *st = [m objectForKey:@"State"], *ping = [st objectForKey:@"ping"], *ps = [st objectForKey:@"playstate"];
        NSDictionary *ign = [st objectForKey:@"ignoringOnTheFly"], *by;
        BOOL P, R, F, PS, PP, echo, rPaused;
        double pos, rPos, t = now();
        int msgClient;
        NSDictionary *mine;
        if (![ps isKindOfClass:[NSDictionary class]])
            return;
        rPaused = [[ps objectForKey:@"paused"] boolValue];
        rPos = num([ps objectForKey:@"position"]);
        /* the round trip (Plex Web's ping helper) */
        if ([ping isKindOfClass:[NSDictionary class]]) {
            double srv = num([ping objectForKey:@"serverRtt"]);
            lastServerRtt = srv;
            lastLatencyCalc = num([ping objectForKey:@"latencyCalculation"]);
            if ([[ping objectForKey:@"clientLatencyCalculation"] isKindOfClass:[NSNumber class]]) {
                clientRtt = t - num([ping objectForKey:@"clientLatencyCalculation"]);
                if (clientRtt >= 0 && srv >= 0) {
                    if (avgRtt == 0)
                        avgRtt = srv;
                    avgRtt = 0.85 * avgRtt + clientRtt * 0.15;
                    forwardDelay = avgRtt / 2;
                    if (srv < clientRtt)
                        forwardDelay += clientRtt - srv;
                }
            }
        }
        @synchronized (self) {
            P = paused; pos = position; R = ready; F = foreground; PS = pendingSeek; PP = pendingPlayPause;
            pendingSeek = pendingPlayPause = NO;
        }
        /* ignoring on the fly: while a change of ours travels, don't take the old state back */
        msgClient = [ign isKindOfClass:[NSDictionary class]] && num([ign objectForKey:@"client"]) > 0 ? (int)num([ign objectForKey:@"client"]) : 0;
        ignServer = [ign isKindOfClass:[NSDictionary class]] && num([ign objectForKey:@"server"]) > 0 ? (int)num([ign objectForKey:@"server"]) : 0;
        echo = !F || ignServer > 0;
        if (echo || msgClient == ignClient)
            ignClient = 0;
        if (!echo && (PP || PS))
            ignClient++;
        /* someone else's state: to the player */
        by = userOf([ps objectForKey:@"setBy"]);
        if (!(by && [self isMe:by]) && ignClient == 0) {
            NSMutableDictionary *s = [NSMutableDictionary dictionaryWithObjectsAndKeys:
                                      [NSNumber numberWithBool:rPaused], @"paused",
                                      [NSNumber numberWithDouble:rPos + (rPaused ? 0 : forwardDelay)], @"position",
                                      [NSNumber numberWithBool:[[ps objectForKey:@"doSeek"] boolValue]], @"seek", nil];
            if (by)
                [s setObject:[self nameOf:by] forKey:@"by"];
            [self post:@"state" arg:s];
        }
        /* ours back */
        mine = echo ? [NSDictionary dictionaryWithObjectsAndKeys:yesno(NO), @"doSeek", yesno(rPaused), @"paused",
                       [NSNumber numberWithDouble:rPos], @"position", [NSNull null], @"setBy", nil]
                    : [NSDictionary dictionaryWithObjectsAndKeys:yesno(PS), @"doSeek", yesno(P), @"paused",
                       [NSNumber numberWithDouble:pos], @"position", [NSNull null], @"setBy", nil];
        [self send:[NSDictionary dictionaryWithObject:[NSDictionary dictionaryWithObjectsAndKeys:
            [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithDouble:now()], @"clientLatencyCalculation",
             [NSNumber numberWithDouble:clientRtt], @"clientRtt", [NSNumber numberWithDouble:lastServerRtt], @"serverRtt",
             [NSNumber numberWithDouble:lastLatencyCalc], @"latencyCalculation", nil], @"ping",
            mine, @"playstate",
            [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:ignClient], @"client",
             [NSNumber numberWithInt:ignServer], @"server", nil], @"ignoringOnTheFly", nil] forKey:@"State"]];
        if (!fileSent) {                           /* what we're playing (no ads in Lumina) */
            NSDictionary *f = [NSDictionary dictionaryWithObjectsAndKeys:
                               [NSDictionary dictionaryWithObject:yesno(NO) forKey:@"playing"], @"ads", sourceUri, @"uri", nil];
            NSString *name = [[[NSString alloc] initWithData:PKJSONDataFromObject(f) encoding:NSUTF8StringEncoding] autorelease];
            fileSent = [self send:[NSDictionary dictionaryWithObject:
                                   [NSDictionary dictionaryWithObject:[NSDictionary dictionaryWithObject:name forKey:@"name"] forKey:@"file"]
                                                                       forKey:@"Set"]];
        }
        if (!lastReadyKnown || lastReady != R) {
            lastReadyKnown = YES;
            lastReady = R;
            [self send:[NSDictionary dictionaryWithObject:
                        [NSDictionary dictionaryWithObject:[NSDictionary dictionaryWithObject:yesno(R) forKey:@"isReady"] forKey:@"ready"]
                                                    forKey:@"Set"]];
        }
    }
}

@end
