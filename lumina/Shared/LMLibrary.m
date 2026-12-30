#import "LMLibrary.h"
#import "LMSession.h"

static NSString *str(id v) { return [v isKindOfClass:[NSString class]] ? v : ([v respondsToSelector:@selector(stringValue)] ? [v stringValue] : nil); }

@implementation LMServer
- (id)initWithName:(NSString *)n client:(PKClient *)c owned:(BOOL)o
{
    if ((self = [super init])) {
        name = [n copy];
        client = [c retain];
        owned = o;
    }
    return self;
}
- (void)dealloc { [name release]; [client release]; [owner release]; [super dealloc]; }
- (NSString *)name { return name; }
- (PKClient *)client { return client; }
- (BOOL)owned { return owned; }
- (NSString *)owner { return owner; }
- (void)setOwner:(NSString *)o { [owner autorelease]; owner = [o copy]; }
@end

@implementation LMEntry
+ (LMEntry *)entryWithItem:(PKItem *)i server:(LMServer *)s library:(BOOL)lib
{
    LMEntry *e = [[[LMEntry alloc] init] autorelease];
    e->item = [i retain];
    e->server = [s retain];
    e->isLibrary = lib;
    return e;
}
- (void)dealloc { [item release]; [server release]; [super dealloc]; }
- (PKItem *)item { return item; }
- (LMServer *)server { return server; }
- (BOOL)isLibrary { return isLibrary; }
- (NSString *)type { return [item typeName]; }

- (NSString *)title
{
    if ([[self type] isEqual:@"episode"] && [item grandparentTitle])
        return [item grandparentTitle];
    if ([[self type] isEqual:@"season"] && [item parentTitle])
        return [item parentTitle];
    return [item title] ? [item title] : @"";
}

- (NSString *)subtitle
{
    NSMutableArray *a = [NSMutableArray array];
    NSString *t = [self type];
    int mins = (int)([item number:@"duration"] / 60000.0 + 0.5);
    if (isLibrary) {
        if (![server owned])
            [a addObject:[server name]];
        return [a componentsJoinedByString:@"  ·  "];
    }
    if ([t isEqual:@"episode"]) {
        [a addObject:[NSString stringWithFormat:@"S%d · E%d", [item parentIndex], [item index]]];
        if ([item title])
            [a addObject:[item title]];
    } else if ([t isEqual:@"season"]) {
        if ([item title])
            [a addObject:[item title]];
    } else {
        if ([item year])
            [a addObject:[NSString stringWithFormat:@"%d", [item year]]];
        if (str([[item dictionary] objectForKey:@"contentRating"]))
            [a addObject:str([[item dictionary] objectForKey:@"contentRating"])];
        if ([t isEqual:@"show"] && [item integer:@"childCount"])
            [a addObject:[NSString stringWithFormat:@"%lld season%s", [item integer:@"childCount"], [item integer:@"childCount"] == 1 ? "" : "s"]];
    }
    if (mins > 0 && ![t isEqual:@"show"] && ![t isEqual:@"season"])
        [a addObject:mins >= 60 ? [NSString stringWithFormat:@"%dh %dm", mins / 60, mins % 60] : [NSString stringWithFormat:@"%d min", mins]];
    return [a componentsJoinedByString:@"  ·  "];
}

- (NSString *)posterPath
{
    NSString *t = [self type];
    if ([t isEqual:@"episode"])
        return [item string:@"grandparentThumb"] ? [item string:@"grandparentThumb"] : [item thumb];
    if ([t isEqual:@"season"] && ![item thumb])
        return [item parentThumb];
    if (isLibrary)      /* PMS 1.43 lists no picture for a library, but serves its composite */
        return [item string:@"composite"] ? [item string:@"composite"]
                                          : [NSString stringWithFormat:@"/library/sections/%@/composite/1", [item string:@"key"]];
    return [item thumb];
}

- (NSString *)widePath
{
    NSString *t = [self type];
    if (isLibrary)
        return [self posterPath];          /* the library's composite of its posters */
    if ([t isEqual:@"episode"] || [t isEqual:@"clip"] || [t isEqual:@"photo"])
        return [item thumb];
    return [item string:@"art"] ? [item string:@"art"] : [self posterPath];
}

- (NSString *)fanartPath
{
    if ([[self type] isEqual:@"episode"] || [[self type] isEqual:@"season"])
        return [item string:@"grandparentArt"] ? [item string:@"grandparentArt"] :
               ([item string:@"parentArt"] ? [item string:@"parentArt"] : [item string:@"art"]);
    return [item string:@"art"];
}

- (double)progress
{
    double off = [item number:@"viewOffset"], dur = [item number:@"duration"];
    return off > 0 && dur > 0 ? MIN(1.0, off / dur) : 0;
}
@end

@implementation LMRow
+ (LMRow *)rowWithTitle:(NSString *)t identifier:(NSString *)i entries:(NSArray *)e wide:(BOOL)w
{
    LMRow *r = [[[LMRow alloc] init] autorelease];
    r->title = [t copy];
    r->identifier = [i copy];
    r->entries = [e retain];
    r->wideCards = w;
    return r;
}
- (void)dealloc { [title release]; [identifier release]; [entries release]; [super dealloc]; }
- (NSString *)title { return title; }
- (NSString *)identifier { return identifier; }
- (NSArray *)entries { return entries; }
- (BOOL)isWide { return wideCards; }
@end

@interface LMLibrary (Private)
- (NSArray *)hubRowsOf:(LMServer *)srv path:(NSString *)hubPath;
- (NSArray *)hubRowsOf:(LMServer *)srv path:(NSString *)hubPath query:(NSDictionary *)q;
@end

@implementation LMLibrary

- (id)initWithSession:(LMSession *)s
{
    if ((self = [super init])) {
        session = [s retain];
        home = [[LMServer alloc] initWithName:[s serverName] ? [s serverName] : @"" client:[s client] owned:YES];
    }
    return self;
}

- (void)dealloc { [session release]; [home release]; [shared release]; [lastError release]; [accountUUID release]; [super dealloc]; }
- (LMServer *)homeServer { return home; }

/* the hubs of one server as rows: no music (Sonora's), no empty rows */
- (NSArray *)hubRowsOf:(LMServer *)srv
{
    return [self hubRowsOf:srv path:@"/hubs"];
}

- (NSArray *)hubRowsOf:(LMServer *)srv path:(NSString *)hubPath
{
    return [self hubRowsOf:srv path:hubPath query:[NSDictionary dictionaryWithObjectsAndKeys:@"20", @"count",
                                                   @"0", @"includeExternalMedia", nil]];
}

