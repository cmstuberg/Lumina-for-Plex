/* LMDesk: the Desktop skin (Lumina 1.1): mouse-first screens laid out like Plex Web (left
 * sidebar always open, a top bar, scrolling pages, hover buttons), next to the HTPC skin
 * (focus-driven, for a TV). Chosen in Settings > Appearance > Skin; the app restarts.
 * Plan: DESKTOP-SKIN.md.
 *
 * Each Desktop screen is a subclass of its HTPC counterpart and answers the same calls, so
 * LMAppController builds either set through LMSkinClass...() and nothing else changes. A
 * slice replaces a subclass's drawing and input; until then it is the HTPC screen. */
#import <Cocoa/Cocoa.h>
#import "LMHomeView.h"
#import "LMDeskHome.h"
#import "LMDeskNav.h"
#import "LMDeskGrid.h"
#import "LMDeskDetail.h"
#import "LMDeskSearch.h"
#import "LMDeskSettings.h"
#import "LMDeskChoice.h"
#import "LMDeskEntry.h"
#import "LMDeskUser.h"
#import "LMDeskPhoto.h"
#import "LMGridView.h"
#import "LMDetailView.h"
#import "LMSidebar.h"

BOOL LMSkinIsDesktop(void);              /* the LMSkin default is "Desktop" */

/* the classes the app builds its screens from, for the skin in use */
Class LMSkinHomeClass(void);
Class LMSkinGridClass(void);
Class LMSkinDetailClass(void);
Class LMSkinSidebarClass(void);
Class LMSkinSearchClass(void);
Class LMSkinSettingsClass(void);
Class LMSkinChoiceClass(void);
Class LMSkinEntryClass(void);
Class LMSkinUserClass(void);
Class LMSkinPhotoClass(void);

