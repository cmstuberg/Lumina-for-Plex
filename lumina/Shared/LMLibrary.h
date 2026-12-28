/* LMLibrary: what Lumina browses. Your own server plus the libraries other people
 * share with you (user, 2026-12-10), each item tied to the server it came from.
 *
 * Network work runs on worker threads; results come back on the main thread.
 *
 *   [lib loadHomeFor:self selector:@selector(home:)]   // home: (NSArray *)rows of LMRow
 */
#import <Foundation/Foundation.h>
#import "PlexKit.h"

@class LMSession;

/* one server Lumina can reach */
@interface LMServer : NSObject {
    NSString *name;
    PKClient *client;
    BOOL      owned;
    NSString *owner;          /* a shared server: its owner's Plex name (plex.tv sourceTitle) */
}
- (id)initWithName:(NSString *)n client:(PKClient *)c owned:(BOOL)o;
- (NSString *)name;
- (PKClient *)client;
- (BOOL)owned;
- (NSString *)owner;
- (void)setOwner:(NSString *)o;
@end

/* one thing on screen: a movie, show, season, episode, photo or a library */
@interface LMEntry : NSObject {
    PKItem   *item;
    LMServer *server;
    BOOL      isLibrary;
}
+ (LMEntry *)entryWithItem:(PKItem *)i server:(LMServer *)s library:(BOOL)lib;
- (PKItem *)item;
- (LMServer *)server;
- (BOOL)isLibrary;
- (NSString *)title;          /* episodes: the show's title */
- (NSString *)subtitle;       /* year, S1 E3, rating, length... */
- (NSString *)posterPath;     /* 2:3 picture: the show's poster for an episode */
- (NSString *)widePath;       /* 16:9 picture: the episode still, a movie's fanart */
- (NSString *)fanartPath;     /* the backdrop: the show's fanart for an episode */
- (double)progress;           /* 0..1 watched of an item in progress, 0 if none */
@end

/* one row on Home */
@interface LMRow : NSObject {
    NSString *title, *identifier;
    NSArray  *entries;
    BOOL      wideCards;      /* 16:9 cards (Continue Watching, On Deck) */
}
+ (LMRow *)rowWithTitle:(NSString *)t identifier:(NSString *)i entries:(NSArray *)e wide:(BOOL)w;
- (NSString *)title;
- (NSString *)identifier;
- (NSArray *)entries;
- (BOOL)isWide;
@end

@interface LMLibrary : NSObject {
    LMSession *session;
    LMServer  *home;          /* your own server */
    NSArray   *shared;        /* LMServers others share with you (found in the background) */
    NSString  *lastError;     /* the last Share/Report failure, for the message on screen */
    NSString  *accountUUID;   /* yours on plex.tv (Report Issue on your own server) */
}
- (id)initWithSession:(LMSession *)s;
- (LMServer *)homeServer;
/* Home's rows: the server's hubs (no music: that's Sonora's), then Libraries (yours and
 * shared ones). Calls back twice: at once with your server's rows, then again when the
 * shared servers have answered (slow ones are skipped). */
- (void)loadHomeFor:(id)target selector:(SEL)sel;
/* a library's Recommended rows (/hubs/sections/N), callback with NSArray of LMRow */
- (void)loadRecommended:(LMEntry *)section for:(id)target selector:(SEL)sel;

/* ---- Plex's online features (slice 8), with the account's (or Home user's) token ----
 * Watchlist and Discover items come from plex.tv; each is matched to your servers by its
 * plex:// id. Callback: NSDictionary rows (LMRow; provider items as LMEntry tied to your
 * server for their pictures, marked "luminaProvider"), local (guid -> LMEntry on a server) */
- (void)loadWatchlistFor:(id)target selector:(SEL)sel;
- (void)loadDiscoverFor:(id)target selector:(SEL)sel;
/* Live TV: rows (What's On Now: airings, each with luminaLiveKey, its channel's stream)
   and channels (NSDictionaries title, key, thumb; every channel of Plex's free lineup) */
- (void)loadLiveFor:(id)target selector:(SEL)sel;
/* Home's social tabs from community.plex.tv: "trending" (Discover's trending rows),
   "activity" (friends' activity), "profile" (your own), "friends" (rows per friend, and
   friends: NSDictionaries username, avatar). Callback like the Watchlist's. */
- (void)loadSocial:(NSString *)tab for:(id)target selector:(SEL)sel;
/* worker threads: the headers plex.tv's own hosts get (the account or Home user token) */
- (NSDictionary *)plexTVHeaders;
/* worker threads: the item on one of your servers (nil if none has it) */
- (LMEntry *)localFor:(NSString *)guid;
/* worker threads: is it on the Watchlist (-1: couldn't tell); add or remove it */
- (int)onWatchlist:(NSString *)guid;
- (BOOL)setWatchlist:(NSString *)guid on:(BOOL)on;
/* ---- Share and Report Issue (community.plex.tv; the requests Plex Web 4.163 sends).
 * Worker threads only. On failure they return nil/NO and -lastError says why. */
- (NSString *)lastError;
/* the item's plex.tv id (from plex://movie/ID; nil for items Plex's agent didn't match) */
- (NSString *)plexIDOf:(LMEntry *)e;
/* a short web link to the item (l.plex.tv/...), for the QR code */
- (NSString *)shareLinkFor:(LMEntry *)e;
/* your Plex friends: NSDictionaries id (their uuid), accountID (NSNumber), username, title; sorted by title */
- (NSArray *)friends;
/* send the item to friends (their ids) with an optional message; post it to your activity */
- (BOOL)sendShare:(LMEntry *)e to:(NSArray *)ids message:(NSString *)m;
- (BOOL)postShare:(LMEntry *)e message:(NSString *)m;
/* who a report about this item goes to (the server's owner): name and uuid, nil if unknown */
- (NSDictionary *)reportRecipientFor:(LMEntry *)e;
- (BOOL)reportIssue:(LMEntry *)e message:(NSString *)m;
/* ---- Watch Together (together.plex.tv rooms; the sync itself is LMTogether) ----
 * Rooms are dictionaries: id, title, sourceUri (server://MACHINE/com.plexapp.plugins.library/
 * library/metadata/KEY), syncplayHost, syncplayPort, users (id, title), startsAt, endsAt. */
- (NSString *)myAccountID;                     /* your numeric plex.tv account id */
- (NSArray *)togetherRooms;                    /* rooms you're in or invited to; nil on failure */
/* a room for this movie or episode with friends (their accountIDs from -friends), nil on failure */
- (NSDictionary *)createTogetherRoom:(LMEntry *)e users:(NSArray *)accountIDs;
- (BOOL)deleteTogetherRoom:(NSString *)roomID;
/* the room's item on one of your servers (nil: you don't have it, lastError says why) */
- (LMEntry *)entryForRoom:(NSDictionary *)room;
/* search every server; callback with an NSDictionary: rows (LMRow), query */
- (void)search:(NSString *)text for:(id)target selector:(SEL)sel;

/* A page of a list (worker thread inside, callback on the main thread with an
 * NSDictionary: entries (LMEntry), start, total, tag). path is the server path, e.g.
 * /library/sections/3/all; query adds sort, filters, type. tag comes back as given. */
- (void)loadPage:(NSString *)path query:(NSDictionary *)query server:(LMServer *)srv
           start:(int)start count:(int)count tag:(id)tag for:(id)target selector:(SEL)sel;
@end
