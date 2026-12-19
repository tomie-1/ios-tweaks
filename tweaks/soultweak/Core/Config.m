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
NSString * const kFxNoCloseFriend = @"soulfx_no_close_friend";
NSString * const kFxClearNotif    = @"soulfx_clear_notif";
NSString * const kFxVoiceUnlock   = @"soulfx_voice_unlock";
NSString * const kFxPurifyUI            = @"soulfx_purify_ui";
NSString * const kFxPurifyGlobalPopup   = @"soulfx_purify_global_popup";
NSString * const kFxPurifyFloatingBall  = @"soulfx_purify_floating_ball";
NSString * const kFxPurifyChatGuide     = @"soulfx_purify_chat_guide";
NSString * const kFxPurifyTunTun        = @"soulfx_purify_tuntun";
NSString * const kFxPurifyLuckyBag      = @"soulfx_purify_lucky_bag";
NSString * const kFxPurifyFollowRooms   = @"soulfx_purify_follow_rooms";
NSString * const kFxPurifyCardParty     = @"soulfx_purify_card_party";
NSString * const kFxPurifyCardMask      = @"soulfx_purify_card_mask";
NSString * const kFxPurifyCardTavern    = @"soulfx_purify_card_tavern";
NSString * const kFxPurifyCardLoveBell  = @"soulfx_purify_card_lovebell";
NSString * const kFxPurifyCardGroup     = @"soulfx_purify_card_group";
NSString * const kFxPurifyCardCampus    = @"soulfx_purify_card_campus";
NSString * const kFxPurifyCardLab       = @"soulfx_purify_card_lab";
NSString * const kFxPurifyCardVoice     = @"soulfx_purify_card_voice";
NSString * const kFxPurifyCardSoul      = @"soulfx_purify_card_soul";
NSString * const kFxBlockScreenshotAudit = @"soulfx_block_screenshot_audit";
NSString * const kSoulConfigDidImportNotification = @"SoulFXConfigDidImportNotification";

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
    // 旧版分开的日志偏好不自动开启调试，保留用户已有的统一开关；同步清理已移除的旧键。
    [gSoulCfg removeObjectsForKeys:@[@"soul_fx_net_log_v1", @"soulfx_net_log", @"soulfx_file_log", @"soulfx_auto_read"]];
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
BOOL SoulPurifyStoredOn(NSString *key, BOOL defaultOn) {
    SoulCfgLoad();
    [gSoulCfgLock lock];
    id val = gSoulCfg[key];
    BOOL v = (val == nil) ? defaultOn : [val boolValue];
    [gSoulCfgLock unlock];
    return v;
}
BOOL SoulPurifyItemOn(NSString *key, BOOL defaultOn) {
    if (!SoulDef(kFxPurifyUI)) return NO;
    return SoulPurifyStoredOn(key, defaultOn);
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
static NSString * const kTimeCustomPatternKey = @"soulfx_time_custom_pattern";

const NSInteger kSoulTimeStyleCustom = 5;
static const NSInteger kTimeStyleCount = 6;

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

BOOL SoulValidateTimePattern(NSString *pattern, NSString **normalizedOut) {
    if (![pattern isKindOfClass:NSString.class]) return NO;
    NSString *trimmed = [pattern stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!trimmed.length || trimmed.length > 40) return NO;
    NSCharacterSet *ctrl = NSCharacterSet.controlCharacterSet;
    if ([trimmed rangeOfCharacterFromSet:ctrl].location != NSNotFound) return NO;
    NSCharacterSet *tokens = [NSCharacterSet characterSetWithCharactersInString:@"yMdHhms"];
    if ([trimmed rangeOfCharacterFromSet:tokens].location == NSNotFound) return NO;
    NSDateFormatter *fmt = [NSDateFormatter new];
    fmt.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    fmt.dateFormat = trimmed;
    NSString *sample = [fmt stringFromDate:NSDate.date];
    if (!sample.length || sample.length > 64) return NO;
    if (normalizedOut) *normalizedOut = trimmed;
    return YES;
}

NSString *SoulCustomTimePattern(void) {
    SoulCfgLoad();
    [gSoulCfgLock lock];
    id value = gSoulCfg[kTimeCustomPatternKey];
    [gSoulCfgLock unlock];
    NSString *normalized = nil;
    if (SoulValidateTimePattern(value, &normalized)) return normalized;
    return @"MM/dd HH:mm:ss";
}

BOOL SoulSetCustomTimePattern(NSString *pattern) {
    NSString *normalized = nil;
    if (!SoulValidateTimePattern(pattern, &normalized)) return NO;
    SoulCfgLoad();
    [gSoulCfgLock lock];
    gSoulCfg[kTimeCustomPatternKey] = normalized;
    SoulCfgSave();
    [gSoulCfgLock unlock];
    return YES;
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

#pragma mark - 白名单配置导出与导入（不含日志、撤回记录与账号数据）

static NSArray<NSString *> *SoulExportableBoolKeys(void) {
    static NSArray<NSString *> *keys;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        keys = @[
            kDiceEnabledKey, kFxAutoVoiceText, kFxMessageTime, kFxAntiRecall,
            kFxOwnRecall, kFxNoCloseFriend, kFxGiftFree, kFxEtiquetteFree,
            kFxBlockRead, kFxBlockInput, kFxBlockScreenshotAudit, kFxClearNotif,
            kFxSaveNoWM, kFxShareHome, kFxPickerFree, kFxSnapUnlock,
            kFxNoSplashAd, kFxNoAds, kFxPurifyUI,
            kFxPurifyGlobalPopup, kFxPurifyFloatingBall, kFxPurifyChatGuide,
            kFxPurifyTunTun, kFxPurifyLuckyBag, kFxPurifyFollowRooms,
            kFxPurifyCardParty, kFxPurifyCardMask, kFxPurifyCardTavern,
            kFxPurifyCardLoveBell, kFxPurifyCardGroup, kFxPurifyCardCampus,
            kFxPurifyCardLab, kFxPurifyCardVoice, kFxPurifyCardSoul,
            kFxNoTeenPopup, kFxMuteMatchBgm, kFxVoiceUnlock, kFxDebugLog
        ];
    });
    return keys;
}

