/* LMDeskSearch: Search in the Desktop skin. The query is typed into the top bar's search box
 * (LMDeskNav); this page shows what the servers answer (LMLibrary search:, every server you
 * can reach) as the rows of posters Home uses (Movies, Shows, Episodes, People...): hover,
 * click, the bars, keys, all inherited from LMDeskHome. The search runs 0.4 s after the last key. */
#import "LMDeskHome.h"

@class LMLibrary;

@interface LMDeskSearch : LMDeskHome {
    LMLibrary       *library;
    NSMutableString *query;
}
- (void)setLibrary:(LMLibrary *)l;
- (void)setQuery:(NSString *)q;
- (void)takeFocus;
- (NSString *)queryText;
@end