- (NSArray *)hubRowsOf:(LMServer *)srv path:(NSString *)hubPath query:(NSDictionary *)q
{
    NSDictionary *mc = [[srv client] request:@"GET" path:hubPath query:q];
    NSArray *hubs = [mc objectForKey:@"Hub"];
    NSMutableArray *rows = [NSMutableArray array];
    NSEnumerator *e;
    NSDictionary *h;
    if (![hubs isKindOfClass:[NSArray class]])
        return rows;
    e = [hubs objectEnumerator];
    while ((h = [e nextObject])) {
        NSString *ident = str([h objectForKey:@"hubIdentifier"]), *type = str([h objectForKey:@"type"]);
        NSArray *md = [h objectForKey:@"Metadata"];
        NSMutableArray *entries = [NSMutableArray array];
        NSEnumerator *me;
        NSDictionary *d;
        if (![md isKindOfClass:[NSArray class]] || ![md count])
            continue;
        if ([type isEqual:@"album"] || [type isEqual:@"artist"] || [type isEqual:@"track"] ||
            [ident rangeOfString:@"music"].location != NSNotFound)
            continue;
        me = [md objectEnumerator];
        while ((d = [me nextObject]))
            if ([d isKindOfClass:[NSDictionary class]])
                [entries addObject:[LMEntry entryWithItem:[PKItem itemWithDictionary:d] server:srv library:NO]];
        [rows addObject:[LMRow rowWithTitle:str([h objectForKey:@"title"]) ? str([h objectForKey:@"title"]) : @""
                                 identifier:ident ? ident : @""
                                    entries:entries
                                       wide:[ident isEqual:@"home.continue"] || [ident isEqual:@"home.ondeck"]]];
    }
    /* One shelf, not two (user, 2026-12-29): what's in progress first, then each show's next
       episode and the other On Deck items, none twice and one episode per show. */
    {
        LMRow *cont = nil, *deck = nil;
        int i;
        for (i = 0; i < (int)[rows count]; i++) {
            if ([[[rows objectAtIndex:i] identifier] isEqual:@"home.continue"]) cont = [rows objectAtIndex:i];
            if ([[[rows objectAtIndex:i] identifier] isEqual:@"home.ondeck"]) deck = [rows objectAtIndex:i];
        }
        if (cont && deck) {
            NSMutableArray *merged = [NSMutableArray arrayWithArray:[cont entries]];
            NSMutableSet *seen = [NSMutableSet set];
            NSEnumerator *me = [merged objectEnumerator];
            LMEntry *en;
            while ((en = [me nextObject])) {
                NSString *k = str([[en item] string:@"ratingKey"]), *g = str([[en item] string:@"grandparentRatingKey"]);
                if (k) [seen addObject:k];
                if (g) [seen addObject:[@"show " stringByAppendingString:g]];
            }
            me = [[deck entries] objectEnumerator];
            while ((en = [me nextObject])) {
                NSString *k = str([[en item] string:@"ratingKey"]), *g = str([[en item] string:@"grandparentRatingKey"]);
                if ((k && [seen containsObject:k]) || (g && [seen containsObject:[@"show " stringByAppendingString:g]]))
                    continue;
                if (k) [seen addObject:k];
                if (g) [seen addObject:[@"show " stringByAppendingString:g]];
                [merged addObject:en];
            }
            [rows replaceObjectAtIndex:[rows indexOfObject:cont]
                            withObject:[LMRow rowWithTitle:@"Continue Watching" identifier:@"home.continue" entries:merged wide:YES]];
            [rows removeObject:deck];
        }
    }
    return rows;
}

- (NSArray *)libraryEntriesOf:(LMServer *)srv
{
    NSMutableArray *out = [NSMutableArray array];
    NSEnumerator *e = [[[srv client] videoSections] objectEnumerator];
    PKItem *sec;
    while ((sec = [e nextObject]))
        [out addObject:[LMEntry entryWithItem:sec server:srv library:YES]];
    return out;
}

- (void)homeThread:(NSArray *)cb
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    id target = [cb objectAtIndex:0];
    SEL sel = NSSelectorFromString([cb objectAtIndex:1]);
    NSMutableArray *rows = [NSMutableArray arrayWithArray:[self hubRowsOf:home]];
    NSMutableArray *libs = [NSMutableArray arrayWithArray:[self libraryEntriesOf:home]];
    NSMutableArray *found = [NSMutableArray array];
    NSEnumerator *e;
    NSDictionary *res;
    NSArray *servers;

    [rows addObject:[LMRow rowWithTitle:@"Libraries" identifier:@"lumina.libraries" entries:libs wide:YES]];
    [target performSelectorOnMainThread:sel withObject:[NSArray arrayWithArray:rows] waitUntilDone:NO];

    /* then the libraries others share with you: only servers that are online */
    servers = [session fetchServers];
    e = [servers objectEnumerator];
    while ((res = [e nextObject])) {
        PKClient *c;
        NSString *url;
        LMServer *srv;
        NSArray *more;
        if ([[res objectForKey:@"owned"] intValue] || ![[res objectForKey:@"presence"] intValue])
            continue;
        if (!(url = [session reach:[res objectForKey:@"connections"] token:[res objectForKey:@"accessToken"]]))
            continue;
        c = [[[PKClient alloc] initWithClientIdentifier:[[home client] clientIdentifier] product:@"Lumina"
                                                version:@"0.1" deviceName:[session deviceName]] autorelease];
        [c setBaseURL:url];
        [c setToken:[res objectForKey:@"accessToken"]];
        srv = [[[LMServer alloc] initWithName:[res objectForKey:@"name"] client:c owned:NO] autorelease];
        [srv setOwner:str([res objectForKey:@"sourceTitle"])];   /* who shares it (Report Issue goes to them) */
        more = [self libraryEntriesOf:srv];
        if ([more count]) {
            [found addObject:srv];
            [libs addObjectsFromArray:more];
        }
    }
    if ([found count]) {
        [shared autorelease];
        shared = [found copy];
        [rows removeLastObject];
        [rows addObject:[LMRow rowWithTitle:@"Libraries" identifier:@"lumina.libraries" entries:libs wide:YES]];
        [target performSelectorOnMainThread:sel withObject:[NSArray arrayWithArray:rows] waitUntilDone:NO];
    }
    NSLog(@"Lumina: home has %u rows; %u shared servers with video libraries", (unsigned)[rows count], (unsigned)[found count]);
    [pool release];
}

- (void)pageThread:(NSDictionary *)job
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    LMServer *srv = [job objectForKey:@"server"];
    int total = 0, start = [[job objectForKey:@"start"] intValue];
    NSDictionary *mc = [[srv client] request:@"GET" path:[job objectForKey:@"path"] query:[job objectForKey:@"query"]
                                       start:start size:[[job objectForKey:@"count"] intValue] total:&total];
    NSMutableArray *entries = [NSMutableArray array];
    NSEnumerator *e = [[PKItem itemsFromContainer:mc] objectEnumerator];
    PKItem *it;
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    while ((it = [e nextObject]))
        [entries addObject:[LMEntry entryWithItem:it server:srv library:NO]];
    if (!total)
        total = [entries count] + start;
    [out setObject:entries forKey:@"entries"];
    [out setObject:[NSNumber numberWithInt:start] forKey:@"start"];
    [out setObject:[NSNumber numberWithInt:mc ? total : -1] forKey:@"total"];
    if ([job objectForKey:@"tag"])
        [out setObject:[job objectForKey:@"tag"] forKey:@"tag"];
    [[job objectForKey:@"target"] performSelectorOnMainThread:NSSelectorFromString([job objectForKey:@"sel"])
                                                   withObject:out waitUntilDone:NO];
    [pool release];
}