NSString *SoulExportConfigJSON(NSInteger *exportedCount) {
    SoulCfgLoad();
    NSMutableDictionary *switches = [NSMutableDictionary dictionary];
    NSInteger count = 0;
    static NSSet<NSString *> *defaultTruePurify;
    static dispatch_once_t dtOnce;
    dispatch_once(&dtOnce, ^{
        defaultTruePurify = [NSSet setWithArray:@[
            kFxPurifyGlobalPopup, kFxPurifyFloatingBall, kFxPurifyChatGuide,
            kFxPurifyTunTun, kFxPurifyLuckyBag, kFxPurifyFollowRooms
        ]];
    });
    [gSoulCfgLock lock];
    for (NSString *key in SoulExportableBoolKeys()) {
        id val = gSoulCfg[key];
        BOOL b = (val == nil) ? [defaultTruePurify containsObject:key] : [val boolValue];
        switches[key] = @(b);
        count++;
    }
    id styleVal = gSoulCfg[kTimeStyleKey];
    NSInteger style = [styleVal isKindOfClass:NSNumber.class] ? [styleVal integerValue] : 0;
    if (style < 0 || style >= kTimeStyleCount) style = 0;
    id scopeVal = gSoulCfg[kTimeScopeKey];
    NSInteger scope = [scopeVal isKindOfClass:NSNumber.class] ? [scopeVal integerValue] : SoulTimeScopeCompact;
    if (scope < SoulTimeScopeBarOnly || scope > SoulTimeScopeFull) scope = SoulTimeScopeCompact;
    BOOL hideNative = [gSoulCfg[kTimeHideNativeKey] boolValue];
    NSString *customPattern = nil;
    if (!SoulValidateTimePattern(gSoulCfg[kTimeCustomPatternKey], &customPattern)) {
        customPattern = @"MM/dd HH:mm:ss";
    }
    [gSoulCfgLock unlock];

    NSDictionary *payload = @{
        @"format": @"soultweak.config",
        @"version": @1,
        @"switches": switches,
        @"time": @{
            @"style": @(style),
            @"scope": @(scope),
            @"hide_native": @(hideNative),
            @"custom_pattern": customPattern
        }
    };
    NSError *err = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:payload
                                                   options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys
                                                     error:&err];
    if (!data || err) return nil;
    if (exportedCount) *exportedCount = count;
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

