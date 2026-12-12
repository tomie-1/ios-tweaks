#import <Foundation/Foundation.h>

// 统一命名：soulfx_<功能>（不带版本后缀；改名走 SoulCfgMigrate 迁移）
extern NSString * const kDiceEnabledKey;
extern NSString * const kRecallBlockedKey;
extern NSString * const kLegacyRecallBlockedKey;

extern NSString * const kFxSnapUnlock;
extern NSString * const kFxSaveNoWM;
extern NSString * const kFxShareHome;
extern NSString * const kFxAntiRecall;
extern NSString * const kFxOwnRecall;
extern NSString * const kFxMuteMatchBgm;
extern NSString * const kFxBlockInput;
extern NSString * const kFxGiftFree;
extern NSString * const kFxEtiquetteFree;
extern NSString * const kFxDebugLog;

// —— 2026-10-08 新增批次 ——
extern NSString * const kFxPickerFree;
extern NSString * const kFxNoSplashAd;
extern NSString * const kFxNoTeenPopup;
extern NSString * const kFxNoAds;
extern NSString * const kFxAutoVoiceText;
extern NSString * const kFxBlockRead;
extern NSString * const kFxAutoRead;
extern NSString * const kFxNoCloseFriend;
extern NSString * const kFxClearNotif;
extern NSString * const kFxVoiceUnlock;

NSString *SoulFXPath(NSString *name);
BOOL SoulDef(NSString *key);
void SoulSaveSwitch(NSString *key, BOOL on);

// Serialize debug output with changes to the logging preference.
NSObject *SoulLogMonitor(void);

typedef NS_ENUM(NSInteger, SoulTimeScopeMode) {
    SoulTimeScopeBarOnly = 0,
    SoulTimeScopeCompact = 1,
    SoulTimeScopeFull = 2,
};

extern NSString * const kFxMessageTime;
NSInteger SoulTimeStyle(void);
void SoulSetTimeStyle(NSInteger style);
SoulTimeScopeMode SoulTimeScope(void);
void SoulSetTimeScope(SoulTimeScopeMode scope);
BOOL SoulHideNativeTimeBar(void);
void SoulSetHideNativeTimeBar(BOOL hide);