- (void)loadPage:(NSString *)path query:(NSDictionary *)query server:(LMServer *)srv
           start:(int)start count:(int)count tag:(id)tag for:(id)target selector:(SEL)sel
{
    NSMutableDictionary *job = [NSMutableDictionary dictionaryWithObjectsAndKeys:path, @"path", srv, @"server",
                                [NSNumber numberWithInt:start], @"start", [NSNumber numberWithInt:count], @"count",
                                target, @"target", NSStringFromSelector(sel), @"sel", nil];
    if (query)
        [job setObject:query forKey:@"query"];
    if (tag)
        [job setObject:tag forKey:@"tag"];
    [NSThread detachNewThreadSelector:@selector(pageThread:) toTarget:self withObject:job];
}

/* search: every server's /hubs/search, as rows (movies, shows, episodes...); a shared
   server's rows carry its name. Callback with NSArray of LMRow, plus the query, on main. */
- (void)searchThread:(NSArray *)a
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSString *text = [a objectAtIndex:0];
    NSMutableArray *rows = [NSMutableArray array], *servers = [NSMutableArray arrayWithObject:home];
    NSDictionary *q = [NSDictionary dictionaryWithObjectsAndKeys:text, @"query", @"20", @"limit", @"0", @"includeExternalMedia", nil];
    NSEnumerator *e;
    LMServer *srv;
    @synchronized(self) {
        if (shared)
            [servers addObjectsFromArray:shared];
    }
    e = [servers objectEnumerator];
    while ((srv = [e nextObject])) {
        NSEnumerator *re = [[self hubRowsOf:srv path:@"/hubs/search" query:q] objectEnumerator];
        LMRow *r;
        while ((r = [re nextObject]))
            [rows addObject:srv == home ? r : [LMRow rowWithTitle:[NSString stringWithFormat:@"%@ \u00b7 %@", [r title], [srv name]]
                                                         identifier:[r identifier] entries:[r entries] wide:NO]];
    }
    [[a objectAtIndex:1] performSelectorOnMainThread:NSSelectorFromString([a objectAtIndex:2])
                                          withObject:[NSDictionary dictionaryWithObjectsAndKeys:rows, @"rows", text, @"query", nil]
                                       waitUntilDone:NO];
    [pool release];
}

- (void)search:(NSString *)text for:(id)target selector:(SEL)sel
{
    [NSThread detachNewThreadSelector:@selector(searchThread:) toTarget:self
                           withObject:[NSArray arrayWithObjects:text, target, NSStringFromSelector(sel), nil]];
}

/* a library's Recommended page: its hubs as rows (worker thread, callback on main) */
- (void)sectionHubsThread:(NSArray *)a
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    LMEntry *sec = [a objectAtIndex:0];
    NSArray *rows = [self hubRowsOf:[sec server] path:[NSString stringWithFormat:@"/hubs/sections/%@", [[sec item] string:@"key"]]];
    [[a objectAtIndex:1] performSelectorOnMainThread:NSSelectorFromString([a objectAtIndex:2]) withObject:rows waitUntilDone:NO];
    [pool release];
}

- (void)loadRecommended:(LMEntry *)section for:(id)target selector:(SEL)sel
{
    [NSThread detachNewThreadSelector:@selector(sectionHubsThread:) toTarget:self
                           withObject:[NSArray arrayWithObjects:section, target, NSStringFromSelector(sel), nil]];
}

- (void)loadHomeFor:(id)target selector:(SEL)sel
{
    [NSThread detachNewThreadSelector:@selector(homeThread:) toTarget:self
                           withObject:[NSArray arrayWithObjects:target, NSStringFromSelector(sel), nil]];
}
/* ---- Plex's online features ---- */

static NSString *const kDiscover = @"https://discover.provider.plex.tv";

- (NSDictionary *)plexTV:(NSString *)method url:(NSString *)url
{
    NSString *tok = [session activeToken];
    NSMutableDictionary *h;
    PKHTTPResponse *r;
    id j;
    if (!tok)
        return nil;
    h = [NSMutableDictionary dictionaryWithDictionary:[[session client] headers]];
    [h setObject:tok forKey:@"X-Plex-Token"];
    [h setObject:@"application/json" forKey:@"Accept"];
    r = PKHTTPPerform(method, url, h, [method isEqual:@"GET"] ? nil : [NSData data], NULL);
    NSLog(@"Lumina: plex.tv %@ %@: HTTP %d", method, [[url componentsSeparatedByString:@"?"] objectAtIndex:0], [r status]);
    if (![r ok])
        return nil;
    j = PKObjectFromJSONData([r data]);
    if ([j isKindOfClass:[NSDictionary class]] && [[j objectForKey:@"MediaContainer"] isKindOfClass:[NSDictionary class]])
        return [j objectForKey:@"MediaContainer"];
    return [j isKindOfClass:[NSDictionary class]] ? j : [NSDictionary dictionary];
}

/* a plex.tv item as an entry: tied to your server (whose photo transcoder fetches its
   pictures from their web addresses) */
- (LMEntry *)providerEntry:(NSDictionary *)d
{
    NSMutableDictionary *m = [NSMutableDictionary dictionaryWithDictionary:d];
    [m setObject:[NSNumber numberWithBool:YES] forKey:@"luminaProvider"];
    return [LMEntry entryWithItem:[PKItem itemWithDictionary:m] server:home library:NO];
}

- (LMEntry *)localFor:(NSString *)guid
{
    NSMutableArray *servers = [NSMutableArray arrayWithObject:home];
    NSEnumerator *e;
    LMServer *srv;
    if (!guid)
        return nil;
    @synchronized(self) {
        if (shared)
            [servers addObjectsFromArray:shared];
    }
    e = [servers objectEnumerator];
    while ((srv = [e nextObject])) {
        NSDictionary *mc = [[srv client] request:@"GET" path:@"/library/all" query:[NSDictionary dictionaryWithObject:guid forKey:@"guid"]];
        NSArray *md = [mc objectForKey:@"Metadata"];
        if ([md isKindOfClass:[NSArray class]] && [md count])
            return [LMEntry entryWithItem:[PKItem itemWithDictionary:[md objectAtIndex:0]] server:srv library:NO];
    }
    return nil;
}

