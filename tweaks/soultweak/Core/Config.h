#import <Foundation/Foundation.h>

// 配置键（常规无前缀命名；旧版 soulfx_* / soul_fx_*_v1 启动时自动迁移）
extern NSString * const kSoulDiceEnabled;
extern NSString * const kSoulRecallBlocked;
extern NSString * const kSoulLegacyRecallBlocked;

extern NSString * const kSoulSnapUnlock;
extern NSString * const kSoulSaveNoWM;
extern NSString * const kSoulShareHome;
extern NSString * const kSoulAntiRecall;
extern NSString * const kSoulOwnRecall;
extern NSString * const kSoulMuteMatchBgm;
extern NSString * const kSoulBlockInput;
extern NSString * const kSoulGiftFree;
extern NSString * const kSoulEtiquetteFree;
extern NSString * const kSoulDebugLog;

extern NSString * const kSoulPickerFree;
extern NSString * const kSoulNoSplashAd;
extern NSString * const kSoulNoTeenPopup;
extern NSString * const kSoulNoAds;
extern NSString * const kSoulAutoVoiceText;
extern NSString * const kSoulBlockRead;
extern NSString * const kSoulNoCloseFriend;
extern NSString * const kSoulClearNotif;
extern NSString * const kSoulVoiceUnlock;
extern NSString * const kSoulPurifyUI;
extern NSString * const kSoulPurifyGlobalPopup;
extern NSString * const kSoulPurifyFloatingBall;
extern NSString * const kSoulPurifyChatGuide;
extern NSString * const kSoulPurifyTunTun;
extern NSString * const kSoulPurifyLuckyBag;
extern NSString * const kSoulPurifyFollowRooms;
extern NSString * const kSoulPurifyCardParty;
extern NSString * const kSoulPurifyCardMask;
extern NSString * const kSoulPurifyCardTavern;
extern NSString * const kSoulPurifyCardLoveBell;
extern NSString * const kSoulPurifyCardExplore;
extern NSString * const kSoulPurifyCardVoice;
extern NSString * const kSoulPurifyCardSoul;
extern NSString * const kSoulBlockScreenshotAudit;
extern NSString * const kSoulConfigDidImportNotification;

NSString *SoulDataPath(NSString *name);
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

extern NSString * const kSoulMessageTime;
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
