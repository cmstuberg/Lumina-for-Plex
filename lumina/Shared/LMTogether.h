/* LMTogether: Watch Together's play-state sync.
 *
 * Plex's Watch Together rooms (together.plex.tv, LMLibrary) each name a Syncplay server
 * (syncplayHost, syncplayPort). Everyone in the room connects to wss://host:port/ws and
 * speaks Syncplay 1.6.4 in JSON: Hello (room, user), List (who's there), Set (ready, the
 * file), State (position, paused, a seek; a ping for the round trip). The server sends
 * State about once a second and each client answers with its own, the way Plex Web 4.163
 * does (read from its public bundle, 2026-12-18): a change of ours goes out with doSeek
 * or a new paused value and the "ignoring on the fly" counters, so nobody bounces back an
 * old state while a change travels.
 *
 * One thread owns the socket (libcurl's WebSocket over our TLS). The player tells it where
 * it is (setPaused:position:ready:, noteSeek, notePlayPause) from the main thread; what
 * others do comes back to the delegate on the main thread. */
#import <Foundation/Foundation.h>

@interface NSObject (LMTogetherDelegate)
/* someone else paused, played or moved: paused (BOOL), position (s, network delay added),
   seek (BOOL: they moved, follow even a small jump), by (their name, or nil: the server) */
- (void)together:(id)t state:(NSDictionary *)s;
- (void)together:(id)t note:(NSString *)what;          /* "Ann joined", "Ann left" */
- (void)togetherClosed:(id)t why:(NSString *)why;      /* the connection ended (not after stop) */
@end

@interface LMTogether : NSObject {
    id        delegate;
    NSString *roomID, *roomTitle, *host, *sourceUri, *userString, *deviceID;
    int       port;
    NSDictionary *names;              /* account id (string) -> name, from the room's users */
    volatile int quit;
    BOOL      started;
    /* the player's side: the main thread writes, the session thread reads (@synchronized) */
    BOOL      paused, ready, foreground, pendingSeek, pendingPlayPause;
    double    position;
    /* the session thread's own */
    int       ignClient, ignServer;
    double    avgRtt, clientRtt, forwardDelay, lastServerRtt, lastLatencyCalc;
    BOOL      fileSent, lastReady, lastReadyKnown;
    void     *curl;
}
/* room: together.plex.tv's room (id, title, sourceUri, syncplayHost, syncplayPort, users) */
- (id)initWithRoom:(NSDictionary *)room accountID:(NSString *)uid deviceID:(NSString *)dev
        deviceName:(NSString *)name delegate:(id)d;
- (void)setDelegate:(id)d;
- (void)start;
- (void)stop;                         /* closes; no callbacks after this */
- (NSString *)roomID;
- (NSString *)title;
- (NSString *)nameFor:(NSString *)accountID;
/* the player, several times a second */
- (void)setPaused:(BOOL)p position:(double)pos ready:(BOOL)r;
- (void)noteSeek;                     /* we moved (by hand): the others follow */
- (void)notePlayPause;                /* we paused or played (by hand) */
@end