- (void)onlineThread:(NSArray *)a
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSString *which = [a objectAtIndex:0];
    NSMutableArray *rows = [NSMutableArray array];
    NSMutableDictionary *local = [NSMutableDictionary dictionary];
    if ([which isEqual:@"watchlist"]) {
        NSDictionary *mc = [self plexTV:@"GET" url:[kDiscover stringByAppendingString:@"/library/sections/watchlist/all"]];
        NSArray *md = [mc objectForKey:@"Metadata"];
        NSMutableArray *here = [NSMutableArray array], *elsewhere = [NSMutableArray array];
        NSEnumerator *e = [md isKindOfClass:[NSArray class]] ? [md objectEnumerator] : nil;
        NSDictionary *d;
        while ((d = [e nextObject])) {
            LMEntry *on = [self localFor:[d objectForKey:@"guid"]];
            if (on) {
                [local setObject:on forKey:[d objectForKey:@"guid"]];
                [here addObject:on];
            } else
                [elsewhere addObject:[self providerEntry:d]];
        }
        if ([here count])
            [rows addObject:[LMRow rowWithTitle:@"On Your Servers" identifier:@"watchlist.here" entries:here wide:NO]];
        if ([elsewhere count])
            [rows addObject:[LMRow rowWithTitle:@"Not on Your Servers" identifier:@"watchlist.elsewhere" entries:elsewhere wide:NO]];
    } else {
        NSDictionary *mc = [self plexTV:@"GET" url:[kDiscover stringByAppendingString:@"/hubs/sections/home?count=15"]];
        NSArray *hubs = [mc objectForKey:@"Hub"];
        NSEnumerator *e = [hubs isKindOfClass:[NSArray class]] ? [hubs objectEnumerator] : nil;
        NSDictionary *h;
        while ((h = [e nextObject]) && [rows count] < 10) {
            NSArray *md = [h objectForKey:@"Metadata"];
            NSMutableArray *en = [NSMutableArray array];
            NSEnumerator *me;
            NSDictionary *d;
            if ((![md isKindOfClass:[NSArray class]] || ![md count]) && [[h objectForKey:@"key"] isKindOfClass:[NSString class]]) {
                NSString *key = [h objectForKey:@"key"];
                NSDictionary *more = [self plexTV:@"GET" url:[NSString stringWithFormat:@"%@%@%@count=15", kDiscover, key,
                                                              [key rangeOfString:@"?"].location == NSNotFound ? @"?" : @"&"]];
                md = [more objectForKey:@"Metadata"];
            }
            if (![md isKindOfClass:[NSArray class]])
                continue;
            me = [md objectEnumerator];
            while ((d = [me nextObject]))
                if ([d isKindOfClass:[NSDictionary class]] && ([[d objectForKey:@"type"] isEqual:@"movie"] || [[d objectForKey:@"type"] isEqual:@"show"]))
                    [en addObject:[self providerEntry:d]];
            if ([en count])
                [rows addObject:[LMRow rowWithTitle:[h objectForKey:@"title"] ? [h objectForKey:@"title"] : @""
                                         identifier:[h objectForKey:@"hubIdentifier"] ? [h objectForKey:@"hubIdentifier"] : @"" entries:en wide:NO]];
            if ([rows count] == 3)            /* plex.tv answers row by row (~1 s each): show these now */
                [[a objectAtIndex:1] performSelectorOnMainThread:NSSelectorFromString([a objectAtIndex:2])
                                                      withObject:[NSDictionary dictionaryWithObjectsAndKeys:[[rows copy] autorelease], @"rows",
                                                                  local, @"local", which, @"which", @"early", @"early", nil]
                                                   waitUntilDone:NO];
        }
    }
    NSLog(@"Lumina: %@: %lu rows", which, (unsigned long)[rows count]);
    [[a objectAtIndex:1] performSelectorOnMainThread:NSSelectorFromString([a objectAtIndex:2])
                                          withObject:[NSDictionary dictionaryWithObjectsAndKeys:rows, @"rows", local, @"local", which, @"which", nil]
                                       waitUntilDone:NO];
    [pool release];
}

- (void)loadWatchlistFor:(id)target selector:(SEL)sel
{
    [NSThread detachNewThreadSelector:@selector(onlineThread:) toTarget:self
                           withObject:[NSArray arrayWithObjects:@"watchlist", target, NSStringFromSelector(sel), nil]];
}

- (void)loadDiscoverFor:(id)target selector:(SEL)sel
{
    [NSThread detachNewThreadSelector:@selector(onlineThread:) toTarget:self
                           withObject:[NSArray arrayWithObjects:@"discover", target, NSStringFromSelector(sel), nil]];
}

/* plex://movie/5d77...: plex.tv's own id is the last part */
static NSString *providerKey(NSString *guid)
{
    return [guid hasPrefix:@"plex://"] ? [guid lastPathComponent] : nil;
}

- (int)onWatchlist:(NSString *)guid
{
    NSString *rk = providerKey(guid);
    NSDictionary *mc;
    id us;
    if (!rk)
        return -1;
    mc = [self plexTV:@"GET" url:[NSString stringWithFormat:@"%@/library/metadata/%@/userState", kDiscover, rk]];
    if (!mc)
        return -1;
    us = [mc objectForKey:@"UserState"];
    if ([us isKindOfClass:[NSArray class]])
        us = [us count] ? [us objectAtIndex:0] : nil;
    return [us isKindOfClass:[NSDictionary class]] && [us objectForKey:@"watchlistedAt"] ? 1 : 0;
}

- (BOOL)setWatchlist:(NSString *)guid on:(BOOL)on
{
    NSString *rk = providerKey(guid);
    if (!rk)
        return NO;
    return [self plexTV:@"PUT" url:[NSString stringWithFormat:@"%@/actions/%@?ratingKey=%@", kDiscover,
                                    on ? @"addToWatchlist" : @"removeFromWatchlist", rk]] != nil;
}
/* ---- Live TV ---- */

static NSString *const kEPG = @"https://epg.provider.plex.tv";

- (NSDictionary *)plexTVHeaders
{
    NSString *tok = [session activeToken];
    NSMutableDictionary *h = [NSMutableDictionary dictionaryWithDictionary:[[session client] headers]];
    if (!tok)
        return nil;
    [h setObject:tok forKey:@"X-Plex-Token"];
    return h;
}

static NSString *partKey(NSDictionary *d)
{
    NSArray *media = [d objectForKey:@"Media"];
    NSArray *parts = [media isKindOfClass:[NSArray class]] && [media count] ? [[media objectAtIndex:0] objectForKey:@"Part"] : nil;
    id k = [parts isKindOfClass:[NSArray class]] && [parts count] ? [[parts objectAtIndex:0] objectForKey:@"key"] : nil;
    return [k isKindOfClass:[NSString class]] ? k : nil;
}