static NSDictionary *SoulParseConfigPayload(NSString *json, NSInteger *validCount, NSString **errorOut) {
    if (![json isKindOfClass:NSString.class]) {
        if (errorOut) *errorOut = @"剪贴板内容为空";
        return nil;
    }
    NSString *trimmed = [json stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!trimmed.length) {
        if (errorOut) *errorOut = @"剪贴板内容为空";
        return nil;
    }
    NSError *err = nil;
    id obj = [NSJSONSerialization JSONObjectWithData:[trimmed dataUsingEncoding:NSUTF8StringEncoding]
                                             options:0 error:&err];
    if (err || ![obj isKindOfClass:NSDictionary.class]) {
        if (errorOut) *errorOut = @"不是有效的 JSON 配置";
        return nil;
    }
    NSDictionary *root = (NSDictionary *)obj;
    if (![root[@"format"] isEqual:@"soultweak.config"]) {
        if (errorOut) *errorOut = @"配置格式不匹配（缺少 soultweak.config 标识）";
        return nil;
    }
    NSSet<NSString *> *allowed = [NSSet setWithArray:SoulExportableBoolKeys()];
    NSMutableDictionary *staged = [NSMutableDictionary dictionary];
    id switches = root[@"switches"];
    if ([switches isKindOfClass:NSDictionary.class]) {
        [(NSDictionary *)switches enumerateKeysAndObjectsUsingBlock:^(id key, id val, BOOL *stop) {
            if (![key isKindOfClass:NSString.class] || ![allowed containsObject:key]) return;
            if (![val isKindOfClass:NSNumber.class]) return;
            staged[key] = @([val boolValue]);
        }];
    }
    id timeObj = root[@"time"];
    if ([timeObj isKindOfClass:NSDictionary.class]) {
        NSDictionary *t = (NSDictionary *)timeObj;
        if ([t[@"style"] isKindOfClass:NSNumber.class]) {
            NSInteger s = [t[@"style"] integerValue];
            if (s >= 0 && s < kTimeStyleCount) staged[kTimeStyleKey] = @(s);
        }
        if ([t[@"scope"] isKindOfClass:NSNumber.class]) {
            NSInteger sc = [t[@"scope"] integerValue];
            if (sc >= SoulTimeScopeBarOnly && sc <= SoulTimeScopeFull) staged[kTimeScopeKey] = @(sc);
        }
        if ([t[@"hide_native"] isKindOfClass:NSNumber.class]) {
            staged[kTimeHideNativeKey] = @([t[@"hide_native"] boolValue]);
        }
        NSString *norm = nil;
        if (SoulValidateTimePattern(t[@"custom_pattern"], &norm)) {
            staged[kTimeCustomPatternKey] = norm;
        }
    }
    if (!staged.count) {
        if (errorOut) *errorOut = @"未找到可导入的有效配置项";
        return nil;
    }
    if (validCount) *validCount = (NSInteger)staged.count;
    return staged;
}

BOOL SoulValidateConfigJSON(NSString *json, NSInteger *validCount, NSString **errorOut) {
    return SoulParseConfigPayload(json, validCount, errorOut) != nil;
}

BOOL SoulImportConfigJSON(NSString *json, NSInteger *appliedCount, NSString **errorOut) {
    NSInteger count = 0;
    NSDictionary *staged = SoulParseConfigPayload(json, &count, errorOut);
    if (!staged) return NO;
    SoulCfgLoad();
    @synchronized (SoulLogMonitor()) {
        [gSoulCfgLock lock];
        [staged enumerateKeysAndObjectsUsingBlock:^(NSString *key, id val, BOOL *stop) {
            gSoulCfg[key] = val;
        }];
        SoulCfgSave();
        [gSoulCfgLock unlock];
    }
    if (appliedCount) *appliedCount = count;
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:kSoulConfigDidImportNotification object:nil];
    });
    return YES;
}
