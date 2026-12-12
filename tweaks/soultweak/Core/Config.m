#import "Config.h"

// 统一命名：soulfx_<功能>（不带版本后缀；改名走 SoulCfgMigrate 迁移）
NSString * const kDiceEnabledKey     = @"soulfx_dice_enabled";
NSString * const kRecallBlockedKey   = @"soulfx_recall_blocked";
NSString * const kLegacyRecallBlockedKey = @"soul_fx_recall_blocked_v1";

NSString * const kFxSnapUnlock    = @"soulfx_snap_unlock";
NSString * const kFxSaveNoWM      = @"soulfx_save_nowm";
NSString * const kFxShareHome     = @"soulfx_share_home";
NSString * const kFxAntiRecall    = @"soulfx_anti_recall";
NSString * const kFxOwnRecall     = @"soulfx_own_recall";
NSString * const kFxMuteMatchBgm  = @"soulfx_mute_match_bgm";
NSString * const kFxBlockInput    = @"soulfx_block_input";
NSString * const kFxGiftFree      = @"soulfx_gift_free";
NSString * const kFxEtiquetteFree = @"soulfx_etiquette_free";
NSString * const kFxDebugLog      = @"soulfx_debug_log";

// —— 2026-10-08 新增批次 ——
NSString * const kFxPickerFree    = @"soulfx_picker_free";
NSString * const kFxNoSplashAd    = @"soulfx_no_splash_ad";
NSString * const kFxNoTeenPopup   = @"soulfx_no_teen_popup";
NSString * const kFxNoAds         = @"soulfx_no_ads";
NSString * const kFxAutoVoiceText = @"soulfx_auto_voice_text";
NSString * const kFxBlockRead     = @"soulfx_block_read";
NSString * const kFxAutoRead      = @"soulfx_auto_read";
NSString * const kFxNoCloseFriend = @"soulfx_no_close_friend";
NSString * const kFxClearNotif    = @"soulfx_clear_notif";
NSString * const kFxVoiceUnlock   = @"soulfx_voice_unlock";

#pragma mark - 插件独立目录（不写 App 自身配置）

// 插件所有数据统一放在 <App容器>/Library/Preferences/SoulFX/
//   config.plist  开关配置
//   soulfx.log    调试日志（开关打开后才写）
//   recall.plist  防撤回角标记录
//   skip.txt      调试跳过分组
static NSString *SoulFXDir(void) {
    static NSString *dir = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dir = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Preferences/SoulFX"];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir
                                  withIntermediateDirectories:YES attributes:nil error:NULL];
    });
    return dir;
}
NSString *SoulFXPath(NSString *name) {
    return [SoulFXDir() stringByAppendingPathComponent:name];
}

static NSMutableDictionary *gSoulCfg = nil;
static NSLock *gSoulCfgLock = nil;

// 旧键名 -> 新键名（v1 时代用 soul_ / soul_fx_ 前缀 + _v1 后缀）
static NSDictionary<NSString *, NSString *> *SoulLegacyKeyMap(void) {
    static NSDictionary *m = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        m = @{ @"soul_dice_tweak_enabled_v1": kDiceEnabledKey,
               @"soul_fx_snap_unlock_v1": kFxSnapUnlock,
               @"soul_fx_snap_multi_v1": kFxSnapUnlock,
               @"soul_fx_save_nowm_v1": kFxSaveNoWM,
               @"soul_fx_share_free_v1": kFxSaveNoWM,
               @"soul_fx_share_home_v1": kFxShareHome,
               @"soul_fx_anti_recall_v1": kFxAntiRecall,
               @"soul_fx_own_recall_v1": kFxOwnRecall,
               @"soul_fx_mute_match_bgm_v1": kFxMuteMatchBgm,
               @"soul_fx_block_input_v1": kFxBlockInput,
               @"soul_fx_block_view_v1": kFxBlockInput,
               @"soul_fx_gift_free_v1": kFxGiftFree,
               @"soul_fx_qiyu_free_v1": kFxGiftFree,
               @"soul_fx_etiquette_free_v1": kFxEtiquetteFree,
               @"soulfx_snap_multi": kFxSnapUnlock,
               @"soulfx_share_free": kFxSaveNoWM,
               @"soulfx_block_view": kFxBlockInput,
               @"soulfx_qiyu_free": kFxGiftFree,
               @"soulfx_group_recall": kFxAntiRecall };
    });
    return m;
}

