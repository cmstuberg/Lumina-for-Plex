/* LMSession: the Plex account and the server Lumina plays from.
 *
 * Secrets live in the login Keychain (service = the app's bundle id): the Ed25519
 * device key, the plex.tv token (7 days, refreshed with the key) and the server's own
 * access token (PMS rejects the plex.tv token itself). The server's address and name
 * are in the user defaults.
 *
 * All the network work happens on worker threads; the delegate hears back on the main
 * thread. 10.4-safe.
 */
#import <Foundation/Foundation.h>
#import "PlexKit.h"

@class LMSession;

@protocol LMSessionDelegate
- (void)session:(LMSession *)s showPin:(NSString *)code url:(NSString *)url;
- (void)sessionReady:(LMSession *)s;                       /* signed in, server answers */
- (void)session:(LMSession *)s failed:(NSString *)why needsSignIn:(BOOL)needsSignIn;
@end

@interface LMSession : NSObject {
    id               delegate;
    NSString        *service, *clientID, *version;
    PKAuth          *auth;
    PKClient        *client;
    NSString        *serverName;
    volatile int     cancelPin;
    BOOL             busy;
    double           tokenCheckedAt;   /* when plex.tv last said the token is good */
}
- (id)initWithService:(NSString *)bundleID version:(NSString *)v delegate:(id)d;
- (PKClient *)client;                 /* the server connection (valid after sessionReady) */
- (NSString *)serverName;
- (BOOL)hasAccount;

/* Check the saved account and server; refresh the token, rediscover the server if its
 * address or token changed. sessionReady or failed:needsSignIn:. */
- (void)connect;
/* Start the PIN sign-in: showPin, then (after approval) sessionReady. */
- (void)signIn;
- (void)cancelSignIn;
- (void)signOut;
/* The player's name (X-Plex-Device-Name): the PlayerName default, or "Lumina on <Mac>". */
- (NSString *)deviceName;
- (void)setPlayerName:(NSString *)name;          /* nil or empty: the default */

/* Worker threads only (they wait on the network): */
/* the plex.tv account: username, title, thumb (also kept in the defaults: PlexAccount) */
- (NSDictionary *)fetchAccount;
/* the servers the account can reach (plex.tv resources; its own first), then one's
 * video libraries: NSDictionaries server, title, key (the section), url, token, owned */
- (NSArray *)fetchServers;
- (NSArray *)librariesOn:(NSDictionary *)server;
/* a URL of the server that answers (LAN first, then remote, then relay), or nil */
- (NSString *)reach:(NSArray *)connections token:(NSString *)token;
/* Main thread: play from this library (one of librariesOn:'s); the app then
 * reloads as after sessionReady. */
- (void)useLibrary:(NSDictionary *)lib;

/* ---- Plex Home users (slice 7) ----
 * The account's token stays the one that signed in (refreshed with the device key); a
 * switched-to user's own plex.tv token (plex-user-token) and server token replace it
 * for everything else until switching back. The current user: LMHomeUser (uuid, title,
 * thumb, admin) in the defaults. Worker threads only: */
/* the Home's users: NSDictionaries id, uuid, title, thumb, admin, protected, restricted
   (nil if the account has no Home or plex.tv didn't answer) */
- (NSArray *)fetchHomeUsers;
/* switch to a user (pin: 4 digits, or nil for an unprotected user); nil on success, else
   why not ("That PIN isn't right", ...) */
- (NSString *)switchToUser:(NSDictionary *)user pin:(NSString *)pin;
/* the token plex.tv calls use now: the switched user's, else the account's */
- (NSString *)activeToken;

/* other secrets in the same place (Sonic Sage's API keys: claude-api-key, openai-api-key) */
- (NSString *)secret:(NSString *)account;
- (void)setSecret:(NSString *)value account:(NSString *)account;
- (void)removeSecret:(NSString *)account;
@end
