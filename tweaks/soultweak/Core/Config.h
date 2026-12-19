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
extern NSString * const kFxNoCloseFriend;
extern NSString * const kFxClearNotif;
extern NSString * const kFxVoiceUnlock;
extern NSString * const kFxPurifyUI;
extern NSString * const kFxPurifyGlobalPopup;
extern NSString * const kFxPurifyFloatingBall;
extern NSString * const kFxPurifyChatGuide;
extern NSString * const kFxPurifyTunTun;
extern NSString * const kFxPurifyLuckyBag;
extern NSString * const kFxPurifyFollowRooms;
extern NSString * const kFxPurifyCardParty;
extern NSString * const kFxPurifyCardMask;
extern NSString * const kFxPurifyCardTavern;
extern NSString * const kFxPurifyCardLoveBell;
extern NSString * const kFxPurifyCardGroup;
extern NSString * const kFxPurifyCardCampus;
extern NSString * const kFxPurifyCardLab;
extern NSString * const kFxPurifyCardVoice;
extern NSString * const kFxPurifyCardSoul;
extern NSString * const kFxBlockScreenshotAudit;
extern NSString * const kSoulConfigDidImportNotification;

NSString *SoulFXPath(NSString *name);
BOOL SoulDef(NSString *key);
BOOL SoulPurifyItemOn(NSString *key, BOOL defaultOn);
BOOL SoulPurifyStoredOn(NSString *key, BOOL defaultOn);
void SoulSaveSwitch(NSString *key, BOOL on);

// Serialize debug output with changes to the logging preference.
NSObject *SoulLogMonitor(void);

typedef NS_ENUM(NSInteger, SoulTimeScopeMode) {
    SoulTimeScopeBarOnly = 0,
    SoulTimeScopeCompact = 1,
    SoulTimeScopeFull = 2,
};

extern NSString * const kFxMessageTime;
extern const NSInteger kSoulTimeStyleCustom;
NSInteger SoulTimeStyle(void);
void SoulSetTimeStyle(NSInteger style);
NSString *SoulCustomTimePattern(void);
BOOL SoulValidateTimePattern(NSString *pattern, NSString **normalizedOut);
BOOL SoulSetCustomTimePattern(NSString *pattern);
SoulTimeScopeMode SoulTimeScope(void);
void SoulSetTimeScope(SoulTimeScopeMode scope);
BOOL SoulHideNativeTimeBar(void);
void SoulSetHideNativeTimeBar(BOOL hide);

NSString *SoulExportConfigJSON(NSInteger *exportedCount);
BOOL SoulValidateConfigJSON(NSString *json, NSInteger *validCount, NSString **errorOut);
BOOL SoulImportConfigJSON(NSString *json, NSInteger *appliedCount, NSString **errorOut);
