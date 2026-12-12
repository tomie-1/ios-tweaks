#import <UIKit/UIKit.h>

UIWindow *SoulKeyWindow(void);
UIViewController *SoulTopViewController(void);
BOOL SoulAppDark(void);
void SoulRemoveEntry(UIViewController *vc);
void SoulInstallEntry(UIViewController *vc);
void SoulInstallTabLongPress(UITabBarController *tabVC);
void SoulPresentSettings(UIViewController *vc);
void SoulSetDef(NSString *key, BOOL on);

typedef NS_ENUM(NSInteger, SoulGameMode) {
    SoulGameModeDice = 0,
    SoulGameModeFinger = 1,
};

@interface SoulPickerVC : UIViewController
@property (nonatomic, assign) SoulGameMode mode;
@property (nonatomic, copy) void (^onDone)(NSInteger value);
- (instancetype)initWithMode:(SoulGameMode)mode;
@end