- (void)liveThread:(NSArray *)a
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSMutableArray *rows = [NSMutableArray array], *now = [NSMutableArray array], *channels = [NSMutableArray array];
    NSDictionary *mc = [self plexTV:@"GET" url:[kEPG stringByAppendingString:@"/hubs/sections/home/whatsOnNow?count=40"]];
    NSArray *md = [mc objectForKey:@"Metadata"];
    NSEnumerator *e = [md isKindOfClass:[NSArray class]] ? [md objectEnumerator] : nil;
    NSDictionary *d;
    while ((d = [e nextObject])) {
        NSString *k = partKey(d);
        NSArray *media = [d objectForKey:@"Media"];
        NSMutableDictionary *m;
        if (!k)
            continue;
        m = [NSMutableDictionary dictionaryWithDictionary:d];
        [m setObject:k forKey:@"luminaLiveKey"];
        if ([media isKindOfClass:[NSArray class]] && [[[media objectAtIndex:0] objectForKey:@"channelTitle"] isKindOfClass:[NSString class]])
            [m setObject:[[media objectAtIndex:0] objectForKey:@"channelTitle"] forKey:@"luminaChannel"];
        [now addObject:[self providerEntry:m]];
    }
    if ([now count])
        [rows addObject:[LMRow rowWithTitle:@"What's On Now" identifier:@"live.now" entries:now wide:YES]];
    mc = [self plexTV:@"GET" url:[kEPG stringByAppendingString:@"/lineups/plex/channels"]];
    md = [mc objectForKey:@"Channel"];
    e = [md isKindOfClass:[NSArray class]] ? [md objectEnumerator] : nil;
    while ((d = [e nextObject])) {
        NSString *k = partKey(d);
        if (k && [[d objectForKey:@"title"] isKindOfClass:[NSString class]] && ![[d objectForKey:@"hidden"] boolValue])
            [channels addObject:[NSDictionary dictionaryWithObjectsAndKeys:[d objectForKey:@"title"], @"title", k, @"key",
                                 [d objectForKey:@"thumb"] ? [d objectForKey:@"thumb"] : @"", @"thumb", nil]];
    }
    [channels sortUsingDescriptors:[NSArray arrayWithObject:
        [[[NSSortDescriptor alloc] initWithKey:@"title" ascending:YES selector:@selector(caseInsensitiveCompare:)] autorelease]]];
    NSLog(@"Lumina: live: %lu on now, %lu channels", (unsigned long)[now count], (unsigned long)[channels count]);
    [[a objectAtIndex:0] performSelectorOnMainThread:NSSelectorFromString([a objectAtIndex:1])
                                          withObject:[NSDictionary dictionaryWithObjectsAndKeys:rows, @"rows", channels, @"channels",
                                                      [NSDictionary dictionary], @"local", @"live", @"which", nil]
                                       waitUntilDone:NO];
    [pool release];
}

- (void)loadLiveFor:(id)target selector:(SEL)sel
{
    [NSThread detachNewThreadSelector:@selector(liveThread:) toTarget:self
                           withObject:[NSArray arrayWithObjects:target, NSStringFromSelector(sel), nil]];
}
/* ---- Home's social tabs (community.plex.tv's GraphQL; introspection is off, the queries
   here were found by asking, 2026-12-16: activityFeed, allFriendsV2) ---- */

- (void)setLastError:(NSString *)e
{
    @synchronized (self) {
        [lastError autorelease];
        lastError = [e copy];
    }
}

- (NSString *)lastError
{
    NSString *e;
    @synchronized (self) {
        e = [[lastError retain] autorelease];
    }
    return e;
}

/* one GraphQL request; variables go as JSON (never pasted into the query). GraphQL reports
   errors in the body (often with HTTP 200): the first message becomes -lastError. */
- (NSDictionary *)community:(NSString *)query variables:(NSDictionary *)vars
{
    NSString *tok = [session activeToken];
    NSMutableDictionary *h, *body;
    PKHTTPResponse *r;
    id j, errs;
    if (!tok) {
        [self setLastError:@"Not signed in to Plex"];
        return nil;
    }
    h = [NSMutableDictionary dictionaryWithDictionary:[[session client] headers]];
    [h setObject:tok forKey:@"X-Plex-Token"];
    [h setObject:@"application/json" forKey:@"Accept"];
    [h setObject:@"application/json" forKey:@"Content-Type"];
    body = [NSMutableDictionary dictionaryWithObject:query forKey:@"query"];
    if (vars)
        [body setObject:vars forKey:@"variables"];
    r = PKHTTPPerform(@"POST", @"https://community.plex.tv/api", h, PKJSONDataFromObject(body), NULL);
    j = [r data] ? PKObjectFromJSONData([r data]) : nil;
    errs = [j isKindOfClass:[NSDictionary class]] ? [j objectForKey:@"errors"] : nil;
    if ([errs isKindOfClass:[NSArray class]] && [errs count] && [[errs objectAtIndex:0] isKindOfClass:[NSDictionary class]])
        [self setLastError:str([[errs objectAtIndex:0] objectForKey:@"message"])];
    else if (![r ok])
        [self setLastError:[NSString stringWithFormat:@"Plex answered %d", [r status]]];
    NSLog(@"Lumina: community: HTTP %d%@", [r status], [errs isKindOfClass:[NSArray class]] && [errs count] ? @" with errors" : @"");
    if (![r ok] || ![j isKindOfClass:[NSDictionary class]])
        return nil;
    return [[j objectForKey:@"data"] isKindOfClass:[NSDictionary class]] ? [j objectForKey:@"data"] : nil;
}

- (NSDictionary *)community:(NSString *)query
{
    return [self community:query variables:nil];
}

/* ---- Share and Report Issue: the requests Plex Web 4.163 sends (read from its public
   bundle, 2026-12-18): generateShortURL(SHARE_METADATA), createMessage (METADATA_MESSAGE to
   friends), createPost (your activity), createReport (to the server's owner). No Delete:
   the user never wants anything deleted from Plex inside Lumina (2026-12-18). ---- */

- (NSString *)plexIDOf:(LMEntry *)e
{
    NSString *g = [[e item] string:@"guid"];
    NSRange r;
    if (![g hasPrefix:@"plex://"])
        return nil;                        /* local agents (com.plexapp.agents...) have no plex.tv page */
    r = [g rangeOfString:@"/" options:NSBackwardsSearch];
    return r.location != NSNotFound && r.location + 1 < [g length] ? [g substringFromIndex:r.location + 1] : nil;
}

- (NSString *)shareLinkFor:(LMEntry *)e
{
    NSString *pid = [self plexIDOf:e];
    NSDictionary *d;
    if (!pid) {
        [self setLastError:@"Plex has no page for this item"];
        return nil;
    }
    d = [self community:@"mutation getShareMetadataShortUrl($key: ID!) { generateShortURL(input: {action: SHARE_METADATA, metadata: $key}) }"
              variables:[NSDictionary dictionaryWithObject:pid forKey:@"key"]];
    return str([d objectForKey:@"generateShortURL"]);
}

