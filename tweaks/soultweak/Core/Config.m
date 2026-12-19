#import "Config.h"

NSString * const kSoulDiceEnabled         = @"dice_enabled";
NSString * const kSoulRecallBlocked       = @"recall_blocked";
NSString * const kSoulLegacyRecallBlocked = @"soul_fx_recall_blocked_v1";

NSString * const kSoulSnapUnlock          = @"snap_unlock";
NSString * const kSoulSaveNoWM            = @"save_nowm";
NSString * const kSoulShareHome           = @"share_home";
NSString * const kSoulAntiRecall          = @"anti_recall";
NSString * const kSoulOwnRecall           = @"own_recall";
NSString * const kSoulMuteMatchBgm        = @"mute_match_bgm";
NSString * const kSoulBlockInput          = @"block_input";
NSString * const kSoulGiftFree            = @"gift_free";
NSString * const kSoulEtiquetteFree       = @"etiquette_free";
NSString * const kSoulDebugLog            = @"debug_log";

NSString * const kSoulPickerFree          = @"picker_free";
NSString * const kSoulNoSplashAd          = @"no_splash_ad";
NSString * const kSoulNoTeenPopup         = @"no_teen_popup";
NSString * const kSoulNoAds               = @"no_ads";
NSString * const kSoulAutoVoiceText       = @"auto_voice_text";
NSString * const kSoulBlockRead           = @"block_read";
NSString * const kSoulNoCloseFriend       = @"no_close_friend";
NSString * const kSoulClearNotif          = @"clear_notif";
NSString * const kSoulVoiceUnlock         = @"voice_unlock";
NSString * const kSoulPurifyUI            = @"purify_ui";
NSString * const kSoulPurifyGlobalPopup   = @"purify_global_popup";
NSString * const kSoulPurifyFloatingBall  = @"purify_floating_ball";
NSString * const kSoulPurifyChatGuide     = @"purify_chat_guide";
NSString * const kSoulPurifyTunTun        = @"purify_tuntun";
NSString * const kSoulPurifyLuckyBag      = @"purify_lucky_bag";
NSString * const kSoulPurifyFollowRooms   = @"purify_follow_rooms";
NSString * const kSoulPurifyCardParty     = @"purify_card_party";
NSString * const kSoulPurifyCardMask      = @"purify_card_mask";
NSString * const kSoulPurifyCardTavern    = @"purify_card_tavern";
NSString * const kSoulPurifyCardLoveBell  = @"purify_card_lovebell";
NSString * const kSoulPurifyCardExplore   = @"purify_card_explore";
NSString * const kSoulPurifyCardVoice     = @"purify_card_voice";
NSString * const kSoulPurifyCardSoul      = @"purify_card_soul";
NSString * const kSoulBlockScreenshotAudit = @"block_screenshot_audit";
NSString * const kSoulConfigDidImportNotification = @"SoulTweakConfigDidImportNotification";

NSString * const kSoulMessageTime         = @"message_time";
static NSString * const kTimeStyleKey         = @"time_style";
static NSString * const kTimeScopeKey         = @"time_scope";
static NSString * const kTimeHideNativeKey    = @"time_hide_native";
static NSString * const kTimeCustomPatternKey = @"time_custom_pattern";

const NSInteger kSoulTimeStyleCustom = 5;
static const NSInteger kTimeStyleCount = 6;

#pragma mark - 插件独立目录（不写 App 自身配置）

// 插件所有数据统一放在 <App容器>/Library/Preferences/SoulTweak/
//   config.plist   开关配置
//   soultweak.log  调试日志（开关打开后才写）
//   recall.plist   防撤回角标记录
//   skip.txt       调试跳过分组
static NSString *SoulDataDir(void) {
    static NSString *dir = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *prefs = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Preferences"];
        dir = [prefs stringByAppendingPathComponent:@"SoulTweak"];
        [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
        // 首次升级自动迁移旧 SoulFX 目录文件（不丢失现有配置与撤回记录）
        NSString *legacyDir = [prefs stringByAppendingPathComponent:@"SoulFX"];
        if ([fm fileExistsAtPath:legacyDir]) {
            for (NSString *name in @[@"config.plist", @"recall.plist", @"skip.txt"]) {
                NSString *src = [legacyDir stringByAppendingPathComponent:name];
                NSString *dst = [dir stringByAppendingPathComponent:name];
                if ([fm fileExistsAtPath:src] && ![fm fileExistsAtPath:dst]) {
                    [fm copyItemAtPath:src toPath:dst error:NULL];
                }
            }
        }
    });
    return dir;
}

NSString *SoulDataPath(NSString *name) {
    return [SoulDataDir() stringByAppendingPathComponent:name];
}

static NSMutableDictionary *gSoulCfg = nil;
static NSLock *gSoulCfgLock = nil;

