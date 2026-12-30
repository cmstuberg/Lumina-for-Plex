#import "LMDesk.h"

BOOL LMSkinIsDesktop(void)
{
    return [[[NSUserDefaults standardUserDefaults] stringForKey:@"LMSkin"] isEqual:@"Desktop"];
}

Class LMSkinHomeClass(void) { return LMSkinIsDesktop() ? [LMDeskHome class] : [LMHomeView class]; }
Class LMSkinGridClass(void) { return LMSkinIsDesktop() ? [LMDeskGrid class] : [LMGridView class]; }
Class LMSkinDetailClass(void) { return LMSkinIsDesktop() ? [LMDeskDetail class] : [LMDetailView class]; }
Class LMSkinSearchClass(void) { return LMSkinIsDesktop() ? [LMDeskSearch class] : NSClassFromString(@"LMSearchView"); }
Class LMSkinSettingsClass(void) { return LMSkinIsDesktop() ? [LMDeskSettings class] : NSClassFromString(@"LMSettingsView"); }
Class LMSkinChoiceClass(void) { return LMSkinIsDesktop() ? [LMDeskChoice class] : NSClassFromString(@"LMChoiceView"); }
Class LMSkinEntryClass(void) { return LMSkinIsDesktop() ? [LMDeskEntry class] : NSClassFromString(@"LMTextEntryView"); }
Class LMSkinUserClass(void) { return LMSkinIsDesktop() ? [LMDeskUser class] : NSClassFromString(@"LMUserView"); }
Class LMSkinPhotoClass(void) { return LMSkinIsDesktop() ? [LMDeskPhoto class] : NSClassFromString(@"LMPhotoView"); }
Class LMSkinSidebarClass(void) { return LMSkinIsDesktop() ? [LMDeskNav class] : [LMSidebar class]; }