- (NSArray *)friends
{
    NSDictionary *d = [self community:@"{ allFriendsV2 { user { id idRaw username displayName } } }"];
    NSMutableArray *out = [NSMutableArray array];
    NSEnumerator *en = [[d objectForKey:@"allFriendsV2"] isKindOfClass:[NSArray class]]
                       ? [[d objectForKey:@"allFriendsV2"] objectEnumerator] : nil;
    NSDictionary *f;
    while ((f = [en nextObject])) {
        NSDictionary *u = [f isKindOfClass:[NSDictionary class]] ? [f objectForKey:@"user"] : nil;
        NSString *fid = [u isKindOfClass:[NSDictionary class]] ? str([u objectForKey:@"id"]) : nil;
        NSString *name = str([u objectForKey:@"username"]), *title = str([u objectForKey:@"displayName"]);
        if (!fid || !name)
            continue;
        NSMutableDictionary *fd = [NSMutableDictionary dictionaryWithObjectsAndKeys:fid, @"id", name, @"username",
                                   [title length] ? title : name, @"title", nil];
        if ([[u objectForKey:@"idRaw"] isKindOfClass:[NSNumber class]] && [[u objectForKey:@"idRaw"] longLongValue] > 0)
            [fd setObject:[u objectForKey:@"idRaw"] forKey:@"accountID"];      /* Watch Together invites */
        [out addObject:fd];
    }
    [out sortUsingDescriptors:[NSArray arrayWithObject:
                               [[[NSSortDescriptor alloc] initWithKey:@"title" ascending:YES
                                                             selector:@selector(caseInsensitiveCompare:)] autorelease]]];
    return out;
}

- (BOOL)sendShare:(LMEntry *)e to:(NSArray *)ids message:(NSString *)m
{
    NSString *g = [[e item] string:@"guid"];
    NSDictionary *in;
    if (![g hasPrefix:@"plex://"] || ![ids count]) {
        [self setLastError:![ids count] ? @"Choose someone to send it to" : @"Plex has no page for this item"];
        return NO;
    }
    in = [NSDictionary dictionaryWithObjectsAndKeys:m ? m : @"", @"message", ids, @"recipients",
          g, @"item", @"METADATA_MESSAGE", @"type", nil];
    return [self community:@"mutation sendMessage($input: CreateMessageInput!) { createMessage(input: $input) { __typename } }"
                 variables:[NSDictionary dictionaryWithObject:in forKey:@"input"]] != nil;
}

- (BOOL)postShare:(LMEntry *)e message:(NSString *)m
{
    NSString *g = [[e item] string:@"guid"];
    NSDictionary *in;
    if (![g hasPrefix:@"plex://"]) {
        [self setLastError:@"Plex has no page for this item"];
        return NO;
    }
    in = [NSDictionary dictionaryWithObjectsAndKeys:m ? m : @"", @"message", g, @"item", nil];
    return [self community:@"mutation createPost($input: CreatePostInput!) { createPost(input: $input) { id } }"
                 variables:[NSDictionary dictionaryWithObject:in forKey:@"input"]] != nil;
}

/* your own plex.tv uuid (cached) */
- (NSString *)myUUID
{
    NSDictionary *u;
    NSString *have;
    @synchronized (self) {
        have = [[accountUUID retain] autorelease];
    }
    if (have)
        return have;
    u = [self plexTV:@"GET" url:@"https://clients.plex.tv/api/v2/user"];
    if (str([u objectForKey:@"uuid"])) {
        @synchronized (self) {
            [accountUUID release];
            accountUUID = [str([u objectForKey:@"uuid"]) copy];
        }
    }
    return str([u objectForKey:@"uuid"]);
}

- (NSDictionary *)reportRecipientFor:(LMEntry *)e
{
    LMServer *srv = [e server];
    NSString *owner = [srv owner];
    NSEnumerator *en;
    NSDictionary *f;
    if ([srv owned] || srv == home) {
        NSString *me = [self myUUID];
        return me ? [NSDictionary dictionaryWithObjectsAndKeys:me, @"id", @"you", @"title", nil] : nil;
    }
    en = [[self friends] objectEnumerator];      /* a shared server: its owner is one of your friends */
    while ((f = [en nextObject]))
        if (owner && ([[f objectForKey:@"username"] caseInsensitiveCompare:owner] == NSOrderedSame ||
                      [[f objectForKey:@"title"] caseInsensitiveCompare:owner] == NSOrderedSame))
            return f;
    [self setLastError:[NSString stringWithFormat:@"Couldn't find %@ among your Plex friends", owner ? owner : @"the server's owner"]];
    return nil;
}

- (BOOL)reportIssue:(LMEntry *)e message:(NSString *)m
{
    NSDictionary *to = [self reportRecipientFor:e], *in;
    NSString *mid = [[[e server] client] machineIdentifier], *key = [[e item] key];
    NSString *url;
    if (!to)
        return NO;
    if (!mid || ![key length]) {
        [self setLastError:@"This item can't be reported"];
        return NO;
    }
    if ([key hasSuffix:@"/children"])                   /* a show or season: its own page */
        key = [key substringToIndex:[key length] - [@"/children" length]];
    url = [NSString stringWithFormat:@"server://%@/com.plexapp.plugins.library%@", mid, key];
    in = [NSDictionary dictionaryWithObjectsAndKeys:m ? m : @"", @"message", url, @"url",
          [to objectForKey:@"id"], @"recipient", nil];
    NSLog(@"Lumina: report issue on %@", url);
    return [self community:@"mutation createReport($input: CreateReportInput!) { createReport(input: $input) { id } }"
                 variables:[NSDictionary dictionaryWithObject:in forKey:@"input"]] != nil;
}

/* ---- Watch Together rooms: what Plex Web 4.163 does (its rooms client, 2026-12-18):
   GET/POST https://together.plex.tv/rooms, GET/DELETE /rooms/ID, X-Plex-Token. ---- */

- (id)together:(NSString *)method path:(NSString *)path body:(id)body
{
    NSMutableDictionary *h = [NSMutableDictionary dictionaryWithDictionary:[self plexTVHeaders] ? [self plexTVHeaders] : [NSDictionary dictionary]];
    PKHTTPResponse *r;
    id j;
    if (![h objectForKey:@"X-Plex-Token"]) {
        [self setLastError:@"Not signed in to Plex"];
        return nil;
    }
    [h setObject:@"application/json" forKey:@"Accept"];
    if (body)
        [h setObject:@"application/json" forKey:@"Content-Type"];
    {   /* together.plex.tv (AWS) can take seconds to answer the connection on its own */
        PKHTTPOptions o;
        memset(&o, 0, sizeof o);
        o.connectTimeout = 25;
        o.timeout = 45;
        r = PKHTTPPerform(method, [@"https://together.plex.tv/rooms" stringByAppendingString:path ? path : @""], h,
                          body ? PKJSONDataFromObject(body) : ([method isEqual:@"GET"] ? nil : [NSData data]), &o);
    }
    NSLog(@"Lumina: together %@ /rooms%@: HTTP %d%@", method, path ? path : @"", [r status],
          [r error] ? [NSString stringWithFormat:@" (%@)", [r error]] : @"");
    if (![r ok]) {
        [self setLastError:[r status] ? [NSString stringWithFormat:@"Plex answered %d", [r status]] : @"Couldn't reach Plex"];
        return nil;
    }
    j = [[r data] length] ? PKObjectFromJSONData([r data]) : [NSDictionary dictionary];
    return j ? j : [NSDictionary dictionary];
}