// 兼容旧版键名（soulfx_* 与 v1 soul_fx_*_v1）
static NSDictionary<NSString *, NSString *> *SoulLegacyKeyMap(void) {
    static NSDictionary *m = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        m = @{
            @"soul_dice_tweak_enabled_v1": kSoulDiceEnabled,
            @"soul_fx_snap_unlock_v1": kSoulSnapUnlock,
            @"soul_fx_snap_multi_v1": kSoulSnapUnlock,
            @"soul_fx_save_nowm_v1": kSoulSaveNoWM,
            @"soul_fx_share_free_v1": kSoulSaveNoWM,
            @"soul_fx_share_home_v1": kSoulShareHome,
            @"soul_fx_anti_recall_v1": kSoulAntiRecall,
            @"soul_fx_own_recall_v1": kSoulOwnRecall,
            @"soul_fx_mute_match_bgm_v1": kSoulMuteMatchBgm,
            @"soul_fx_block_input_v1": kSoulBlockInput,
            @"soul_fx_block_view_v1": kSoulBlockInput,
            @"soul_fx_gift_free_v1": kSoulGiftFree,
            @"soul_fx_qiyu_free_v1": kSoulGiftFree,
            @"soul_fx_etiquette_free_v1": kSoulEtiquetteFree,
            @"soulfx_dice_enabled": kSoulDiceEnabled,
            @"soulfx_snap_unlock": kSoulSnapUnlock,
            @"soulfx_snap_multi": kSoulSnapUnlock,
            @"soulfx_save_nowm": kSoulSaveNoWM,
            @"soulfx_share_free": kSoulSaveNoWM,
            @"soulfx_share_home": kSoulShareHome,
            @"soulfx_anti_recall": kSoulAntiRecall,
            @"soulfx_group_recall": kSoulAntiRecall,
            @"soulfx_own_recall": kSoulOwnRecall,
            @"soulfx_mute_match_bgm": kSoulMuteMatchBgm,
            @"soulfx_block_input": kSoulBlockInput,
            @"soulfx_block_view": kSoulBlockInput,
            @"soulfx_gift_free": kSoulGiftFree,
            @"soulfx_qiyu_free": kSoulGiftFree,
            @"soulfx_etiquette_free": kSoulEtiquetteFree,
            @"soulfx_debug_log": kSoulDebugLog,
            @"soulfx_picker_free": kSoulPickerFree,
            @"soulfx_no_splash_ad": kSoulNoSplashAd,
            @"soulfx_no_teen_popup": kSoulNoTeenPopup,
            @"soulfx_no_ads": kSoulNoAds,
            @"soulfx_auto_voice_text": kSoulAutoVoiceText,
            @"soulfx_block_read": kSoulBlockRead,
            @"soulfx_no_close_friend": kSoulNoCloseFriend,
            @"soulfx_clear_notif": kSoulClearNotif,
            @"soulfx_voice_unlock": kSoulVoiceUnlock,
            @"soulfx_message_time": kSoulMessageTime,
            @"soulfx_time_style": kTimeStyleKey,
            @"soulfx_time_scope": kTimeScopeKey,
            @"soulfx_time_hide_native": kTimeHideNativeKey,
            @"soulfx_time_custom_pattern": kTimeCustomPatternKey,
            @"soulfx_block_screenshot_audit": kSoulBlockScreenshotAudit,
            @"soulfx_purify_ui": kSoulPurifyUI,
            @"soulfx_purify_global_popup": kSoulPurifyGlobalPopup,
            @"soulfx_purify_floating_ball": kSoulPurifyFloatingBall,
            @"soulfx_purify_chat_guide": kSoulPurifyChatGuide,
            @"soulfx_purify_tuntun": kSoulPurifyTunTun,
            @"soulfx_purify_lucky_bag": kSoulPurifyLuckyBag,
            @"soulfx_purify_follow_rooms": kSoulPurifyFollowRooms,
            @"soulfx_purify_card_party": kSoulPurifyCardParty,
            @"soulfx_purify_card_mask": kSoulPurifyCardMask,
            @"soulfx_purify_card_tavern": kSoulPurifyCardTavern,
            @"soulfx_purify_card_lovebell": kSoulPurifyCardLoveBell,
            @"soulfx_purify_card_voice": kSoulPurifyCardVoice,
            @"soulfx_purify_card_soul": kSoulPurifyCardSoul
        };
    });
    return m;
}

