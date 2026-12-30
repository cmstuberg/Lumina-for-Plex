#import "LMDeskSearch.h"
#import "LMLibrary.h"

@interface LMDeskSearch (Private)
- (void)runSearch;
- (void)showHeading:(NSString *)h;
@end

@implementation LMDeskSearch

- (id)initWithFrame:(NSRect)f
{
    if ((self = [super initWithFrame:f])) {
        openSel = @selector(searchOpen:);
        backSel = @selector(searchBack);
        query = [[NSMutableString alloc] init];
        [self showHeading:@"Type in the search box above"];
    }
    return self;
}

- (void)dealloc
{
    [library release];
    [query release];
    [super dealloc];
}

- (void)setLibrary:(LMLibrary *)l { [library autorelease]; library = [l retain]; }
- (void)takeFocus { }
- (NSString *)queryText { return query; }

/* the one heading the page has, in the place Home's tabs are */
- (void)showHeading:(NSString *)h
{
    [self setTabs:[NSArray arrayWithObject:h] active:0];
}

- (void)setQuery:(NSString *)q
{
    if ([q isEqual:query])
        return;
    [query setString:q ? q : @""];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(runSearch) object:nil];
    if (![query length]) {
        [self setRows:[NSArray array]];
        [self showHeading:@"Type in the search box above"];
        return;
    }
    [self showHeading:[NSString stringWithFormat:@"Searching for \u201c%@\u201d\u2026", query]];
    [self performSelector:@selector(runSearch) withObject:nil afterDelay:0.4];
}

- (void)runSearch
{
    if ([query length])
        [library search:[[query copy] autorelease] for:self selector:@selector(gotResults:)];
}

- (void)gotResults:(NSDictionary *)r
{
    NSArray *rows = [r objectForKey:@"rows"];
    if (![[r objectForKey:@"query"] isEqual:query])
        return;                                    /* typed on since: a newer search is coming */
    [self setRows:rows ? rows : [NSArray array]];
    [self showHeading:[rows count] ? [NSString stringWithFormat:@"Results for \u201c%@\u201d", query]
                                   : [NSString stringWithFormat:@"Nothing found for \u201c%@\u201d", query]];
}

@end