- (NSString *)myAccountID
{
    NSDictionary *u = [self plexTV:@"GET" url:@"https://clients.plex.tv/api/v2/user"];
    id i = [u objectForKey:@"id"];
    if (!i)
        [self setLastError:@"Couldn't reach plex.tv"];
    return [i isKindOfClass:[NSNumber class]] ? [i stringValue] : str(i);
}

- (NSArray *)togetherRooms
{
    id j = [self together:@"GET" path:nil body:nil];
    id rooms = [j isKindOfClass:[NSDictionary class]] ? [j objectForKey:@"rooms"] : nil;
    return [rooms isKindOfClass:[NSArray class]] ? rooms : (j ? [NSArray array] : nil);
}

- (NSString *)sourceUriFor:(LMEntry *)e
{
    NSString *mid = [[[e server] client] machineIdentifier], *key = [[e item] key];
    if (!mid || ![key hasPrefix:@"/library/metadata/"] || [key hasSuffix:@"/children"])
        return nil;
    return [NSString stringWithFormat:@"server://%@/com.plexapp.plugins.library%@", mid, key];
}

- (NSDictionary *)createTogetherRoom:(LMEntry *)e users:(NSArray *)accountIDs
{
    NSString *uri = [self sourceUriFor:e], *rid;
    NSDictionary *body;
    id made, full;
    NSString *t = [[e item] typeName];
    if (!uri || !([t isEqual:@"movie"] || [t isEqual:@"episode"])) {
        [self setLastError:@"Only a movie or an episode can be watched together"];
        return nil;
    }
    body = [NSDictionary dictionaryWithObjectsAndKeys:uri, @"sourceUri", [e title] ? [e title] : @"", @"title",
            [accountIDs count] ? (id)accountIDs : (id)[NSNull null], @"users", nil];
    made = [self together:@"POST" path:nil body:body];
    rid = [made isKindOfClass:[NSDictionary class]] ? str([made objectForKey:@"id"]) : nil;
    if (!rid)
        return nil;
    if ([made objectForKey:@"syncplayHost"])
        return made;
    full = [self together:@"GET" path:[@"/" stringByAppendingString:rid] body:nil];
    return [full isKindOfClass:[NSDictionary class]] && [full objectForKey:@"syncplayHost"] ? full : nil;
}

- (BOOL)deleteTogetherRoom:(NSString *)roomID
{
    return roomID && [self together:@"DELETE" path:[@"/" stringByAppendingString:roomID] body:nil] != nil;
}

- (LMEntry *)entryForRoom:(NSDictionary *)room
{
    NSString *uri = str([room objectForKey:@"sourceUri"]), *mid, *key;
    NSArray *parts;
    NSMutableArray *servers = [NSMutableArray array];
    NSEnumerator *en;
    LMServer *srv, *on = nil;
    NSDictionary *mc;
    NSArray *md;
    if (![uri hasPrefix:@"server://"]) {
        [self setLastError:@"Lumina can't play this kind of room"];
        return nil;
    }
    parts = [[uri substringFromIndex:9] componentsSeparatedByString:@"/"];
    mid = [parts count] > 0 ? [parts objectAtIndex:0] : nil;
    key = [uri rangeOfString:@"/library/metadata/"].location != NSNotFound
          ? [uri substringFromIndex:[uri rangeOfString:@"/library/metadata/"].location] : nil;
    if (home)
        [servers addObject:home];
    @synchronized (self) {
        if (shared)
            [servers addObjectsFromArray:shared];
    }
    en = [servers objectEnumerator];
    while ((srv = [en nextObject]) && !on)
        if ([[[srv client] machineIdentifier] isEqual:mid])
            on = srv;
    if (!on || !key) {
        [self setLastError:@"It's on a server you don't have. Ask the owner to share it with you."];
        return nil;
    }
    mc = [[on client] request:@"GET" path:key query:nil];
    md = [mc objectForKey:@"Metadata"];
    if (![md isKindOfClass:[NSArray class]] || ![md count]) {
        [self setLastError:@"The server didn't find it"];
        return nil;
    }
    return [LMEntry entryWithItem:[PKItem itemWithDictionary:[md objectAtIndex:0]] server:on library:NO];
}

static NSString *ago(NSString *iso)
{
    /* "2026-12-16T03:52:34.636Z" -> "today", "yesterday", "5 days ago", "Dec 1" */
    NSCalendarDate *d = [NSCalendarDate dateWithString:[iso length] >= 19 ? [iso substringToIndex:19] : @"" calendarFormat:@"%Y-%m-%dT%H:%M:%S"];
    double days;
    if (!d)
        return @"";
    days = -[d timeIntervalSinceNow] / 86400.0;
    if (days < 1) return @"today";
    if (days < 2) return @"yesterday";
    if (days < 7) return [NSString stringWithFormat:@"%d days ago", (int)days];
    return [d descriptionWithCalendarFormat:@"%b %e"];
}