static void SoulCfgMigrate(void) {
    // 清理已废弃的旧日志与已合并拆分的旧叠卡键（保持干净，不自动误开调试日志）
    [gSoulCfg removeObjectsForKeys:@[
        @"soul_fx_net_log_v1", @"soulfx_net_log", @"soulfx_file_log", @"soulfx_auto_read",
        @"soulfx_purify_card_group", @"soulfx_purify_card_campus", @"soulfx_purify_card_lab"
    ]];
    NSUserDefaults *std = [NSUserDefaults standardUserDefaults];
    NSUserDefaults *old = [[NSUserDefaults alloc] initWithSuiteName:@"com.soulapp.soulfx"];
    NSSet *intKeys = [NSSet setWithArray:@[kTimeStyleKey, kTimeScopeKey]];
    [SoulLegacyKeyMap() enumerateKeysAndObjectsUsingBlock:^(NSString *oldKey, NSString *newKey, BOOL *stop) {
        if (gSoulCfg[newKey] == nil) {
            id v = gSoulCfg[oldKey];
            if (v == nil) v = [std objectForKey:oldKey];
            if (v == nil) v = [old objectForKey:oldKey];
            if (v != nil) {
                if ([v isKindOfClass:NSString.class]) {
                    gSoulCfg[newKey] = v;
                } else if ([intKeys containsObject:newKey]) {
                    gSoulCfg[newKey] = @([v integerValue]);
                } else {
                    gSoulCfg[newKey] = @([v boolValue]);
                }
            }
        }
        [gSoulCfg removeObjectForKey:oldKey];
    }];
    NSDictionary *rec = [NSDictionary dictionaryWithContentsOfFile:SoulDataPath(@"recall.plist")];
    if (rec[kSoulRecallBlocked] == nil) {
        id arr = rec[@"soulfx_recall_blocked"] ?: rec[kSoulLegacyRecallBlocked];
        if (arr == nil) arr = [old arrayForKey:kSoulLegacyRecallBlocked];
        if ([arr isKindOfClass:[NSArray class]] && [arr count]) {
            [@{kSoulRecallBlocked: arr} writeToFile:SoulDataPath(@"recall.plist") atomically:YES];
        }
    }
}

static void SoulCfgLoad(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gSoulCfgLock = [NSLock new];
        NSDictionary *saved = [NSDictionary dictionaryWithContentsOfFile:SoulDataPath(@"config.plist")];
        gSoulCfg = saved ? [saved mutableCopy] : [NSMutableDictionary dictionary];
        SoulCfgMigrate();
        [gSoulCfg writeToFile:SoulDataPath(@"config.plist") atomically:YES];
    });
}

static void SoulCfgSave(void) {
    [gSoulCfg writeToFile:SoulDataPath(@"config.plist") atomically:YES];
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
    if (!SoulDef(kSoulPurifyUI)) return NO;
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
    if ([key isEqualToString:kSoulDebugLog]) {
        @synchronized (SoulLogMonitor()) { SoulStoreNumber(key, @(on)); }
    } else {
        SoulStoreNumber(key, @(on));
    }
}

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
            kSoulDiceEnabled, kSoulAutoVoiceText, kSoulMessageTime, kSoulAntiRecall,
            kSoulOwnRecall, kSoulNoCloseFriend, kSoulGiftFree, kSoulEtiquetteFree,
            kSoulBlockRead, kSoulBlockInput, kSoulBlockScreenshotAudit, kSoulClearNotif,
            kSoulSaveNoWM, kSoulShareHome, kSoulPickerFree, kSoulSnapUnlock,
            kSoulNoSplashAd, kSoulNoAds, kSoulPurifyUI,
            kSoulPurifyGlobalPopup, kSoulPurifyFloatingBall, kSoulPurifyChatGuide,
            kSoulPurifyTunTun, kSoulPurifyLuckyBag, kSoulPurifyFollowRooms,
            kSoulPurifyCardParty, kSoulPurifyCardMask, kSoulPurifyCardTavern,
            kSoulPurifyCardLoveBell, kSoulPurifyCardExplore,
            kSoulPurifyCardVoice, kSoulPurifyCardSoul,
            kSoulNoTeenPopup, kSoulMuteMatchBgm, kSoulVoiceUnlock, kSoulDebugLog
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
            kSoulPurifyGlobalPopup, kSoulPurifyFloatingBall, kSoulPurifyChatGuide,
            kSoulPurifyTunTun, kSoulPurifyLuckyBag, kSoulPurifyFollowRooms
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
        @"version": @2,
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
    NSDictionary<NSString *, NSString *> *legacy = SoulLegacyKeyMap();
    NSMutableDictionary *staged = [NSMutableDictionary dictionary];
    id switches = root[@"switches"];
    if ([switches isKindOfClass:NSDictionary.class]) {
        [(NSDictionary *)switches enumerateKeysAndObjectsUsingBlock:^(id key, id val, BOOL *stop) {
            if (![key isKindOfClass:NSString.class] || ![val isKindOfClass:NSNumber.class]) return;
            NSString *k = (NSString *)key;
            if (![allowed containsObject:k]) k = legacy[k];
            if (!k || ![allowed containsObject:k]) return;
            staged[k] = @([val boolValue]);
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