// 启动时把旧键名统一成新键名，来源三处：现有 config.plist、App 自身 NSUserDefaults、旧 suite。
// 幂等：新键已存在就只删旧键；日期类键是字符串，按原类型保留。
static void SoulCfgMigrate(void) {
    // 旧版分开的日志偏好不自动开启调试，保留用户已有的统一开关。
    [gSoulCfg removeObjectsForKeys:@[@"soul_fx_net_log_v1", @"soulfx_net_log", @"soulfx_file_log"]];
    NSUserDefaults *std = [NSUserDefaults standardUserDefaults];
    NSUserDefaults *old = [[NSUserDefaults alloc] initWithSuiteName:@"com.soulapp.soulfx"];
    [SoulLegacyKeyMap() enumerateKeysAndObjectsUsingBlock:^(NSString *oldKey, NSString *newKey, BOOL *stop) {
        if (gSoulCfg[newKey] == nil) {
            id v = gSoulCfg[oldKey];
            if (v == nil) v = [std objectForKey:oldKey];
            if (v == nil) v = [old objectForKey:oldKey];
            if (v != nil) gSoulCfg[newKey] = [v isKindOfClass:[NSString class]] ? v : @([v boolValue]);
        }
        [gSoulCfg removeObjectForKey:oldKey];
    }];
    NSDictionary *rec = [NSDictionary dictionaryWithContentsOfFile:SoulFXPath(@"recall.plist")];
    if (rec[kRecallBlockedKey] == nil) {
        id arr = rec[kLegacyRecallBlockedKey];
        if (arr == nil) arr = [old arrayForKey:kLegacyRecallBlockedKey];
        if ([arr isKindOfClass:[NSArray class]] && [arr count]) {
            [@{kRecallBlockedKey: arr} writeToFile:SoulFXPath(@"recall.plist") atomically:YES];
        }
    }
}

static void SoulCfgLoad(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gSoulCfgLock = [NSLock new];
        NSDictionary *saved = [NSDictionary dictionaryWithContentsOfFile:SoulFXPath(@"config.plist")];
        gSoulCfg = saved ? [saved mutableCopy] : [NSMutableDictionary dictionary];
        SoulCfgMigrate();
        [gSoulCfg writeToFile:SoulFXPath(@"config.plist") atomically:YES];
    });
}
static void SoulCfgSave(void) {
    [gSoulCfg writeToFile:SoulFXPath(@"config.plist") atomically:YES];
}

BOOL SoulDef(NSString *key) {
    SoulCfgLoad();
    [gSoulCfgLock lock];
    BOOL v = [gSoulCfg[key] boolValue];
    [gSoulCfgLock unlock];
    return v;
}
NSObject *SoulLogMonitor(void) {
    static NSObject *monitor;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ monitor = [NSObject new]; });
    return monitor;
}

static void SoulStoreNumber(NSString *key, NSNumber *value) {
    SoulCfgLoad();
    [gSoulCfgLock lock];
    gSoulCfg[key] = value;
    SoulCfgSave();
    [gSoulCfgLock unlock];
}

void SoulSaveSwitch(NSString *key, BOOL on) {
    if ([key isEqualToString:kFxDebugLog]) {
        @synchronized (SoulLogMonitor()) { SoulStoreNumber(key, @(on)); }
    } else {
        SoulStoreNumber(key, @(on));
    }
}

NSString * const kFxMessageTime = @"soulfx_message_time";
static NSString * const kTimeStyleKey = @"soulfx_time_style";
static NSString * const kTimeScopeKey = @"soulfx_time_scope";
static NSString * const kTimeHideNativeKey = @"soulfx_time_hide_native";

static const NSInteger kTimeStyleCount = 5;

NSInteger SoulTimeStyle(void) {
    SoulCfgLoad();
    [gSoulCfgLock lock];
    id value = gSoulCfg[kTimeStyleKey];
    NSInteger style = [value isKindOfClass:NSNumber.class] ? [value integerValue] : 0;
    [gSoulCfgLock unlock];
    if (style < 0 || style >= kTimeStyleCount) style = 0;
    return style;
}

void SoulSetTimeStyle(NSInteger style) {
    if (style < 0 || style >= kTimeStyleCount) style = 0;
    SoulStoreNumber(kTimeStyleKey, @(style));
}

SoulTimeScopeMode SoulTimeScope(void) {
    SoulCfgLoad();
    [gSoulCfgLock lock];
    id value = gSoulCfg[kTimeScopeKey];
    NSInteger scope = [value isKindOfClass:NSNumber.class] ? [value integerValue] : SoulTimeScopeCompact;
    [gSoulCfgLock unlock];
    if (scope < SoulTimeScopeBarOnly || scope > SoulTimeScopeFull) scope = SoulTimeScopeCompact;
    return (SoulTimeScopeMode)scope;
}

void SoulSetTimeScope(SoulTimeScopeMode scope) {
    if (scope < SoulTimeScopeBarOnly || scope > SoulTimeScopeFull) scope = SoulTimeScopeCompact;
    SoulStoreNumber(kTimeScopeKey, @(scope));
}

BOOL SoulHideNativeTimeBar(void) {
    SoulCfgLoad();
    [gSoulCfgLock lock];
    BOOL v = [gSoulCfg[kTimeHideNativeKey] boolValue];
    [gSoulCfgLock unlock];
    return v;
}

void SoulSetHideNativeTimeBar(BOOL hide) {
    SoulStoreNumber(kTimeHideNativeKey, @(hide));
}