- (void)socialThread:(NSArray *)a
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSString *tab = [a objectAtIndex:0];
    NSMutableArray *rows = [NSMutableArray array], *friends = [NSMutableArray array];
    NSString *me = [[[NSUserDefaults standardUserDefaults] dictionaryForKey:@"PlexAccount"] objectForKey:@"username"];
    if ([tab isEqual:@"trending"]) {
        /* Discover's own trending rows */
        NSDictionary *mc = [self plexTV:@"GET" url:[kDiscover stringByAppendingString:@"/hubs/sections/home?count=15"]];
        NSEnumerator *e = [[mc objectForKey:@"Hub"] isKindOfClass:[NSArray class]] ? [[mc objectForKey:@"Hub"] objectEnumerator] : nil;
        NSDictionary *h;
        while ((h = [e nextObject])) {
            NSString *ident = [h objectForKey:@"hubIdentifier"], *key = [h objectForKey:@"key"];
            NSDictionary *more;
            NSMutableArray *en = [NSMutableArray array];
            NSEnumerator *me2;
            NSDictionary *d;
            if (![ident isKindOfClass:[NSString class]] || ![key isKindOfClass:[NSString class]] ||
                ([ident rangeOfString:@"trend"].location == NSNotFound && [ident rangeOfString:@"top_"].location == NSNotFound &&
                 [ident rangeOfString:@"popular"].location == NSNotFound) || [ident rangeOfString:@"trailer"].location != NSNotFound)
                continue;
            more = [self plexTV:@"GET" url:[NSString stringWithFormat:@"%@%@%@count=15", kDiscover, key, [key rangeOfString:@"?"].location == NSNotFound ? @"?" : @"&"]];
            me2 = [[more objectForKey:@"Metadata"] isKindOfClass:[NSArray class]] ? [[more objectForKey:@"Metadata"] objectEnumerator] : nil;
            while ((d = [me2 nextObject]))
                if ([[d objectForKey:@"type"] isEqual:@"movie"] || [[d objectForKey:@"type"] isEqual:@"show"])
                    [en addObject:[self providerEntry:d]];
            if ([en count])
                [rows addObject:[LMRow rowWithTitle:[h objectForKey:@"title"] identifier:ident entries:en wide:NO]];
        }
    } else {
        NSDictionary *data = [self community:@"{ activityFeed(first: 60) { nodes { __typename date userV2 { username } metadataItem { id } } } }"];
        NSArray *nodes = [[[data objectForKey:@"activityFeed"] objectForKey:@"nodes"] isKindOfClass:[NSArray class]]
                       ? [[data objectForKey:@"activityFeed"] objectForKey:@"nodes"] : [NSArray array];
        NSMutableArray *ids = [NSMutableArray array], *picked = [NSMutableArray array];
        NSMutableDictionary *meta = [NSMutableDictionary dictionary], *groups = [NSMutableDictionary dictionary];
        NSMutableArray *order = [NSMutableArray array];
        NSMutableSet *seenKeys = [NSMutableSet set];
        NSEnumerator *e;
        NSDictionary *n;
        if ([tab isEqual:@"friends"]) {
            NSDictionary *fd = [self community:@"{ allFriendsV2 { user { username avatar } } }"];
            NSEnumerator *fe = [[fd objectForKey:@"allFriendsV2"] isKindOfClass:[NSArray class]] ? [[fd objectForKey:@"allFriendsV2"] objectEnumerator] : nil;
            NSDictionary *f;
            while ((f = [fe nextObject]))
                if ([[[f objectForKey:@"user"] objectForKey:@"username"] isKindOfClass:[NSString class]])
                    [friends addObject:[f objectForKey:@"user"]];
        }
        e = [nodes objectEnumerator];
        while ((n = [e nextObject])) {
            NSString *who = [[n objectForKey:@"userV2"] objectForKey:@"username"], *mid = [[n objectForKey:@"metadataItem"] objectForKey:@"id"];
            BOOL mine = me && [who isEqual:me];
            if (![mid isKindOfClass:[NSString class]] || ([tab isEqual:@"profile"] ? !mine : mine))
                continue;                                   /* Profile: yours; Activity and Friends: theirs */
            [picked addObject:n];
            if (![ids containsObject:mid])
                [ids addObject:mid];
        }
        /* pictures and details from plex.tv's catalogue, twenty at a time */
        while ([ids count]) {
            NSArray *batch = [ids subarrayWithRange:NSMakeRange(0, MIN((NSUInteger)20, [ids count]))];
            NSDictionary *mc = [self plexTV:@"GET" url:[NSString stringWithFormat:@"%@/library/metadata/%@", kDiscover, [batch componentsJoinedByString:@","]]];
            NSEnumerator *me3 = [[mc objectForKey:@"Metadata"] isKindOfClass:[NSArray class]] ? [[mc objectForKey:@"Metadata"] objectEnumerator] : nil;
            NSDictionary *d;
            while ((d = [me3 nextObject]))
                if ([[d objectForKey:@"ratingKey"] isKindOfClass:[NSString class]])
                    [meta setObject:d forKey:[d objectForKey:@"ratingKey"]];
            [ids removeObjectsInRange:NSMakeRange(0, [batch count])];
        }
        e = [picked objectEnumerator];
        while ((n = [e nextObject])) {
            NSString *type = [n objectForKey:@"__typename"], *who = [[n objectForKey:@"userV2"] objectForKey:@"username"];
            NSString *row = [tab isEqual:@"friends"] ? who
                          : ([type isEqual:@"ActivityWatchlist"] ? @"Added to a Watchlist"
                          : ([type isEqual:@"ActivityWatchHistory"] ? @"Watched"
                          : ([type isEqual:@"ActivityRating"] ? @"Rated" : @"More Activity")));
            NSString *verb = [type isEqual:@"ActivityWatchlist"] ? @"added to their Watchlist"
                           : ([type isEqual:@"ActivityWatchHistory"] ? @"watched" : ([type isEqual:@"ActivityRating"] ? @"rated" : @"shared"));
            NSDictionary *d = [meta objectForKey:[[n objectForKey:@"metadataItem"] objectForKey:@"id"]];
            NSMutableDictionary *m;
            if (!d || !row)
                continue;
            m = [NSMutableDictionary dictionaryWithDictionary:d];
            [m setObject:[tab isEqual:@"profile"] ? [NSString stringWithFormat:@"You %@ \u00b7 %@",
                                                     [verb stringByReplacingOccurrencesOfString:@"their" withString:@"your"], ago([n objectForKey:@"date"])]
                                                 : [NSString stringWithFormat:@"%@ %@ \u00b7 %@", who, verb, ago([n objectForKey:@"date"])]
                  forKey:@"luminaWho"];
            if (![groups objectForKey:row]) {
                [groups setObject:[NSMutableArray array] forKey:row];
                [order addObject:row];
            }
            {   /* once a row: the newest (the feed comes newest first) */
                id show = [d objectForKey:@"grandparentRatingKey"];      /* episodes: once per show */
                NSString *seen = [NSString stringWithFormat:@"%@|%@", row, show ? show : [d objectForKey:@"ratingKey"]];
                if ([seenKeys containsObject:seen])
                    continue;
                [seenKeys addObject:seen];
            }
            [[groups objectForKey:row] addObject:[self providerEntry:m]];
        }
        e = [order objectEnumerator];
        while ((n = (id)[e nextObject]))
            [rows addObject:[LMRow rowWithTitle:(NSString *)n identifier:[@"social." stringByAppendingString:(NSString *)n]
                                        entries:[groups objectForKey:n] wide:NO]];
    }
    NSLog(@"Lumina: social %@: %lu rows", tab, (unsigned long)[rows count]);
    [[a objectAtIndex:1] performSelectorOnMainThread:NSSelectorFromString([a objectAtIndex:2])
                                          withObject:[NSDictionary dictionaryWithObjectsAndKeys:rows, @"rows", friends, @"friends",
                                                      [NSDictionary dictionary], @"local", tab, @"which", nil]
                                       waitUntilDone:NO];
    [pool release];
}

- (void)loadSocial:(NSString *)tab for:(id)target selector:(SEL)sel
{
    [NSThread detachNewThreadSelector:@selector(socialThread:) toTarget:self
                           withObject:[NSArray arrayWithObjects:tab, target, NSStringFromSelector(sel), nil]];
}
@end
