//
//  LoonBatchTweak.m — Loon 插件/规则批量管理
//  在每个列表页右下角加「批量」按钮，打开自建多选页，读取当前配置的模型后批量处理。
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <CommonCrypto/CommonDigest.h>
#import <QuartzCore/QuartzCore.h>
#import <math.h>

#pragma mark - 日志

static void LBL(NSString *fmt, ...) {
    @try {
        va_list ap; va_start(ap, fmt);
        NSString *s = [[NSString alloc] initWithFormat:fmt arguments:ap];
        va_end(ap);
        NSString *line = [NSString stringWithFormat:@"%@ %@\n", [NSDate date], s];
        NSString *p = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/loonbatch.log"];
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:p];
        if (!fh) {
            [[NSFileManager defaultManager] createFileAtPath:p contents:nil attributes:nil];
            fh = [NSFileHandle fileHandleForWritingAtPath:p];
        }
        [fh seekToEndOfFile];
        [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
        [fh closeFile];
        NSLog(@"[LoonBatch] %@", s);
    } @catch (NSException *e) {}
}

#pragma mark - Loon 模型的最小声明（按运行时 selector 调用）

@interface LNPlugin : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *tag;
@property (nonatomic, copy) NSString *pluginName;
@property (nonatomic, copy) NSString *remoteUrl;
@property (nonatomic, assign) BOOL enable;
@property (nonatomic, assign) BOOL pin;
@end

@interface LNRule : NSObject
@property (nonatomic, copy) NSString *key;
@property (nonatomic, copy) NSString *strategyName;
@property (nonatomic, copy) NSString *playload;
@property (nonatomic, assign) NSInteger resourceType;
@end

@interface LNRemoteRule : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *desc;
@property (nonatomic, copy) NSString *remoteUrl;
@property (nonatomic, copy) NSString *strategyName;
@property (nonatomic, copy) NSString *tag;
@end

@interface LNDCConfigModel : NSObject
@property (nonatomic, strong) NSArray *plugins;
@property (nonatomic, strong) NSArray *localRule;
@property (nonatomic, strong) NSArray *remoteRules;
@property (nonatomic, strong) NSArray *proxys;
@property (nonatomic, strong) NSArray *remoteProxys;
@property (nonatomic, copy) NSString *fileName;
- (void)saveConfigPlayload;
@end

@interface LNDataManager : NSObject
+ (instancetype)shareInstance;
- (LNDCConfigModel *)currentConfigModel;
- (NSString *)currentConfigFileName;
- (id)configParser;
- (BOOL)saveConfig:(BOOL)flag;
- (void)postChangeNoti;
@end

@interface LNRuleArchieveManager : NSObject
+ (instancetype)shareInstance;
- (void)deletePluginRules:(id)plugin;
@end

#pragma mark - 工具

static id msg0(id o, NSString *s) {
    if (!o) return nil;
    SEL sel = NSSelectorFromString(s);
    if (![o respondsToSelector:sel]) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(o, sel); } @catch (NSException *e) { return nil; }
}
static void msgv(id o, NSString *s) {
    if (!o) return;
    SEL sel = NSSelectorFromString(s);
    if (![o respondsToSelector:sel]) return;
    @try { ((void (*)(id, SEL))objc_msgSend)(o, sel); } @catch (NSException *e) {}
}
static void msg1(id o, NSString *s, id arg) {
    if (!o) return;
    SEL sel = NSSelectorFromString(s);
    if (![o respondsToSelector:sel]) return;
    @try { ((void (*)(id, SEL, id))objc_msgSend)(o, sel, arg); } @catch (NSException *e) {}
}
static BOOL msg3(id o, NSString *s, id a, id b, BOOL c) {
    if (!o) return NO;
    SEL sel = NSSelectorFromString(s);
    if (![o respondsToSelector:sel]) return NO;
    @try {
        ((void (*)(id, SEL, id, id, BOOL))objc_msgSend)(o, sel, a, b, c);
        return YES;
    } @catch (NSException *e) {
        return NO;
    }
}
static NSString *strv(id o, NSString *s) {
    @try { id v = msg0(o, s); return [v isKindOfClass:[NSString class]] ? v : nil; } @catch (NSException *e) { return nil; }
}
static BOOL boolv(id o, NSString *s) {
    if (!o) return NO;
    SEL sel = NSSelectorFromString(s);
    if (![o respondsToSelector:sel]) return NO;
    @try { return ((BOOL (*)(id, SEL))objc_msgSend)(o, sel); } @catch (NSException *e) { return NO; }
}
static NSInteger intv(id o, NSString *s) {
    if (!o) return 0;
    SEL sel = NSSelectorFromString(s);
    if (![o respondsToSelector:sel]) return 0;
    @try { return ((NSInteger (*)(id, SEL))objc_msgSend)(o, sel); } @catch (NSException *e) { return 0; }
}
static BOOL setBoolv(id o, NSString *s, BOOL v) {
    if (!o) return NO;
    SEL sel = NSSelectorFromString(s);
    if (![o respondsToSelector:sel]) return NO;
    @try { ((void (*)(id, SEL, BOOL))objc_msgSend)(o, sel, v); return YES; } @catch (NSException *e) { return NO; }
}

static BOOL boolIvar(id obj, const char *name) {
    if (!obj) return NO;
    @try {
        Class cls = object_getClass(obj);
        while (cls) {
            Ivar iv = class_getInstanceVariable(cls, name);
            if (iv) {
                const char *type = ivar_getTypeEncoding(iv);
                if (type && type[0] && type[0] != 'c' && type[0] != 'B' && type[0] != 'b') return NO;
                ptrdiff_t off = ivar_getOffset(iv);
                return *(BOOL *)((char *)(__bridge void *)obj + off);
            }
            cls = class_getSuperclass(cls);
        }
    } @catch (NSException *e) {}
    return NO;
}

static BOOL ptrContains(NSArray *arr, id item) {
    for (id x in arr) if (x == item) return YES;
    return NO;
}
static void ptrToggle(NSMutableArray *arr, id item) {
    NSUInteger i = NSNotFound;
    for (NSUInteger j = 0; j < arr.count; j++) if (arr[j] == item) { i = j; break; }
    if (i == NSNotFound) [arr addObject:item]; else [arr removeObjectAtIndex:i];
}
static NSArray *arrayByRemovingPtrs(NSArray *src, NSArray *remove) {
    NSMutableArray *out = [NSMutableArray array];
    for (id x in src ?: @[]) if (!ptrContains(remove, x)) [out addObject:x];
    return out;
}

// 按对象身份求差集，保留重复项的真实删除数量；不要用 isEqual:，规则/插件可能重写相等判断。
static NSArray *removedItemsByIdentity(NSArray *before, NSArray *after) {
    NSMapTable *remaining = [NSMapTable mapTableWithKeyOptions:
        NSPointerFunctionsOpaqueMemory | NSPointerFunctionsOpaquePersonality
        valueOptions:NSPointerFunctionsStrongMemory];
    for (id x in after ?: @[]) {
        NSNumber *count = [remaining objectForKey:x];
        [remaining setObject:@(count.unsignedIntegerValue + 1) forKey:x];
    }
    NSMutableArray *removed = [NSMutableArray array];
    for (id x in before ?: @[]) {
        NSNumber *count = [remaining objectForKey:x];
        NSUInteger n = count.unsignedIntegerValue;
        if (n > 0) [remaining setObject:@(n - 1) forKey:x];
        else [removed addObject:x];
    }
    return removed;
}

#pragma mark - 插件原生名称

static NSURL *loonGroupURL(void) {
    static NSURL *url;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        @try {
            url = [[NSFileManager defaultManager]
                containerURLForSecurityApplicationGroupIdentifier:@"group.com.ruikq.decar"];
        } @catch (NSException *e) { url = nil; }
    });
    return url;
}

static NSString *md5Hex(NSString *s) {
    if (!s.length) return nil;
    const char *utf8 = s.UTF8String;
    if (!utf8) return nil;
    unsigned char digest[CC_MD5_DIGEST_LENGTH];
    CC_MD5(utf8, (CC_LONG)strlen(utf8), digest);
    NSMutableString *out = [NSMutableString stringWithCapacity:CC_MD5_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_MD5_DIGEST_LENGTH; i++) [out appendFormat:@"%02x", digest[i]];
    return out;
}

static NSString *trimmed(NSString *s) {
    return [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSString *nameInPluginText(NSString *text) {
    if (!text.length) return nil;
    NSArray *lines = [text componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
    for (NSString *line in lines) {
        NSString *t = trimmed(line);
        if (![t hasPrefix:@"#!name"]) continue;
        NSRange eq = [t rangeOfString:@"="];
        if (eq.location == NSNotFound) continue;
        NSString *v = trimmed([t substringFromIndex:eq.location + 1]);
        v = [v stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"\"'"]];
        if (v.length) return v;
    }
    return nil;
}

static NSString *pluginNameFromDisk(NSString *url) {
    NSString *hash = md5Hex(url);
    NSURL *group = loonGroupURL();
    if (!group || !hash.length) return nil;
    NSArray *dirs = @[@"remotePlugin", @"privatePlugin"];
    NSArray *exts = @[@"lpx", @"plugin"];
    for (NSString *d in dirs) {
        for (NSString *e in exts) {
            NSURL *f = [[[group URLByAppendingPathComponent:d isDirectory:YES]
                          URLByAppendingPathComponent:hash] URLByAppendingPathExtension:e];
            NSData *data = [NSData dataWithContentsOfURL:f options:NSDataReadingMappedIfSafe error:NULL];
            if (!data.length) continue;
            NSUInteger len = MIN(data.length, (NSUInteger)65536);
            NSData *head = (len == data.length) ? data : [data subdataWithRange:NSMakeRange(0, len)];
            NSString *text = [[NSString alloc] initWithData:head encoding:NSUTF8StringEncoding];
            NSString *name = nameInPluginText(text);
            if (name.length) return name;
        }
    }
    return nil;
}

static NSString *pluginNativeName(NSString *url) {
    if (!url.length) return nil;
    static NSMutableDictionary *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });
    @synchronized (cache) {
        NSString *cached = cache[url];
        if (cached.length) return cached;
        NSString *name = pluginNameFromDisk(url);
        if (name.length) cache[url] = name;
        return name;
    }
}

static BOOL looksLikeHash(NSString *s) {
    if (s.length != 32) return NO;
    for (NSUInteger i = 0; i < s.length; i++) {
        unichar c = [s characterAtIndex:i];
        if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F'))) return NO;
    }
    return YES;
}

static id pluginObject(id p) {
    id o = msg0(p, @"plugin");
    return o ?: p;
}

static NSString *pluginURLForObject(id p) {
    id o = pluginObject(p);
    NSString *u = strv(o, @"remoteUrl") ?: strv(p, @"remoteUrl");
    if (!u.length) {
        NSString *line = msg0(o, @"generatePlayload");
        NSString *first = [[line componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]] firstObject];
        u = trimmed([[first ?: @"" componentsSeparatedByString:@","] firstObject]);
    }
    return u;
}

static BOOL pluginItemsEqual(id a, id b) {
    if (a == b) return YES;
    id pa = pluginObject(a), pb = pluginObject(b);
    if (pa == pb) return YES;
    NSString *ua = strv(pa, @"remoteUrl") ?: strv(a, @"remoteUrl");
    NSString *ub = strv(pb, @"remoteUrl") ?: strv(b, @"remoteUrl");
    return ua.length && ub.length && [ua isEqualToString:ub];
}

static NSArray *arrayByRemovingPlugins(NSArray *src, NSArray *remove) {
    NSMutableArray *out = [NSMutableArray array];
    for (id x in src ?: @[]) {
        BOOL hit = NO;
        for (id y in remove) {
            if (pluginItemsEqual(x, y)) { hit = YES; break; }
        }
        if (!hit) [out addObject:x];
    }
    return out;
}

// 规则页的条目有时是包着 Rule/RemoteRule 的壳，启用状态在里层对象上。
static id toggleObject(id item) {
    id t = pluginObject(item);
    if (!t || t == item) {
        id inner = msg0(item, @"remoteRule") ?: msg0(item, @"rule");
        if (inner) t = inner;
    }
    return t ?: item;
}

static BOOL itemEnabled(id item) {
    id t = toggleObject(item);
    if ([t respondsToSelector:NSSelectorFromString(@"enable")]) return boolv(t, @"enable");
    if ([t respondsToSelector:NSSelectorFromString(@"enabled")]) return boolv(t, @"enabled");
    return NO;
}

static BOOL itemSetEnabled(id item, BOOL enable) {
    id t = toggleObject(item);
    if ([t respondsToSelector:NSSelectorFromString(@"setEnable:")]) return setBoolv(t, @"setEnable:", enable);
    if ([t respondsToSelector:NSSelectorFromString(@"setEnabled:")]) return setBoolv(t, @"setEnabled:", enable);
    return NO;
}

static BOOL itemCanToggle(id item) {
    id t = toggleObject(item);
    return [t respondsToSelector:NSSelectorFromString(@"setEnable:")]
        || [t respondsToSelector:NSSelectorFromString(@"setEnabled:")];
}

static BOOL isRemoteProxy(id x) {
    Class c = NSClassFromString(@"RemoteProxy");
    return c && [x isKindOfClass:c];
}

static NSString *pluginTitle(id p) {
    id o = pluginObject(p);
    NSString *tag = strv(o, @"tag");
    if (tag.length && !looksLikeHash(tag)) return tag;
    NSString *pn = strv(o, @"pluginName");
    if (pn.length && ![pn isEqualToString:@"local"] && !looksLikeHash(pn)) return pn;
    NSString *url = strv(o, @"remoteUrl");
    NSString *name = pluginNativeName(url);
    if (!name.length || [name isEqualToString:@"local"]) {
        NSString *file = [url lastPathComponent].stringByDeletingPathExtension;
        if (file.length && !looksLikeHash(file)) name = file;
    }
    if (!name.length) name = strv(o, @"name");
    return name.length ? name : @"(未命名插件)";
}

static NSString *pluginSubtitle(id p) {
    id o = pluginObject(p);
    return strv(o, @"remoteUrl") ?: @"";
}

static NSString *ruleTitle(id r) {
    NSString *s = strv(r, @"playload");
    if (!s.length) {
        NSString *k = strv(r, @"key"), *p = strv(r, @"strategyName");
        if (k.length && p.length) s = [NSString stringWithFormat:@"%@ → %@", k, p];
        else s = k;
    }
    return s.length ? s : @"(空规则)";
}

static NSString *remoteRuleTitle(id r) {
    NSString *s = strv(r, @"name");
    if (!s.length || looksLikeHash(s)) s = strv(r, @"tag");
    if (!s.length) s = [strv(r, @"remoteUrl") lastPathComponent];
    return s.length ? s : @"(未命名远程规则)";
}

static NSString *remoteRuleSubtitle(id r) {
    NSMutableArray *a = [NSMutableArray array];
    NSString *u = strv(r, @"remoteUrl");
    if (u.length) [a addObject:u];
    NSString *p = strv(r, @"strategyName");
    if (p.length) [a addObject:p];
    NSString *d = strv(r, @"desc");
    if (d.length) [a addObject:d];
    return [a componentsJoinedByString:@" · "];
}

static NSString *localNodePayload(id n) {
    NSString *v = strv(n, @"playload");
    if (!v.length) v = msg0(n, @"generateLoonFormat");
    v = trimmed(v);
    if (!v.length) return nil;
    NSRange eq = [v rangeOfString:@"="];
    NSRange comma = [v rangeOfString:@","];
    if (eq.location != NSNotFound && (comma.location == NSNotFound || eq.location < comma.location))
        v = trimmed([v substringFromIndex:eq.location + 1]);
    return v.length ? v : nil;
}

static NSDictionary<NSString *, NSString *> *gLocalNodeAliases;
static NSString *configFilePath(LNDCConfigModel *config);

static void reloadLocalNodeAliases(LNDCConfigModel *config) {
    NSMutableDictionary *aliases = [NSMutableDictionary dictionary];
    NSString *path = configFilePath(config);
    NSError *err = nil;
    NSString *text = path.length ? [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:&err] : nil;
    BOOL inProxy = NO;
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSString *t = trimmed(line);
        if ([t hasPrefix:@"["] && [t hasSuffix:@"]"]) {
            inProxy = [t caseInsensitiveCompare:@"[Proxy]"] == NSOrderedSame;
            continue;
        }
        if (!inProxy || !t.length || [t hasPrefix:@"#"]) continue;
        NSRange eq = [t rangeOfString:@"="];
        if (eq.location == NSNotFound) continue;
        NSString *name = trimmed([t substringToIndex:eq.location]);
        NSString *payload = trimmed([t substringFromIndex:eq.location + 1]);
        if (name.length && payload.length) aliases[payload] = name;
    }
    gLocalNodeAliases = aliases;
}

static NSString *nodeConfigName(id n) {
    NSString *payload = localNodePayload(n);
    NSString *alias = payload.length ? gLocalNodeAliases[payload] : nil;
    if (alias.length) return alias;
    NSString *s = strv(n, @"name");
    if (!s.length) s = strv(n, @"remarks");
    if (!s.length) s = strv(n, @"proxyName");
    return s;
}

static NSString *nodeTitle(id n) {
    NSString *s = nodeConfigName(n);
    return s.length ? s : @"(未命名节点)";
}

static NSString *nodeSubtitle(id n) {
    NSMutableArray *a = [NSMutableArray array];
    NSString *proto = strv(n, @"protocol");
    if (proto.length) [a addObject:proto];
    NSString *host = strv(n, @"serverAddress");
    NSInteger port = intv(n, @"serverPort");
    if (host.length) [a addObject:(port > 0 ? [NSString stringWithFormat:@"%@:%ld", host, (long)port] : host)];
    NSString *url = strv(n, @"remoteUrl");
    if (url.length) [a addObject:url];
    return [a componentsJoinedByString:@" · "];
}

static id dataManager(void) {
    Class c = NSClassFromString(@"DataManager");
    if (!c) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(c, sel_registerName("shareInstance"));
}
static id ruleManager(void) {
    Class c = NSClassFromString(@"RuleArchieveManager");
    if (!c) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(c, sel_registerName("shareInstance"));
}

static LNDCConfigModel *currentConfig(void) {
    Class dmc = NSClassFromString(@"DataManager");
    if (!dmc) return nil;
    id dm = ((id (*)(id, SEL))objc_msgSend)(dmc, sel_registerName("shareInstance"));
    id c = msg0(dm, @"currentConfigModel");
    return [c isKindOfClass:NSClassFromString(@"DCConfigModel")] ? c : nil;
}

static LNDCConfigModel *configFromObject(id obj) {
    if (!obj) return nil;
    Class modelClass = NSClassFromString(@"DCConfigModel");
    if (!modelClass) return nil;
    @try {
        id c = msg0(obj, @"configModel");
        if ([c isKindOfClass:modelClass]) return c;
    } @catch (NSException *e) {}
    @try {
        SEL sel = NSSelectorFromString(@"currentConfigModel");
        if ([obj respondsToSelector:sel]) {
            id c = ((id (*)(id, SEL))objc_msgSend)(obj, sel);
            if ([c isKindOfClass:modelClass]) return c;
        }
    } @catch (NSException *e) {}
    // Swift VC 的 currentConfigModel 通常是 Swift 存储属性，KVC 取不到时读 ivar。
    @try {
        Class cls = object_getClass(obj);
        while (cls) {
            Ivar iv = class_getInstanceVariable(cls, "configModel");
            if (!iv) iv = class_getInstanceVariable(cls, "currentConfigModel");
            if (iv) {
                id c = object_getIvar(obj, iv);
                if ([c isKindOfClass:modelClass]) return c;
                break;
            }
            cls = class_getSuperclass(cls);
        }
    } @catch (NSException *e) {}
    return nil;
}
static LNDCConfigModel *configForHost(id host) {
    LNDCConfigModel *c = currentConfig();
    if (c) return c;
    c = configFromObject(host);
    if (c) return c;
    return currentConfig();
}

// Loon 3.5.x 的正式保存链路：DataManager 会把内存模型同步进当前草稿、解析器、
// 配置文件、iCloud 文档和 KVS 列表。单独调用 saveConfigPlayload 只更新模型里的
// 行文本，绕开草稿与同步状态时，重启后会被旧配置覆盖。
static id currentConfigParser(void) {
    id parser = msg0(dataManager(), @"configParser");
    if (!parser) return nil;
    id configs = msg0(parser, @"configs");
    return [configs isKindOfClass:[NSArray class]] ? parser : nil;
}

static NSMutableArray *configParserConfigs(void) {
    id configs = msg0(currentConfigParser(), @"configs");
    return [configs isKindOfClass:[NSMutableArray class]] ? configs : nil;
}

static BOOL nativeConfigSaveAvailable(LNDCConfigModel *config) {
    id dm = dataManager();
    return config && currentConfig() == config && dm && currentConfigParser() && configParserConfigs() &&
        [dm respondsToSelector:NSSelectorFromString(@"saveConfig:")];
}

static BOOL nativeSaveCurrentConfig(LNDCConfigModel *config) {
    id dm = dataManager();
    if (!config || currentConfig() != config || !dm || !currentConfigParser()) return NO;
    SEL sel = NSSelectorFromString(@"saveConfig:");
    if (![dm respondsToSelector:sel]) return NO;
    Method method = class_getInstanceMethod([dm class], sel);
    const char *types = method ? method_getTypeEncoding(method) : NULL;
    if (!types) return NO;
    @try {
        // 传 NO 与 Loon 原生插件排序、启停、删除保持一致：写入后同步 iCloud 并刷新 KVS。
        if (types[0] == 'v') {
            ((void (*)(id, SEL, BOOL))objc_msgSend)(dm, sel, NO);
            LBL(@"原生保存完成");
            return YES;
        }
        if (types[0] != 'B' && types[0] != 'c') return NO;
        BOOL ok = ((BOOL (*)(id, SEL, BOOL))objc_msgSend)(dm, sel, NO);
        LBL(@"原生保存%@", ok ? @"成功" : @"失败");
        return ok;
    } @catch (NSException *e) {
        LBL(@"原生保存异常 %@", e);
        return NO;
    }
}

static BOOL saveConfigModelOnly(LNDCConfigModel *config) {
    if (!config) return NO;
    @try {
        [config saveConfigPlayload];
        return YES;
    } @catch (NSException *e) {
        LBL(@"保存异常 %@", e);
        return NO;
    }
}

static BOOL backupConfig(LNDCConfigModel *config) {
    @try {
        NSString *fileName = strv(config, @"fileName");
        if (!fileName.length) fileName = msg0(dataManager(), @"currentConfigFileName");
        if (!fileName.length) { LBL(@"备份失败：没有配置文件名"); return NO; }
        NSURL *group = loonGroupURL();
        if (!group) { LBL(@"备份失败：没有 App Group"); return NO; }
        NSURL *src = [[group URLByAppendingPathComponent:@"config"] URLByAppendingPathComponent:fileName.lastPathComponent];
        if (![[NSFileManager defaultManager] fileExistsAtPath:src.path]) { LBL(@"备份失败：配置文件不存在"); return NO; }
        NSString *dir = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/LoonBatch"];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
        NSDateFormatter *df = [[NSDateFormatter alloc] init];
        df.dateFormat = @"yyyyMMdd-HHmmss-SSS";
        NSString *dst = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-%@",
            [df stringFromDate:[NSDate date]], fileName.lastPathComponent]];
        NSError *err = nil;
        if ([[NSFileManager defaultManager] copyItemAtURL:src toURL:[NSURL fileURLWithPath:dst] error:&err]) {
            LBL(@"已备份配置 %@", dst);
            return YES;
        }
        LBL(@"备份失败 %@", err);
    } @catch (NSException *e) { LBL(@"备份异常 %@", e); }
    return NO;
}

static NSString *configFilePath(LNDCConfigModel *config) {
    @try {
        NSString *fileName = strv(config, @"fileName");
        if (!fileName.length) fileName = msg0(dataManager(), @"currentConfigFileName");
        NSURL *group = loonGroupURL();
        if (!fileName.length || !group) return nil;
        return [[[group URLByAppendingPathComponent:@"config"]
                 URLByAppendingPathComponent:fileName.lastPathComponent] path];
    } @catch (NSException *e) { return nil; }
}

// saveConfigPlayload 在插件数组缩短时会把首项重复写回；保存后按链接清理 [Plugin] 段。
static NSUInteger gPluginRepairGeneration;
static BOOL repairPluginSection(NSString *path, NSSet *removedURLs, NSInteger *changedOut) {
    if (changedOut) *changedOut = 0;
    if (!path.length) return NO;
    NSError *err = nil;
    NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:&err];
    if (!text) { LBL(@"读取配置失败 %@", err); return NO; }
    NSMutableArray *out = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    BOOL inPlugin = NO;
    NSInteger changed = 0;
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSString *t = trimmed(line);
        if (t.length >= 2 && [t hasPrefix:@"["] && [t hasSuffix:@"]"]) {
            inPlugin = [t caseInsensitiveCompare:@"[Plugin]"] == NSOrderedSame;
            [out addObject:line];
            continue;
        }
        if (inPlugin && t.length) {
            NSString *url = trimmed([[t componentsSeparatedByString:@","] firstObject]);
            if (url.length && [removedURLs containsObject:url]) { changed++; continue; }
            if (url.length && [seen containsObject:t]) { changed++; continue; }
            if (url.length) [seen addObject:t];
        }
        [out addObject:line];
    }
    if (changed) {
        NSString *fixed = [out componentsJoinedByString:@"\n"];
        if ([fixed writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:&err]) {
            LBL(@"已修复插件配置 %ld 行", (long)changed);
            if (changedOut) *changedOut = changed;
            return YES;
        }
        LBL(@"修复插件配置失败 %@", err);
        return NO;
    }
    return YES;
}

static NSUInteger gPluginOrderGeneration;

// 把旧行里的 enabled=... 改写为内存中的状态。
//
// 重排时如果直接搬旧文件的整行，Loon 刚由 saveConfigPlayload 写下的启用状态
// 就会被旧值覆盖——表现就是禁用后重启又变回启用。所以 enabled 一律以内存
// 模型为准：已有该参数就换掉它的值，没有就补在末尾。
//
// 位置沿用第一个参数（URL）不变，因此按逗号切分即可：配置里的参数值
// （tag、img-url、policy）都不含逗号。
static NSString *lineWithEnabled(NSString *line, BOOL enabled) {
    if (!line.length) return line;
    BOOL hasCR = [line hasSuffix:@"\r"];
    NSString *core = hasCR ? [line substringToIndex:line.length - 1] : line;
    NSString *want = enabled ? @"enabled=true" : @"enabled=false";
    NSMutableArray<NSString *> *parts = [[core componentsSeparatedByString:@","] mutableCopy];
    BOOL replaced = NO;
    for (NSUInteger i = 0; i < parts.count; i++) {
        NSString *item = trimmed(parts[i]);
        NSRange eq = [item rangeOfString:@"="];
        if (eq.location == NSNotFound) continue;
        NSString *key = trimmed([item substringToIndex:eq.location]).lowercaseString;
        if (![key isEqualToString:@"enabled"]) continue;
        if (replaced) {
            // 同一行里重复写了两遍 enabled：只保留第一处。
            [parts removeObjectAtIndex:i];
            i--;
            continue;
        }
        // 只保留前导空白；不能把尾随空格/\r算进 lead，否则会拼出 eenabled=true。
        NSString *raw = parts[i];
        NSUInteger leadLen = 0;
        while (leadLen < raw.length) {
            unichar c = [raw characterAtIndex:leadLen];
            if (c != ' ' && c != '\t') break;
            leadLen++;
        }
        parts[i] = [[raw substringToIndex:leadLen] stringByAppendingString:want];
        replaced = YES;
    }
    if (!replaced) {
        // 行尾若有多余逗号或空白，先清掉再接参数，避免生成 ",, enabled" 或 " , enabled"。
        while (parts.count && !trimmed(parts.lastObject).length) [parts removeLastObject];
        if (parts.count) {
            NSString *last = parts.lastObject;
            NSUInteger end = last.length;
            while (end > 0) {
                unichar c = [last characterAtIndex:end - 1];
                if (c != ' ' && c != '\t') break;
                end--;
            }
            if (end < last.length) parts[parts.count - 1] = [last substringToIndex:end];
        }
        // 与文件里其余行的写法一致：参数之间用 ", " 分隔。
        [parts addObject:[@" " stringByAppendingString:want]];
    }
    NSString *out = [parts componentsJoinedByString:@","];
    return hasCR ? [out stringByAppendingString:@"\r"] : out;
}

// saveConfigPlayload 不保证按内存数组写回插件顺序；按 config.plugins 重排 [Plugin] 段。
static BOOL reorderPluginSection(NSString *path, NSArray *plugins) {
    if (!path.length) return NO;
    NSError *err = nil;
    NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:&err];
    if (!text) { LBL(@"读取配置失败 %@", err); return NO; }
    NSMutableArray *lines = [[text componentsSeparatedByString:@"\n"] mutableCopy];
    NSInteger start = NSNotFound, end = NSNotFound;
    for (NSInteger i = 0; i < (NSInteger)lines.count; i++) {
        NSString *t = trimmed(lines[(NSUInteger)i]);
        if (!(t.length >= 2 && [t hasPrefix:@"["] && [t hasSuffix:@"]"])) continue;
        if ([t caseInsensitiveCompare:@"[Plugin]"] == NSOrderedSame) start = i + 1;
        else if (start != NSNotFound) { end = i; break; }
    }
    if (start == NSNotFound) return NO;
    if (end == NSNotFound) end = (NSInteger)lines.count;
    NSMutableDictionary *byURL = [NSMutableDictionary dictionary];
    NSMutableArray *other = [NSMutableArray array];
    for (NSInteger i = start; i < end; i++) {
        NSString *line = lines[(NSUInteger)i];
        NSString *t = trimmed(line);
        if (!t.length || [t hasPrefix:@"#"]) { [other addObject:line]; continue; }
        NSString *url = trimmed([[t componentsSeparatedByString:@","] firstObject]);
        if (!url.length) { [other addObject:line]; continue; }
        NSMutableArray *bucket = byURL[url];
        if (!bucket) { bucket = [NSMutableArray array]; byURL[url] = bucket; }
        [bucket addObject:line];
    }
    NSMutableArray *body = [NSMutableArray array];
    for (id p in plugins ?: @[]) {
        NSString *url = pluginURLForObject(p);
        NSMutableArray *bucket = url.length ? byURL[url] : nil;
        NSString *line = bucket.count ? bucket[0] : nil;
        if (line) [bucket removeObjectAtIndex:0];
        if (!line.length) {
            NSString *generated = msg0(pluginObject(p), @"generatePlayload");
            NSString *first = [[generated componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]] firstObject];
            line = trimmed(first);
        }
        if (!line.length && url.length)
            line = [NSString stringWithFormat:@"%@, enabled=%@", url, itemEnabled(p) ? @"true" : @"false"];
        if (line.length) [body addObject:lineWithEnabled(line, itemEnabled(p))];
    }
    [body addObjectsFromArray:other];
    NSArray *rebuilt = [lines subarrayWithRange:NSMakeRange(0, (NSUInteger)start)];
    NSMutableArray *out = [rebuilt mutableCopy];
    [out addObjectsFromArray:body];
    [out addObjectsFromArray:[lines subarrayWithRange:NSMakeRange((NSUInteger)end, lines.count - (NSUInteger)end)]];
    NSString *fixed = [out componentsJoinedByString:@"\n"];
    if ([fixed isEqualToString:text]) return YES;
    if (![fixed writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:&err]) {
        LBL(@"写入插件顺序失败 %@", err);
        return NO;
    }
    LBL(@"已保存插件顺序 %lu 项", (unsigned long)[plugins count]);
    return YES;
}

#pragma mark - 规则/节点段落同步

// 插件、规则、节点最终都要落到同一个 .lcf。saveConfigPlayload 负责把内存模型
// 写盘，但不保证按内存数组顺序排列，也不一定把远程项的 enabled 状态写回对应
// 行。这里按模型重排段落、同步 enabled，让原生页面重新 initData 后看到一致的
// 结果；删除时再按 key 丢掉已经不在模型里的残留行。

static NSString *headerForKind(NSString *kind) {
    if ([kind isEqualToString:@"plugins"]) return @"[Plugin]";
    if ([kind isEqualToString:@"localRules"]) return @"[Rule]";
    if ([kind isEqualToString:@"remoteRules"]) return @"[Remote Rule]";
    if ([kind isEqualToString:@"localNodes"]) return @"[Proxy]";
    if ([kind isEqualToString:@"remoteProxies"]) return @"[Remote Proxy]";
    return nil;
}

static BOOL kindIsRemote(NSString *kind) {
    return [kind isEqualToString:@"remoteRules"] || [kind isEqualToString:@"remoteProxies"];
}

static id ruleInnerObject(id item) {
    return msg0(item, @"remoteRule") ?: msg0(item, @"rule") ?: item;
}

static NSString *remoteRuleField(NSArray<NSString *> *parts, NSString *field) {
    NSString *prefix = [field stringByAppendingString:@"="];
    for (NSUInteger i = 1; i < parts.count; i++) {
        NSString *p = trimmed(parts[i]);
        if ([p hasPrefix:prefix]) return trimmed([p substringFromIndex:prefix.length]);
    }
    return nil;
}

static NSString *remoteRuleKey(NSString *url, NSString *policy, NSString *tag) {
    if (!url.length) return nil;
    if (!policy.length && !tag.length) return url;
    return [NSString stringWithFormat:@"%@|%@|%@", url, policy ?: @"", tag ?: @""];
}

static NSString *remoteRuleLineKey(NSString *line) {
    NSArray<NSString *> *parts = [line componentsSeparatedByString:@","];
    NSString *url = parts.count ? trimmed(parts.firstObject) : nil;
    return remoteRuleKey(url, remoteRuleField(parts, @"policy"), remoteRuleField(parts, @"tag"));
}

static NSString *remoteRuleItemKey(id item) {
    id inner = ruleInnerObject(item);
    NSString *url = strv(inner, @"remoteUrl") ?: strv(item, @"remoteUrl") ?: strv(inner, @"url");
    NSString *policy = strv(inner, @"strategyName") ?: strv(inner, @"policy");
    NSString *tag = strv(inner, @"tag");
    return remoteRuleKey(url, policy, tag);
}

// 配置行的稳定标识：插件用 URL；远程规则用 URL + 策略 + tag；订阅用 URL；
// 本地节点用完整连接内容；本地规则用整行文本。
static NSString *keyForConfigLine(NSString *kind, NSString *line) {
    NSString *t = trimmed(line);
    if (!t.length || [t hasPrefix:@"#"]) return nil;
    if ([kind isEqualToString:@"remoteRules"]) return remoteRuleLineKey(t);
    if ([kind isEqualToString:@"plugins"])
        return trimmed([[t componentsSeparatedByString:@","] firstObject]);
    if ([kind isEqualToString:@"remoteProxies"]) {
        // "名字 = url, 参数..."：订阅名字可能改，URL 不会，用 URL 做标识更稳。
        NSRange eq = [t rangeOfString:@"="];
        if (eq.location == NSNotFound) return nil;
        NSString *rhs = trimmed([t substringFromIndex:eq.location + 1]);
        return trimmed([[rhs componentsSeparatedByString:@","] firstObject]);
    }
    if ([kind isEqualToString:@"localNodes"]) {
        NSRange eq = [t rangeOfString:@"="];
        if (eq.location == NSNotFound) return nil;
        NSString *payload = trimmed([t substringFromIndex:eq.location + 1]);
        return payload.length ? payload : nil;
    }
    return t;
}

static NSString *keyForItem(NSString *kind, id item) {
    if ([kind isEqualToString:@"plugins"]) return pluginURLForObject(item);
    if ([kind isEqualToString:@"remoteRules"]) {
        NSString *key = remoteRuleItemKey(item);
        if (key.length) return key;
        return remoteRuleTitle(ruleInnerObject(item));
    }
    if ([kind isEqualToString:@"localRules"]) {
        NSString *p = strv(ruleInnerObject(item), @"playload");
        return p.length ? trimmed(p) : nil;
    }
    if ([kind isEqualToString:@"remoteProxies"]) {
        NSString *u = strv(item, @"remoteUrl") ?: strv(item, @"url");
        if (u.length) return u;
    }
    if ([kind isEqualToString:@"localNodes"]) return localNodePayload(item);
    NSString *name = strv(item, @"proxyName");
    if (!name.length) name = strv(item, @"remarks");
    if (!name.length) name = strv(item, @"name");
    return name.length ? name : nil;
}

// 删除时按稳定 key 从数组里剔除，避免页面给的是包装对象、和配置数组里的
// 元素不是同一个指针时删不干净。
static NSArray *arrayByRemovingKeys(NSArray *src, NSString *kind, NSSet *keys) {
    if (!src) return @[];
    if (!keys.count) return src;
    NSMutableArray *out = [NSMutableArray array];
    for (id x in src) {
        NSString *k = keyForItem(kind, x);
        if (k.length && [keys containsObject:k]) continue;
        [out addObject:x];
    }
    return out;
}

static NSString *generatedLineForItem(NSString *kind, id item) {
    if ([kind isEqualToString:@"plugins"]) {
        NSString *g = msg0(pluginObject(item), @"generatePlayload");
        NSString *first = [[g componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]] firstObject];
        return trimmed(first);
    }
    if ([kind isEqualToString:@"localRules"]) {
        return strv(ruleInnerObject(item), @"playload");
    }
    if ([kind isEqualToString:@"remoteRules"]) {
        id inner = ruleInnerObject(item);
        NSString *u = strv(inner, @"remoteUrl") ?: strv(item, @"remoteUrl");
        if (!u.length) return nil;
        NSString *policy = strv(inner, @"strategyName") ?: strv(inner, @"policy") ?: @"DIRECT";
        NSString *tag = strv(inner, @"tag") ?: remoteRuleTitle(inner);
        return [NSString stringWithFormat:@"%@, policy=%@, tag=%@, enabled=%@",
                u, policy, tag, itemEnabled(item) ? @"true" : @"false"];
    }
    NSString *name = [kind isEqualToString:@"localNodes"] ? nodeConfigName(item) : strv(item, @"proxyName");
    if (!name.length) name = strv(item, @"remarks");
    if (!name.length) name = strv(item, @"name");
    if ([kind isEqualToString:@"localNodes"]) {
        if (!name.length) return nil;
        NSString *v = strv(item, @"playload");
        if (!v.length) v = msg0(item, @"generateLoonFormat");
        if (!v.length) return nil;
        return [NSString stringWithFormat:@"%@ = %@", name, trimmed(v)];
    }
    NSString *u = strv(item, @"remoteUrl") ?: strv(item, @"url");
    if (!u.length) return nil;
    if (!name.length) name = [u lastPathComponent];
    return [NSString stringWithFormat:@"%@ = %@, enabled=%@",
            name, u, itemEnabled(item) ? @"true" : @"false"];
}

static BOOL rewriteSectionFromItems(NSString *path, NSString *kind, NSArray *items, NSSet *removedKeys) {
    NSString *header = headerForKind(kind);
    if (!path.length || !header.length) return NO;
    // nil 表示模型还没准备好；这时整段重写会把配置清空，直接跳过。
    if (!items) return NO;
    NSError *err = nil;
    NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:&err];
    if (!text) { LBL(@"读取配置失败 %@", err); return NO; }
    NSMutableArray *lines = [[text componentsSeparatedByString:@"\n"] mutableCopy];
    NSInteger start = NSNotFound, end = NSNotFound;
    for (NSInteger i = 0; i < (NSInteger)lines.count; i++) {
        NSString *t = trimmed(lines[(NSUInteger)i]);
        if (!(t.length >= 2 && [t hasPrefix:@"["] && [t hasSuffix:@"]"])) continue;
        if ([t caseInsensitiveCompare:header] == NSOrderedSame) start = i + 1;
        else if (start != NSNotFound) { end = i; break; }
    }
    if (start == NSNotFound) return NO;
    if (end == NSNotFound) end = (NSInteger)lines.count;

    // 每个 key 对应一条记录：前半是紧贴在规则上方的注释/空行，最后一项才是
    // 配置行本身。搬动规则时注释跟着走，也不会被误当成规则内容改写 enabled。
    NSMutableDictionary *byKey = [NSMutableDictionary dictionary];
    NSMutableArray *pending = [NSMutableArray array];
    NSMutableArray *other = [NSMutableArray array];
    for (NSInteger i = start; i < end; i++) {
        NSString *line = lines[(NSUInteger)i];
        NSString *t = trimmed(line);
        if (!t.length || [t hasPrefix:@"#"]) { [pending addObject:line]; continue; }
        NSString *key = keyForConfigLine(kind, line);
        if (!key.length) {
            [other addObjectsFromArray:pending];
            [pending removeAllObjects];
            [other addObject:line];
            continue;
        }
        NSMutableArray *record = [NSMutableArray array];
        [record addObjectsFromArray:pending];
        [pending removeAllObjects];
        [record addObject:line];
        NSMutableArray *bucket = byKey[key];
        if (!bucket) { bucket = [NSMutableArray array]; byKey[key] = bucket; }
        [bucket addObject:record];
    }
    [other addObjectsFromArray:pending];

    NSMutableArray *body = [NSMutableArray array];
    NSMutableSet *used = [NSMutableSet set];
    NSInteger generated = 0;
    for (id item in items ?: @[]) {
        NSString *key = keyForItem(kind, item);
        NSMutableArray *bucket = key.length ? byKey[key] : nil;
        NSString *line = nil;
        if (bucket.count) {
            NSArray *record = bucket[0];
            [bucket removeAllObjects];  // 同一 key 的重复记录只保留一条
            for (NSUInteger j = 0; j + 1 < record.count; j++) [body addObject:record[j]];
            line = record.lastObject;
        }
        if (!line.length) {
            line = generatedLineForItem(kind, item);
            if (line.length) generated++;
        }
        if (!line.length) continue;
        if (kindIsRemote(kind)) line = lineWithEnabled(line, itemEnabled(item));
        [body addObject:line];
        if (key.length) [used addObject:key];
    }
    // 有项在配置里找不到原行时生成的文本未必准确（节点格式尤其绕），宁可这次
    // 不写盘也不要写出半截或重复的段落。正常流程里所有项都应该能匹配到。
    if (generated > 0) {
        LBL(@"%@ 段有 %ld 项未匹配，跳过同步", header, (long)generated);
        return NO;
    }
    for (NSString *key in byKey) {
        if ([used containsObject:key]) continue;
        if (removedKeys && [removedKeys containsObject:key]) continue;
        for (NSArray *record in byKey[key]) [body addObjectsFromArray:record];
    }
    [body addObjectsFromArray:other];

    NSArray *head = [lines subarrayWithRange:NSMakeRange(0, (NSUInteger)start)];
    NSMutableArray *out = [head mutableCopy];
    [out addObjectsFromArray:body];
    [out addObjectsFromArray:[lines subarrayWithRange:NSMakeRange((NSUInteger)end, lines.count - (NSUInteger)end)]];
    NSString *fixed = [out componentsJoinedByString:@"\n"];
    if ([fixed isEqualToString:text]) return YES;
    if (![fixed writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:&err]) {
        LBL(@"写入 %@ 段失败 %@", header, err);
        return NO;
    }
    LBL(@"已同步 %@ 段 %lu 项", header, (unsigned long)[items count]);
    return YES;
}

static NSUInteger gSectionSyncGeneration;

static id configPlayloadForItem(id item) {
    if (!item) return nil;
    id line = msg0(item, @"configPlayload");
    if (line) return line;
    id inner = toggleObject(item);
    if (inner && inner != item) line = msg0(inner, @"configPlayload");
    if (line) return line;
    id plugin = pluginObject(item);
    if (plugin && plugin != item) line = msg0(plugin, @"configPlayload");
    return line;
}

static void assignItemsForKind(LNDCConfigModel *config, NSString *kind, NSArray *items) {
    if (!config || !kind) return;
    if ([kind isEqualToString:@"plugins"]) config.plugins = items;
    else if ([kind isEqualToString:@"localRules"]) config.localRule = items;
    else if ([kind isEqualToString:@"remoteRules"]) config.remoteRules = items;
    else if ([kind isEqualToString:@"localNodes"]) config.proxys = items;
    else if ([kind isEqualToString:@"remoteProxies"]) config.remoteProxys = items;
}

static BOOL removeConfigParserLines(NSArray *items) {
    NSMutableArray *configs = configParserConfigs();
    if (!configs || items.count == 0) return NO;
    NSHashTable *seen = [NSHashTable hashTableWithOptions:
        NSPointerFunctionsStrongMemory | NSPointerFunctionsOpaquePersonality];
    BOOL removedAll = YES;
    for (id item in items) {
        id line = configPlayloadForItem(item);
        if (!line) { removedAll = NO; continue; }
        if ([seen containsObject:line]) continue;
        [seen addObject:line];
        NSUInteger index = [configs indexOfObjectIdenticalTo:line];
        if (index == NSNotFound) index = [configs indexOfObject:line];
        if (index == NSNotFound) { removedAll = NO; continue; }
        [configs removeObjectAtIndex:index];
    }
    return removedAll;
}

static BOOL restoreConfigParserConfigs(NSArray *snapshot) {
    if (!snapshot) return NO;
    NSMutableArray *configs = configParserConfigs();
    if (configs) {
        [configs setArray:snapshot];
        return YES;
    }
    id parser = currentConfigParser();
    if (parser && [parser respondsToSelector:NSSelectorFromString(@"setConfigs:")]) {
        msg1(parser, @"setConfigs:", [snapshot mutableCopy]);
        return YES;
    }
    return NO;
}

// 按模型顺序重排解析器里的配置行。只移动目标行，注释由 Loon 原生
// moveLinePlayload:with:withComments: 一起搬运，避免手改 .lcf 绕过草稿状态。
// 每次真正移动后才重新扫描一次 configs，避免大列表下反复全表扫描造成卡顿。
static BOOL reorderConfigParserLines(NSArray *items) {
    id parser = currentConfigParser();
    NSMutableArray *configs = configParserConfigs();
    if (!parser || !configs) return NO;
    if (![parser respondsToSelector:NSSelectorFromString(@"moveLinePlayload:with:withComments:")]) return NO;
    NSArray *all = items ?: @[];
    if (all.count < 2) return YES;
    NSMutableArray *lines = [NSMutableArray arrayWithCapacity:all.count];
    NSMapTable *slotByLine = [NSMapTable mapTableWithKeyOptions:
        NSPointerFunctionsOpaqueMemory | NSPointerFunctionsOpaquePersonality
        valueOptions:NSPointerFunctionsStrongMemory];
    for (id item in all) {
        id line = configPlayloadForItem(item);
        if (!line) return NO;
        if ([slotByLine objectForKey:line]) return NO;
        [lines addObject:line];
        [slotByLine setObject:@(lines.count - 1) forKey:line];
    }
    NSUInteger count = lines.count;
    NSMutableArray<NSNumber *> *positions = [NSMutableArray arrayWithCapacity:count];
    for (NSUInteger j = 0; j < count; j++) [positions addObject:@(NSNotFound)];
    void (^scanPositions)(void) = ^{
        for (NSUInteger j = 0; j < count; j++) positions[j] = @(NSNotFound);
        [configs enumerateObjectsUsingBlock:^(id obj, NSUInteger idx, BOOL *stop) {
            NSNumber *slot = [slotByLine objectForKey:obj];
            if (slot) positions[slot.unsignedIntegerValue] = @(idx);
        }];
    };
    scanPositions();
    for (NSUInteger i = 0; i < count; i++) {
        NSUInteger wantIndex = [positions[i] unsignedIntegerValue];
        if (wantIndex == NSNotFound) return NO;
        NSUInteger rank = 0;
        for (NSUInteger j = 0; j < count; j++) {
            NSUInteger pos = [positions[j] unsignedIntegerValue];
            if (pos == NSNotFound) return NO;
            if (pos < wantIndex) rank++;
        }
        if (rank == i) continue;
        // 前缀已排好，未处理项中配置位置最靠前的就是当前 rank=i 的 blocker。
        id blocker = nil;
        NSUInteger blockerSlot = NSNotFound;
        NSUInteger blockerIndex = NSNotFound;
        for (NSUInteger j = i; j < count; j++) {
            if (j == i) continue;
            NSUInteger pos = [positions[j] unsignedIntegerValue];
            if (pos < blockerIndex) { blockerIndex = pos; blocker = lines[j]; blockerSlot = j; }
        }
        if (!blocker || wantIndex <= blockerIndex) return NO;
        if (!msg3(parser, @"moveLinePlayload:with:withComments:", lines[i], blocker, YES)) return NO;
        scanPositions();
        NSUInteger movedIndex = [positions[i] unsignedIntegerValue];
        NSUInteger afterBlocker = [positions[blockerSlot] unsignedIntegerValue];
        if (movedIndex == NSNotFound || afterBlocker == NSNotFound || movedIndex >= afterBlocker) return NO;
    }
    NSUInteger previous = NSNotFound;
    for (NSUInteger j = 0; j < count; j++) {
        NSUInteger idx = [positions[j] unsignedIntegerValue];
        if (idx == NSNotFound) return NO;
        if (previous != NSNotFound && idx <= previous) return NO;
        previous = idx;
    }
    return YES;
}

static void dropStringKeys(id object, NSString *getter, NSString *setter, NSSet *urls) {
    if (!object || !urls.count) return;
    @try {
        id dict = msg0(object, getter);
        if (![dict isKindOfClass:[NSDictionary class]]) return;
        NSMutableDictionary *m = [dict mutableCopy];
        for (id key in [m allKeys])
            if ([key isKindOfClass:[NSString class]] && [urls containsObject:key]) [m removeObjectForKey:key];
        if (m.count != [dict count] && [object respondsToSelector:NSSelectorFromString(setter)])
            [object setValue:m forKey:getter];
    } @catch (NSException *e) {}
}

static void dropDeletedPluginCache(LNDCConfigModel *config, NSSet *urls) {
    dropStringKeys(config, @"allPluginNames", @"setAllPluginNames:", urls);
    dropStringKeys(config, @"pluginPolicys", @"setPluginPolicys:", urls);
}

static const NSInteger kLBDimTag = 0x4C43;

static void setCellDimmed(UITableViewCell *cell, BOOL dimmed) {
    if (!cell) return;
    UIView *overlay = [cell viewWithTag:kLBDimTag];
    if (dimmed) {
        cell.alpha = 1.0;
        if (!overlay) {
            overlay = [[UIView alloc] initWithFrame:cell.bounds];
            overlay.tag = kLBDimTag;
            overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            overlay.backgroundColor = [UIColor.secondarySystemGroupedBackgroundColor colorWithAlphaComponent:0.55];
            overlay.userInteractionEnabled = NO;
            [cell addSubview:overlay];
        }
    } else {
        if (overlay) [overlay removeFromSuperview];
        cell.alpha = 1.0;
    }
}

static UIImage *renderCellImage(UITableViewCell *cell) {
    if (!cell || cell.bounds.size.width < 1 || cell.bounds.size.height < 1) return nil;
    CGSize size = cell.bounds.size;
    UIGraphicsImageRenderer *ren = [[UIGraphicsImageRenderer alloc] initWithSize:size];
    return [ren imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [UIColor.secondarySystemGroupedBackgroundColor setFill];
        [ctx fillRect:CGRectMake(0, 0, size.width, size.height)];
        [cell.layer renderInContext:ctx.CGContext];
    }];
}

static BOOL samePtrOrder(NSArray *a, NSArray *b) {
    if (a.count != b.count) return NO;
    for (NSUInteger i = 0; i < a.count; i++) if (a[i] != b[i]) return NO;
    return YES;
}

#pragma mark - 批量页

typedef NS_ENUM(NSInteger, LNBLMode) {
    LNBLModePlugins = 1,
    LNBLModeRules = 2,
    LNBLModeNodes = 3,
};

typedef NS_ENUM(NSInteger, LNBLFilter) {
    LNBLFilterAll = 0,
    LNBLFilterEnabled = 1,
    LNBLFilterDisabled = 2,
};

@interface LNBatchCell : UITableViewCell
@end

@implementation LNBatchCell
- (void)layoutSubviews {
    [super layoutSubviews];
    if (self.detailTextLabel.text.length == 0 && self.textLabel.text.length > 0) {
        CGRect f = self.textLabel.frame;
        f.origin.y = (CGRectGetHeight(self.contentView.bounds) - CGRectGetHeight(f)) / 2.0;
        self.textLabel.frame = f;
    }
}
@end

@interface LNBatchVC : UITableViewController <UIGestureRecognizerDelegate>
@property (nonatomic, assign) LNBLMode mode;
@property (nonatomic, weak) UIViewController *host;
@property (nonatomic, strong) NSMutableArray *allSections; // 未筛选的完整分组
@property (nonatomic, strong) NSMutableArray *sections;    // 当前显示的 @{title, items}
@property (nonatomic, assign) LNBLFilter filter;
@property (nonatomic, strong) NSMutableArray *selected;    // 指针比较
@property (nonatomic, strong) UIBarButtonItem *filterItem;
@property (nonatomic, strong) UIBarButtonItem *selectAllItem;
@property (nonatomic, strong) UIBarButtonItem *countItem;
@property (nonatomic, strong) UIBarButtonItem *actionItem;
@property (nonatomic, strong) UILabel *toastLabel;
@property (nonatomic, strong) NSArray *dragGroup;
@property (nonatomic, assign) NSInteger dragSection;
@property (nonatomic, assign) NSInteger dragInsertRow;
@property (nonatomic, assign) CGPoint dragViewPoint;
@property (nonatomic, assign) CGPoint dragStartViewPoint;
@property (nonatomic, assign) BOOL dragMoved;
@property (nonatomic, strong) UIView *dragPreview;
@property (nonatomic, strong) UIView *dropIndicator;
@property (nonatomic, strong) CADisplayLink *dragScrollLink;
@property (nonatomic, strong) UILongPressGestureRecognizer *selectPress;
@property (nonatomic, strong) NSIndexPath *selectAnchor;
@property (nonatomic, strong) NSIndexPath *selectTarget;
@property (nonatomic, assign) BOOL selectDragging;
@property (nonatomic, assign) BOOL selectMoved;
@property (nonatomic, assign) BOOL selectWant;
@property (nonatomic, strong) NSMutableArray *selectBase;
@property (nonatomic, assign) CGPoint selectStartWindowPoint;
@property (nonatomic, assign) CGPoint selectLastWindowPoint;
@property (nonatomic, assign) CGFloat selectScrollDelta;
@property (nonatomic, strong) NSTimer *selectScrollTimer;
@property (nonatomic, strong) NSMutableArray *disabledSheetPans;
@property (nonatomic, copy) void (^onClose)(void);
- (BOOL)commitChange;
- (BOOL)commitLight;
- (BOOL)commitLightForKinds:(NSArray *)kinds;
- (NSArray *)itemsForKind:(NSString *)kind config:(LNDCConfigModel *)config;
- (NSArray *)allKindsForMode;
- (void)syncConfigSectionsWithRemovals:(NSDictionary *)removals kinds:(NSArray *)kinds;
- (void)scheduleSectionSyncWithRemovals:(NSDictionary *)removals kinds:(NSArray *)kinds;
- (void)refreshRuleArchive;
- (BOOL)batchItemCanToggle:(id)item;
- (BOOL)itemMatchesCurrentFilter:(id)item;
- (void)rebuildVisibleSections;
- (void)updateFilterItem;
- (UIMenu *)buildFilterMenu;
- (void)applyFilter:(LNBLFilter)filter;
- (void)updateEmptyState;
@end

@implementation LNBatchVC

- (instancetype)initWithMode:(LNBLMode)mode host:(UIViewController *)host {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (!self) return nil;
    _mode = mode;
    _host = host;
    _allSections = [NSMutableArray array];
    _selected = [NSMutableArray array];
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.rowHeight = 62;
    self.tableView.allowsMultipleSelection = YES;
    self.tableView.decelerationRate = UIScrollViewDecelerationRateFast;
    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc]
        initWithTarget:self action:@selector(handleLongPress:)];
    lp.minimumPressDuration = 0.35;
    lp.allowableMovement = 12;
    lp.numberOfTouchesRequired = 1;
    lp.cancelsTouchesInView = YES;
    lp.delegate = self;
    [self.tableView addGestureRecognizer:lp];

    self.selectPress = [[UILongPressGestureRecognizer alloc]
        initWithTarget:self action:@selector(handleSelectPress:)];
    self.selectPress.numberOfTouchesRequired = 2;
    self.selectPress.minimumPressDuration = 0.0;
    self.selectPress.allowableMovement = CGFLOAT_MAX;
    self.selectPress.cancelsTouchesInView = YES;
    self.selectPress.delegate = self;
    [self.tableView addGestureRecognizer:self.selectPress];
    self.tableView.panGestureRecognizer.maximumNumberOfTouches = 1;
    self.navigationItem.leftBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"取消" style:UIBarButtonItemStylePlain
                                        target:self action:@selector(cancel)];
    self.filterItem = [[UIBarButtonItem alloc] initWithTitle:@"筛选"
                                                       style:UIBarButtonItemStylePlain
                                                      target:nil action:nil];
    self.filterItem.accessibilityLabel = @"筛选";
    [self setupToolbar];
    [self reloadData];
}

- (void)setupToolbar {
    self.selectAllItem = [[UIBarButtonItem alloc] initWithTitle:@"全选" style:UIBarButtonItemStylePlain
                                                         target:self action:@selector(toggleSelectAll)];
    UILabel *countLabel = [[UILabel alloc] init];
    countLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    countLabel.textColor = UIColor.secondaryLabelColor;
    countLabel.text = @"已选 0";
    [countLabel sizeToFit];
    self.countItem = [[UIBarButtonItem alloc] initWithCustomView:countLabel];
    self.actionItem = [[UIBarButtonItem alloc] initWithTitle:@"操作" style:UIBarButtonItemStylePlain
                                                      target:nil action:nil];
    UIBarButtonItem *f1 = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace
                                                                        target:nil action:nil];
    UIBarButtonItem *f2 = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace
                                                                        target:nil action:nil];
    self.toolbarItems = @[self.selectAllItem, f1, self.countItem, f2, self.actionItem];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.navigationController.navigationBarHidden = NO;
    [self.navigationController setToolbarHidden:NO animated:NO];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.dragGroup.count) [self endCustomDrag:NO];
    if (self.selectDragging) [self endSelectDrag];
    if (self.isMovingFromParentViewController || self.isBeingDismissed) {
        [self setSheetPansEnabled:YES];
        [self.navigationController setToolbarHidden:YES animated:NO];
    }
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if ((self.isBeingDismissed || self.navigationController.isBeingDismissed) && self.onClose) self.onClose();
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.allSections.count == 0) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self reloadData];
            [self updateEmptyState];
        });
    }
}

- (void)reloadData {
    if (self.selectDragging) [self endSelectDrag];
    if (self.dragGroup.count) [self endCustomDrag:NO];
    LNDCConfigModel *config = configForHost(self.host);
    self.allSections = [NSMutableArray array];
    if (!config) {
        [self rebuildVisibleSections];
        self.title = @"批量";
        [self updateFilterItem];
        [self updateEmptyState];
        [self.tableView reloadData];
        [self updateButtons];
        return;
    }
    if (self.mode == LNBLModePlugins) {
        NSArray *items = config.plugins ?: @[];
        if (items.count) [self.allSections addObject:@{@"title": @"插件", @"items": items, @"kind": @"plugins"}];
    } else if (self.mode == LNBLModeNodes) {
        reloadLocalNodeAliases(config);
        NSArray *local = config.proxys ?: @[];
        NSArray *remote = config.remoteProxys ?: @[];
        if (local.count) [self.allSections addObject:@{@"title": @"本地节点", @"items": local, @"kind": @"localNodes"}];
        if (remote.count) [self.allSections addObject:@{@"title": @"订阅", @"items": remote, @"kind": @"remoteProxies"}];
    } else {
        NSArray *local = config.localRule ?: @[];
        NSArray *remote = config.remoteRules ?: @[];
        if (local.count) [self.allSections addObject:@{@"title": @"本地规则", @"items": local, @"kind": @"localRules"}];
        if (remote.count) [self.allSections addObject:@{@"title": @"远程规则", @"items": remote, @"kind": @"remoteRules"}];
    }

    NSUInteger enabledCount = 0, disabledCount = 0;
    NSUInteger totalCount = 0;
    for (NSDictionary *sec in self.allSections) {
        for (id item in sec[@"items"] ?: @[]) {
            totalCount++;
            if (![self batchItemCanToggle:item]) continue;
            if (itemEnabled(item)) enabledCount++; else disabledCount++;
        }
    }
    if (enabledCount + disabledCount == 0) self.filter = LNBLFilterAll;
    [self rebuildVisibleSections];

    NSArray *oldSelected = [self.selected copy];
    NSMutableSet *selectedKeys = [NSMutableSet set];
    for (id x in oldSelected) {
        NSString *k = [self stableKeyForItem:x];
        if (k.length) [selectedKeys addObject:k];
    }
    NSMutableArray *still = [NSMutableArray array];
    for (id x in [self allItems]) {
        NSString *k = [self stableKeyForItem:x];
        if (ptrContains(oldSelected, x) || (k.length && [selectedKeys containsObject:k])) [still addObject:x];
    }
    self.selected = still;

    NSUInteger visibleCount = [[self allItems] count];
    NSString *what = (self.mode == LNBLModePlugins) ? @"插件"
                   : ((self.mode == LNBLModeNodes) ? @"节点" : @"规则");
    if (self.filter != LNBLFilterAll && visibleCount != totalCount) {
        self.title = [NSString stringWithFormat:@"批量%@ (%lu/%lu)", what,
                      (unsigned long)visibleCount, (unsigned long)totalCount];
    } else {
        self.title = [NSString stringWithFormat:@"批量%@ (%lu)", what, (unsigned long)visibleCount];
    }
    [self updateFilterItem];
    [self updateEmptyState];
    LBL(@"批量页 mode=%ld filter=%ld config=%@ sections=%lu items=%lu/%lu",
        (long)self.mode, (long)self.filter, NSStringFromClass([config class]),
        (unsigned long)self.sections.count, (unsigned long)visibleCount, (unsigned long)totalCount);
    __block CGPoint offset = self.tableView.contentOffset;
    [UIView performWithoutAnimation:^{
        [self.tableView reloadData];
        [self.tableView layoutIfNeeded];
        CGFloat minY = -self.tableView.adjustedContentInset.top;
        CGFloat maxY = MAX(minY, self.tableView.contentSize.height - self.tableView.bounds.size.height
                                   + self.tableView.adjustedContentInset.bottom);
        offset.y = MIN(MAX(offset.y, minY), maxY);
        self.tableView.contentOffset = offset;
    }];
    [self updateButtons];
}

- (BOOL)itemMatchesCurrentFilter:(id)item {
    if (self.filter == LNBLFilterAll) return YES;
    if (![self batchItemCanToggle:item]) return NO;
    BOOL enabled = itemEnabled(item);
    return self.filter == LNBLFilterEnabled ? enabled : !enabled;
}

- (void)rebuildVisibleSections {
    self.sections = [NSMutableArray array];
    for (NSDictionary *sec in self.allSections) {
        NSArray *items = sec[@"items"] ?: @[];
        NSMutableArray *visible = [NSMutableArray array];
        for (id item in items) {
            if ([self itemMatchesCurrentFilter:item]) [visible addObject:item];
        }
        if (!visible.count) continue;
        NSMutableDictionary *copy = [sec mutableCopy];
        copy[@"items"] = visible;
        [self.sections addObject:copy];
    }
}

- (UIMenu *)buildFilterMenu {
    NSUInteger enabledCount = 0, disabledCount = 0;
    for (NSDictionary *sec in self.allSections) {
        for (id item in sec[@"items"] ?: @[]) {
            if (![self batchItemCanToggle:item]) continue;
            if (itemEnabled(item)) enabledCount++; else disabledCount++;
        }
    }
    __weak LNBatchVC *ws = self;
    UIAction *all = [UIAction actionWithTitle:@"全部" image:[UIImage systemImageNamed:@"list.bullet"]
                                   identifier:nil handler:^(UIAction *a) { [ws applyFilter:LNBLFilterAll]; }];
    UIAction *enabled = [UIAction actionWithTitle:[NSString stringWithFormat:@"已启用 (%lu)", (unsigned long)enabledCount]
                                            image:[UIImage systemImageNamed:@"checkmark.circle"]
                                       identifier:nil handler:^(UIAction *a) { [ws applyFilter:LNBLFilterEnabled]; }];
    UIAction *disabled = [UIAction actionWithTitle:[NSString stringWithFormat:@"已禁用 (%lu)", (unsigned long)disabledCount]
                                             image:[UIImage systemImageNamed:@"xmark.circle"]
                                        identifier:nil handler:^(UIAction *a) { [ws applyFilter:LNBLFilterDisabled]; }];
    all.state = (self.filter == LNBLFilterAll) ? UIMenuElementStateOn : UIMenuElementStateOff;
    enabled.state = (self.filter == LNBLFilterEnabled) ? UIMenuElementStateOn : UIMenuElementStateOff;
    disabled.state = (self.filter == LNBLFilterDisabled) ? UIMenuElementStateOn : UIMenuElementStateOff;
    return [UIMenu menuWithTitle:@"" children:@[all, enabled, disabled]];
}

- (void)updateFilterItem {
    NSUInteger toggleCount = 0;
    for (NSDictionary *sec in self.allSections) {
        for (id item in sec[@"items"] ?: @[]) {
            if ([self batchItemCanToggle:item]) toggleCount++;
        }
    }
    if (!toggleCount) {
        self.navigationItem.rightBarButtonItem = nil;
        return;
    }
    NSString *title = @"筛选";
    if (self.filter == LNBLFilterEnabled) title = @"已启用";
    else if (self.filter == LNBLFilterDisabled) title = @"已禁用";
    self.filterItem.title = title;
    self.filterItem.accessibilityLabel = (self.filter == LNBLFilterAll) ? @"筛选" : [@"筛选：" stringByAppendingString:title];
    self.filterItem.accessibilityHint = @"选择全部、已启用或已禁用";
    self.filterItem.menu = [self buildFilterMenu];
    self.navigationItem.rightBarButtonItem = self.filterItem;
}

- (void)applyFilter:(LNBLFilter)filter {
    if (self.filter == filter) return;
    self.filter = filter;
    [self reloadData];
    [UIView performWithoutAnimation:^{
        self.tableView.contentOffset = CGPointMake(0, -self.tableView.adjustedContentInset.top);
    }];
}

- (void)updateEmptyState {
    if (self.sections.count > 0) {
        self.tableView.backgroundView = nil;
        return;
    }
    UILabel *label = [[UILabel alloc] initWithFrame:self.tableView.bounds];
    label.numberOfLines = 2;
    label.textAlignment = NSTextAlignmentCenter;
    label.textColor = UIColor.secondaryLabelColor;
    if (self.allSections.count > 0 && self.filter != LNBLFilterAll) {
        label.text = @"没有符合条件的项目";
    } else {
        label.text = @"没有可管理的项目\n或配置尚未就绪，请返回列表后重试";
    }
    self.tableView.backgroundView = label;
}

- (NSArray *)allItems {
    NSMutableArray *all = [NSMutableArray array];
    for (NSDictionary *s in self.sections) [all addObjectsFromArray:s[@"items"]];
    return all;
}

- (NSArray *)itemsForSection:(NSInteger)section {
    if (section < 0 || section >= (NSInteger)self.sections.count) return @[];
    return self.sections[section][@"items"];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return self.sections.count; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return [self itemsForSection:s].count; }
- (id)itemAtPath:(NSIndexPath *)ip {
    if (!ip || ip.section < 0 || ip.section >= (NSInteger)self.sections.count) return nil;
    NSArray *items = [self itemsForSection:ip.section];
    if (ip.row < 0 || ip.row >= (NSInteger)items.count) return nil;
    return items[(NSUInteger)ip.row];
}

- (NSString *)stableKeyForItem:(id)item {
    if (!item) return nil;
    if (self.mode == LNBLModePlugins) {
        NSString *k = keyForItem(@"plugins", item);
        return k.length ? [@"p:" stringByAppendingString:k] : nil;
    }
    if (self.mode == LNBLModeNodes) {
        NSString *kind = isRemoteProxy(item) ? @"remoteProxies" : @"localNodes";
        NSString *k = keyForItem(kind, item);
        return k.length ? [NSString stringWithFormat:@"n:%@:%@", kind, k] : nil;
    }
    id inner = ruleInnerObject(item);
    NSString *kind = [inner isKindOfClass:NSClassFromString(@"RemoteRule")] ? @"remoteRules" : @"localRules";
    NSString *k = keyForItem(kind, inner);
    return k.length ? [NSString stringWithFormat:@"r:%@:%@", kind, k] : nil;
}

- (NSInteger)linearIndexOf:(NSIndexPath *)ip {
    if (!ip) return -1;
    NSInteger n = 0;
    for (NSInteger s = 0; s < ip.section && s < (NSInteger)self.sections.count; s++)
        n += (NSInteger)[self itemsForSection:s].count + 1000;
    return n + ip.row;
}

- (NSIndexPath *)indexPathForLinear:(NSInteger)lin {
    NSInteger n = 0;
    for (NSInteger s = 0; s < (NSInteger)self.sections.count; s++) {
        NSInteger cnt = (NSInteger)[self itemsForSection:s].count;
        if (lin >= n && lin < n + cnt) return [NSIndexPath indexPathForRow:(lin - n) inSection:s];
        n += cnt + 1000;
    }
    return nil;
}

- (NSInteger)nextLinearFrom:(NSInteger)lin {
    NSIndexPath *p = [self indexPathForLinear:lin];
    if (!p) return -1;
    NSInteger cnt = (NSInteger)[self itemsForSection:p.section].count;
    if (p.row + 1 < cnt) return lin + 1;
    NSInteger next = lin + (cnt - p.row) + 1000;
    return [self indexPathForLinear:next] ? next : -1;
}

- (void)refreshSelectedRows:(NSArray *)paths {
    for (NSIndexPath *p in paths) {
        UITableViewCell *cell = [self.tableView cellForRowAtIndexPath:p];
        id item = [self itemAtPath:p];
        if (!cell || !item) continue;
        cell.accessoryView = [self statusAccessoryForItem:item selected:ptrContains(self.selected, item)];
    }
}

- (void)applySelectAt:(NSIndexPath *)ip {
    if (!ip || !self.selectAnchor) return;
    NSInteger a = [self linearIndexOf:self.selectAnchor];
    NSInteger b = [self linearIndexOf:ip];
    if (a < 0 || b < 0) return;
    NSInteger lo = MIN(a, b), hi = MAX(a, b);
    BOOL want = self.selectWant;
    NSMutableArray *touched = [NSMutableArray array];
    for (NSInteger lin = 0; lin >= 0; lin = [self nextLinearFrom:lin]) {
        NSIndexPath *p = [self indexPathForLinear:lin];
        if (!p) break;
        id item = [self itemAtPath:p];
        if (!item) continue;
        BOOL inRange = (lin >= lo && lin <= hi);
        BOOL base = ptrContains(self.selectBase, item);
        BOOL desired = inRange ? want : base;
        BOOL has = ptrContains(self.selected, item);
        if (desired && !has) [self.selected addObject:item];
        else if (!desired && has) [self.selected removeObject:item];
        else continue;
        [touched addObject:p];
    }
    if (touched.count) {
        [self refreshSelectedRows:touched];
        UISelectionFeedbackGenerator *fg = [[UISelectionFeedbackGenerator alloc] init];
        [fg selectionChanged];
        [self updateButtons];
    }
}

- (NSIndexPath *)selectTargetForWindowPoint:(CGPoint)wp {
    CGPoint p = [self.tableView convertPoint:wp fromView:nil];
    NSIndexPath *candidate = [self.tableView indexPathForRowAtPoint:p];
    if (!candidate) return self.selectTarget;
    if (!self.selectTarget || [candidate isEqual:self.selectTarget]) return candidate;
    CGRect row = [self.tableView rectForRowAtIndexPath:candidate];
    CGFloat inset = 8.0;
    if (p.y < CGRectGetMinY(row) + inset || p.y > CGRectGetMaxY(row) - inset) return self.selectTarget;
    return candidate;
}

- (void)selectScrollTick:(NSTimer *)t {
    if (!self.selectDragging || self.selectScrollDelta == 0) return;
    UIEdgeInsets insets = self.tableView.adjustedContentInset;
    CGFloat minY = -insets.top;
    CGFloat maxY = MAX(minY, self.tableView.contentSize.height - self.tableView.bounds.size.height + insets.bottom);
    CGFloat y = self.tableView.contentOffset.y + self.selectScrollDelta;
    y = MAX(minY, MIN(maxY, y));
    if (fabs(y - self.tableView.contentOffset.y) < 0.5) {
        [self.selectScrollTimer invalidate];
        self.selectScrollTimer = nil;
        self.selectScrollDelta = 0;
        return;
    }
    self.tableView.contentOffset = CGPointMake(self.tableView.contentOffset.x, y);
    NSIndexPath *target = [self selectTargetForWindowPoint:self.selectLastWindowPoint];
    if (target && ![target isEqual:self.selectTarget]) {
        self.selectTarget = target;
        [self applySelectAt:target];
    }
}

- (void)updateSelectAutoScroll:(CGPoint)wp {
    self.selectLastWindowPoint = wp;
    CGPoint p = [self.tableView convertPoint:wp fromView:nil];
    UIEdgeInsets insets = self.tableView.adjustedContentInset;
    CGFloat top = self.tableView.contentOffset.y + insets.top;
    CGFloat bottom = self.tableView.contentOffset.y + self.tableView.bounds.size.height - insets.bottom;
    CGFloat edge = 100, step = 22;
    if (p.y < top + edge) self.selectScrollDelta = -step;
    else if (p.y > bottom - edge) self.selectScrollDelta = step;
    else self.selectScrollDelta = 0;
    if (self.selectScrollDelta != 0) {
        if (!self.selectScrollTimer)
            self.selectScrollTimer = [NSTimer scheduledTimerWithTimeInterval:0.02 target:self
                                                                      selector:@selector(selectScrollTick:)
                                                                      userInfo:nil repeats:YES];
    } else {
        [self.selectScrollTimer invalidate];
        self.selectScrollTimer = nil;
    }
}

- (NSIndexPath *)selectIndexPathForGesture:(UIGestureRecognizer *)g {
    for (NSUInteger i = 0; i < g.numberOfTouches; i++) {
        NSIndexPath *ip = [self.tableView indexPathForRowAtPoint:[g locationOfTouch:i inView:self.tableView]];
        if (ip) return ip;
    }
    return nil;
}

- (void)endSelectDrag {
    [self.selectScrollTimer invalidate];
    self.selectScrollTimer = nil;
    self.selectScrollDelta = 0;
    self.selectDragging = NO;
    self.selectAnchor = nil;
    self.selectTarget = nil;
    self.selectBase = nil;
    self.selectMoved = NO;
    self.tableView.scrollEnabled = YES;
    self.tableView.panGestureRecognizer.enabled = YES;
    [self restoreSheetPansSoon];
}

- (void)handleSelectPress:(UILongPressGestureRecognizer *)g {
    if (g.state == UIGestureRecognizerStateBegan) {
        NSIndexPath *ip = [self selectIndexPathForGesture:g];
        if (!ip) return;
        id item = [self itemAtPath:ip];
        if (!item) return;
        [self setSheetPansEnabled:NO];
        self.selectDragging = YES;
        self.tableView.scrollEnabled = NO;
        self.tableView.panGestureRecognizer.enabled = NO;
        self.selectAnchor = ip;
        self.selectTarget = ip;
        CGPoint wp = [g locationInView:nil];
        self.selectStartWindowPoint = wp;
        self.selectLastWindowPoint = wp;
        self.selectMoved = NO;
        self.selectWant = !ptrContains(self.selected, item);
        self.selectBase = [NSMutableArray arrayWithArray:self.selected];
    } else if (g.state == UIGestureRecognizerStateChanged) {
        if (!self.selectDragging) return;
        CGPoint wp = [g locationInView:nil];
        if (!self.selectMoved) {
            CGFloat dx = wp.x - self.selectStartWindowPoint.x;
            CGFloat dy = wp.y - self.selectStartWindowPoint.y;
            if (dx * dx + dy * dy < 36.0) return;
            self.selectMoved = YES;
        }
        NSIndexPath *target = [self selectTargetForWindowPoint:wp];
        if (target) {
            self.selectTarget = target;
            [self applySelectAt:target];
        }
        [self updateSelectAutoScroll:wp];
    } else if (g.state == UIGestureRecognizerStateEnded ||
               g.state == UIGestureRecognizerStateCancelled ||
               g.state == UIGestureRecognizerStateFailed) {
        [self endSelectDrag];
    }
}

- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s {
    return self.sections[s][@"title"];
}

- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)s {
    if ([self itemsForSection:s].count < 2) return nil;
    return @"长按拖动可排序；勾选多行后拖动会整组移动";
}

- (UIView *)statusAccessoryForItem:(id)item selected:(BOOL)selected {
    BOOL hasStatus = [self batchItemCanToggle:item];
    BOOL enabled = hasStatus ? itemEnabled(item) : NO;
    CGFloat w = hasStatus ? 98 : 26;
    UIView *box = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 30)];
    if (hasStatus) {
        UILabel *pill = [[UILabel alloc] initWithFrame:CGRectMake(0, 4, 64, 22)];
        pill.text = enabled ? @"已启用" : @"已禁用";
        pill.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
        pill.textAlignment = NSTextAlignmentCenter;
        pill.textColor = enabled ? UIColor.systemGreenColor : UIColor.secondaryLabelColor;
        pill.backgroundColor = enabled
            ? [UIColor.systemGreenColor colorWithAlphaComponent:0.14]
            : [UIColor.systemGrayColor colorWithAlphaComponent:0.14];
        pill.layer.cornerRadius = 11;
        pill.clipsToBounds = YES;
        [box addSubview:pill];
    }
    UIImageView *check = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark"]];
    check.frame = CGRectMake(hasStatus ? 72 : 3, 5, 20, 20);
    check.tintColor = UIColor.systemBlueColor;
    check.hidden = !selected;
    [box addSubview:check];
    return box;
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    LNBatchCell *c = [tv dequeueReusableCellWithIdentifier:@"cell"];
    if (!c) c = [[LNBatchCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"cell"];
    id item = [self itemsForSection:ip.section][ip.row];
    if (self.mode == LNBLModePlugins) {
        c.textLabel.text = pluginTitle(item);
        c.detailTextLabel.text = pluginSubtitle(item);
    } else if (self.mode == LNBLModeNodes) {
        c.textLabel.text = nodeTitle(item);
        c.detailTextLabel.text = nodeSubtitle(item);
    } else if ([item isKindOfClass:NSClassFromString(@"RemoteRule")]) {
        c.textLabel.text = remoteRuleTitle(item);
        c.detailTextLabel.text = remoteRuleSubtitle(item);
    } else {
        id inner = msg0(item, @"remoteRule") ?: msg0(item, @"rule");
        if ([inner isKindOfClass:NSClassFromString(@"RemoteRule")]) {
            c.textLabel.text = remoteRuleTitle(inner);
            c.detailTextLabel.text = remoteRuleSubtitle(inner);
        } else {
            c.textLabel.text = ruleTitle(inner ?: item);
            c.detailTextLabel.text = @"";
        }
    }
    c.textLabel.font = [UIFont systemFontOfSize:16];
    c.textLabel.numberOfLines = 1;
    c.textLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    c.detailTextLabel.numberOfLines = 1;
    c.detailTextLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    c.accessoryType = UITableViewCellAccessoryNone;
    c.accessoryView = [self statusAccessoryForItem:item selected:ptrContains(self.selected, item)];
    setCellDimmed(c, self.dragGroup.count && ptrContains(self.dragGroup, item));
    return c;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    id item = [self itemsForSection:ip.section][ip.row];
    ptrToggle(self.selected, item);
    [tv reloadRowsAtIndexPaths:@[ip] withRowAnimation:UITableViewRowAnimationNone];
    [tv deselectRowAtIndexPath:ip animated:NO];
    [self updateButtons];
}

- (void)toggleSelectAll {
    NSArray *all = [self allItems];
    BOOL allSelected = all.count > 0;
    for (id x in all) if (!ptrContains(self.selected, x)) { allSelected = NO; break; }
    [self.selected removeAllObjects];
    if (!allSelected) for (id x in all) [self.selected addObject:x];
    [self.tableView reloadData];
    [self updateButtons];
}

- (void)updateButtons {
    NSUInteger n = self.selected.count;
    UILabel *countLabel = (UILabel *)self.countItem.customView;
    if ([countLabel isKindOfClass:[UILabel class]]) {
        countLabel.text = [NSString stringWithFormat:@"已选 %lu", (unsigned long)n];
        [countLabel sizeToFit];
    }
    NSArray *all = [self allItems];
    BOOL allSelected = all.count > 0;
    for (id x in all) if (!ptrContains(self.selected, x)) { allSelected = NO; break; }
    self.selectAllItem.title = allSelected ? @"全不选" : @"全选";
    self.selectAllItem.enabled = all.count > 0;
    self.actionItem.enabled = all.count > 0;
    self.actionItem.menu = [self buildActionMenu];
}

#pragma mark 自定义拖动排序
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
    shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    if (gestureRecognizer == self.selectPress || otherGestureRecognizer == self.selectPress) return NO;
    return YES;
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)g {
    if (g == self.selectPress) return [self selectIndexPathForGesture:g] != nil;
    return YES;
}


- (UIView *)dragOverlayHost {
    UIView *host = self.navigationController.view ?: self.view.window;
    return host ?: self.view;
}

- (void)setSheetPansEnabled:(BOOL)enabled {
    if (!enabled) {
        if (self.disabledSheetPans) return;
        self.disabledSheetPans = [NSMutableArray array];
        UIView *v = self.navigationController.view;
        while (v) {
            for (UIGestureRecognizer *g in v.gestureRecognizers) {
                if ([g isKindOfClass:[UIPanGestureRecognizer class]] && g.enabled) {
                    g.enabled = NO;
                    [self.disabledSheetPans addObject:g];
                }
            }
            v = v.superview;
        }
    } else {
        for (UIGestureRecognizer *g in self.disabledSheetPans) g.enabled = YES;
        self.disabledSheetPans = nil;
    }
}

- (void)restoreSheetPansSoon {
    __weak LNBatchVC *ws = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (!ws || ws.selectDragging || ws.dragGroup.count) return;
        [ws setSheetPansEnabled:YES];
    });
}


- (void)handleLongPress:(UILongPressGestureRecognizer *)g {
    CGPoint vp = [g locationInView:[self dragOverlayHost]];
    CGPoint tp = [g locationInView:self.tableView];
    if (g.state == UIGestureRecognizerStateBegan) {
        NSIndexPath *ip = [self.tableView indexPathForRowAtPoint:tp];
        if (!ip) return;
        NSArray *items = [self itemsForSection:ip.section];
        if (ip.row < 0 || ip.row >= (NSInteger)items.count) return;
        id item = items[(NSUInteger)ip.row];
        NSMutableArray *group = [NSMutableArray array];
        if (ptrContains(self.selected, item) && self.selected.count > 1) {
            for (id x in items) if (ptrContains(self.selected, x)) [group addObject:x];
        } else {
            [group addObject:item];
        }
        self.dragGroup = group;
        self.dragSection = ip.section;
        self.dragInsertRow = ip.row;
        self.dragViewPoint = vp;
        self.dragStartViewPoint = vp;
        self.dragMoved = NO;
        [self beginCustomDrag];
    } else if (g.state == UIGestureRecognizerStateChanged) {
        self.dragViewPoint = vp;
        CGFloat dx = vp.x - self.dragStartViewPoint.x;
        CGFloat dy = vp.y - self.dragStartViewPoint.y;
        if (!self.dragMoved && hypot(dx, dy) > 8) self.dragMoved = YES;
        [self updateCustomDrag];
    } else if (g.state == UIGestureRecognizerStateEnded) {
        [self endCustomDrag:YES];
    } else if (g.state == UIGestureRecognizerStateCancelled || g.state == UIGestureRecognizerStateFailed) {
        [self endCustomDrag:NO];
    }
}

- (void)beginCustomDrag {
    self.tableView.panGestureRecognizer.enabled = NO;
    [self setSheetPansEnabled:NO];
    self.dragPreview = [self buildDragPreview];
    if (self.dragPreview) [[self dragOverlayHost] addSubview:self.dragPreview];
    for (NSIndexPath *ip in self.tableView.indexPathsForVisibleRows) {
        NSArray *items = [self itemsForSection:ip.section];
        if (ip.row < 0 || ip.row >= (NSInteger)items.count) continue;
        setCellDimmed([self.tableView cellForRowAtIndexPath:ip],
                      ptrContains(self.dragGroup, items[(NSUInteger)ip.row]));
    }
    self.dropIndicator = [[UIView alloc] initWithFrame:CGRectZero];
    self.dropIndicator.backgroundColor = [UIColor.systemBlueColor colorWithAlphaComponent:0.85];
    self.dropIndicator.layer.cornerRadius = 1;
    self.dropIndicator.hidden = YES;
    self.dropIndicator.userInteractionEnabled = NO;
    [self.tableView addSubview:self.dropIndicator];

    [self updateCustomDrag];

    UIImpactFeedbackGenerator *h = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
    [h impactOccurred];
    self.dragScrollLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(dragScrollTick)];
    [self.dragScrollLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

- (UIView *)buildDragPreview {
    NSArray *sectionItems = [self itemsForSection:self.dragSection];
    NSMutableArray<UIImage *> *images = [NSMutableArray array];
    CGSize cellSize = CGSizeMake(300, 62);
    for (id x in self.dragGroup) {
        NSUInteger r = [sectionItems indexOfObjectIdenticalTo:x];
        if (r == NSNotFound) continue;
        UITableViewCell *c = [self.tableView cellForRowAtIndexPath:
            [NSIndexPath indexPathForRow:(NSInteger)r inSection:self.dragSection]];
        if (!c) continue;
        cellSize = c.bounds.size;
        BOOL wasHighlighted = c.highlighted;
        c.highlighted = NO;
        UIImage *img = renderCellImage(c);
        c.highlighted = wasHighlighted;
        if (img) [images addObject:img];
    }
    if (!images.count) return nil;
    NSUInteger layers = MIN(images.count, (NSUInteger)3);
    CGFloat off = 7;
    UIView *box = [[UIView alloc] initWithFrame:CGRectMake(0, 0,
        cellSize.width + off * (layers - 1), cellSize.height + off * (layers - 1))];
    box.backgroundColor = UIColor.clearColor;
    box.userInteractionEnabled = NO;
    box.transform = CGAffineTransformMakeScale(0.86, 0.86);
    box.layer.shadowColor = UIColor.blackColor.CGColor;
    box.layer.shadowOpacity = 0.22;
    box.layer.shadowRadius = 6;
    box.layer.shadowOffset = CGSizeMake(0, 3);
    for (NSUInteger i = 0; i < layers; i++) {
        UIImageView *iv = [[UIImageView alloc] initWithImage:images[i]];
        iv.frame = CGRectMake(off * i, off * i, cellSize.width, cellSize.height);
        iv.layer.cornerRadius = 12;
        iv.clipsToBounds = YES;
        iv.layer.borderWidth = 0.5;
        iv.layer.borderColor = UIColor.separatorColor.CGColor;
        [box addSubview:iv];
    }
    if (self.dragGroup.count > 1) {
        UILabel *badge = [[UILabel alloc] initWithFrame:CGRectMake(box.bounds.size.width - 30, -10, 30, 30)];
        badge.text = [NSString stringWithFormat:@"%lu", (unsigned long)self.dragGroup.count];
        badge.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        badge.textColor = UIColor.whiteColor;
        badge.backgroundColor = UIColor.systemBlueColor;
        badge.textAlignment = NSTextAlignmentCenter;
        badge.layer.cornerRadius = 15;
        badge.clipsToBounds = YES;
        [box addSubview:badge];
    }
    return box;
}

- (void)updateCustomDrag {
    if (self.dragGroup.count == 0) return;
    UIView *host = [self dragOverlayHost];
    CGPoint vp = self.dragViewPoint;
    if (self.dragPreview) {
        CGFloat scale = 0.86;
        CGFloat halfW = self.dragPreview.bounds.size.width * scale / 2;
        CGFloat halfH = self.dragPreview.bounds.size.height * scale / 2;
        CGFloat x = MIN(MAX(vp.x + 8, halfW + 8), host.bounds.size.width - halfW - 8);
        CGFloat top = host.safeAreaInsets.top + halfH + 4;
        CGFloat y = MAX(vp.y - 24, top);
        self.dragPreview.center = CGPointMake(x, y);
    }
    if (self.dragMoved) {
        CGPoint tp = [host convertPoint:vp toView:self.tableView];
        NSInteger row = [self insertionRowForTablePoint:tp];
        if (row != self.dragInsertRow) {
            self.dragInsertRow = row;
            UISelectionFeedbackGenerator *sf = [[UISelectionFeedbackGenerator alloc] init];
            [sf selectionChanged];
        }
    }
    [self updateDropIndicator];
}

- (NSInteger)insertionRowForTablePoint:(CGPoint)p {
    NSArray *items = [self itemsForSection:self.dragSection];
    if (!items.count) return 0;
    CGRect first = [self.tableView rectForRowAtIndexPath:
        [NSIndexPath indexPathForRow:0 inSection:self.dragSection]];
    CGRect last = [self.tableView rectForRowAtIndexPath:
        [NSIndexPath indexPathForRow:(NSInteger)items.count - 1 inSection:self.dragSection]];
    if (p.y <= CGRectGetMinY(first)) return 0;
    if (p.y >= CGRectGetMaxY(last)) return (NSInteger)items.count;
    for (NSInteger i = 0; i < (NSInteger)items.count; i++) {
        CGRect r = [self.tableView rectForRowAtIndexPath:
            [NSIndexPath indexPathForRow:i inSection:self.dragSection]];
        if (p.y < CGRectGetMaxY(r)) return (p.y > CGRectGetMidY(r)) ? i + 1 : i;
    }
    return (NSInteger)items.count;
}

- (void)updateDropIndicator {
    NSArray *items = [self itemsForSection:self.dragSection];
    if (!self.dragMoved || !items.count || !self.dropIndicator) {
        self.dropIndicator.hidden = YES;
        return;
    }
    CGFloat y;
    if (self.dragInsertRow <= 0) {
        y = CGRectGetMinY([self.tableView rectForRowAtIndexPath:
            [NSIndexPath indexPathForRow:0 inSection:self.dragSection]]);
    } else if (self.dragInsertRow >= (NSInteger)items.count) {
        y = CGRectGetMaxY([self.tableView rectForRowAtIndexPath:
            [NSIndexPath indexPathForRow:(NSInteger)items.count - 1 inSection:self.dragSection]]);
    } else {
        y = CGRectGetMinY([self.tableView rectForRowAtIndexPath:
            [NSIndexPath indexPathForRow:self.dragInsertRow inSection:self.dragSection]]);
    }
    self.dropIndicator.frame = CGRectMake(16, y - 1, self.tableView.bounds.size.width - 32, 2);
    self.dropIndicator.hidden = NO;
    [self.tableView bringSubviewToFront:self.dropIndicator];
}

- (void)dragScrollTick {
    if (self.dragGroup.count == 0 || !self.dragMoved) return;
    UIView *host = [self dragOverlayHost];
    CGRect visible = [self.tableView convertRect:self.tableView.bounds toView:host];
    CGFloat yInTable = self.dragViewPoint.y - CGRectGetMinY(visible);
    CGFloat h = visible.size.height;
    CGFloat margin = 72;
    CGFloat dy = 0;
    if (yInTable < margin) dy = -9;
    else if (yInTable > h - margin) dy = 9;
    if (dy == 0) return;
    CGFloat minY = -self.tableView.adjustedContentInset.top;
    CGFloat maxY = MAX(minY, self.tableView.contentSize.height - h + self.tableView.adjustedContentInset.bottom);
    CGFloat y = MAX(minY, MIN(self.tableView.contentOffset.y + dy, maxY));
    if (fabs(y - self.tableView.contentOffset.y) < 0.5) return;
    self.tableView.contentOffset = CGPointMake(0, y);
    [self updateCustomDrag];
}

- (void)endCustomDrag:(BOOL)commit {
    [self.dragScrollLink invalidate];
    self.dragScrollLink = nil;
    self.tableView.panGestureRecognizer.enabled = YES;
    [self restoreSheetPansSoon];
    [self.dragPreview removeFromSuperview];
    self.dragPreview = nil;
    [self.dropIndicator removeFromSuperview];
    self.dropIndicator = nil;
    for (NSIndexPath *ip in self.tableView.indexPathsForVisibleRows) {
        setCellDimmed([self.tableView cellForRowAtIndexPath:ip], NO);
    }
    self.dragMoved = NO;
    NSArray *group = self.dragGroup;
    NSInteger section = self.dragSection;
    NSInteger insertRow = self.dragInsertRow;
    self.dragGroup = nil;
    if (!commit || group.count == 0) return;
    NSArray *old = [self itemsForSection:section];
    if (!old.count) return;
    NSMutableArray *rest = [NSMutableArray array];
    NSInteger insertIndex = 0;
    for (NSInteger i = 0; i < (NSInteger)old.count; i++) {
        id x = old[(NSUInteger)i];
        if (ptrContains(group, x)) continue;
        if (i < insertRow) insertIndex++;
        [rest addObject:x];
    }
    if (insertIndex > (NSInteger)rest.count) insertIndex = (NSInteger)rest.count;
    [rest insertObjects:group atIndexes:[NSIndexSet indexSetWithIndexesInRange:
        NSMakeRange((NSUInteger)insertIndex, group.count)]];
    if (samePtrOrder(old, rest)) return;
    [self applyReorder:rest inSection:section];
}

- (void)applyReorder:(NSArray *)items inSection:(NSInteger)section {
    LNDCConfigModel *config = configForHost(self.host);
    if (!config) return;
    NSString *kind = (section >= 0 && section < (NSInteger)self.sections.count)
        ? self.sections[(NSUInteger)section][@"kind"] : nil;
    if (!kind.length) return;
    NSArray *full = [self itemsForKind:kind config:config];
    NSArray *target = items;
    if (self.filter != LNBLFilterAll && full.count != items.count) {
        // 筛选只改可见顺序时，把新顺序填回原数组中对应的可见位置，
        // 隐藏项仍留在原位，不能被这次排序顺手删掉或挤乱。
        NSMutableArray *merged = [full mutableCopy];
        NSUInteger next = 0;
        for (NSUInteger i = 0; i < full.count; i++) {
            if (![self itemMatchesCurrentFilter:full[i]]) continue;
            if (next >= items.count) return;
            merged[i] = items[next++];
        }
        if (next != items.count) return;
        target = merged;
    }
    NSArray *old = [self itemsForKind:kind config:config];
    BOOL native = nativeConfigSaveAvailable(config);
    NSMutableArray *parserSnapshot = native ? [configParserConfigs() mutableCopy] : nil;
    assignItemsForKind(config, kind, target);
    if (native && !reorderConfigParserLines(target)) {
        assignItemsForKind(config, kind, old);
        if (parserSnapshot) restoreConfigParserConfigs(parserSnapshot);
        [self showResult:@"保存失败：未找到配置行" ok:NO];
        return;
    }
    if (![self commitLightForKinds:@[kind]]) {
        assignItemsForKind(config, kind, old);
        if (parserSnapshot) restoreConfigParserConfigs(parserSnapshot);
        saveConfigModelOnly(config);
        [self reloadData];
        [self showResult:@"保存失败，顺序未保存" ok:NO];
    }
}

#pragma mark 操作菜单

- (NSString *)kindForItem:(id)item {
    NSArray *sections = self.allSections.count ? self.allSections : self.sections;
    for (NSDictionary *sec in sections)
        for (id x in sec[@"items"]) if (x == item) return sec[@"kind"];
    return nil;
}

// 本地规则和本地节点在 Loon 里没有启用/禁用概念，批量菜单不提供这两项。
- (BOOL)batchItemCanToggle:(id)item {
    NSString *kind = [self kindForItem:item];
    if ([kind isEqualToString:@"localRules"] || [kind isEqualToString:@"localNodes"]) return NO;
    return itemCanToggle(item);
}

- (UIMenu *)buildActionMenu {
    BOOL has = self.selected.count > 0;
    BOOL toggleable = NO, anyEnabled = NO, anyDisabled = NO;
    for (id item in self.selected) {
        if (![self batchItemCanToggle:item]) continue;
        toggleable = YES;
        if (itemEnabled(item)) anyEnabled = YES;
        else anyDisabled = YES;
    }

    NSString *copyTitle = @"复制链接";
    if (self.mode == LNBLModeRules) copyTitle = @"复制选中内容";
    else if (self.mode == LNBLModeNodes) copyTitle = @"复制节点";

    __weak LNBatchVC *ws = self;
    UIAction *copy = [UIAction actionWithTitle:copyTitle image:[UIImage systemImageNamed:@"doc.on.doc"]
                                     identifier:nil handler:^(UIAction *a) { [ws copySelected]; }];
    UIAction *enable = [UIAction actionWithTitle:@"启用" image:[UIImage systemImageNamed:@"checkmark.circle"]
                                      identifier:nil handler:^(UIAction *a) { [ws setSelectedEnabled:YES]; }];
    UIAction *disable = [UIAction actionWithTitle:@"禁用" image:[UIImage systemImageNamed:@"xmark.circle"]
                                       identifier:nil handler:^(UIAction *a) { [ws setSelectedEnabled:NO]; }];
    UIAction *del = [UIAction actionWithTitle:@"删除" image:[UIImage systemImageNamed:@"trash"]
                                   identifier:nil handler:^(UIAction *a) { [ws deleteTapped]; }];
    del.attributes = UIMenuElementAttributesDestructive;

    if (!has) {
        copy.attributes = UIMenuElementAttributesDisabled;
        del.attributes |= UIMenuElementAttributesDisabled;
    }
    if (!toggleable || !anyDisabled) enable.attributes = UIMenuElementAttributesDisabled;
    if (!toggleable || !anyEnabled) disable.attributes = UIMenuElementAttributesDisabled;
    return [UIMenu menuWithTitle:@"" children:@[copy, enable, disable, del]];
}

- (void)copySelected {
    NSMutableArray *lines = [NSMutableArray array];
    for (id item in [self.selected copy]) {
        NSString *s = nil;
        if (self.mode == LNBLModePlugins) {
            s = strv(pluginObject(item), @"remoteUrl");
        } else if (self.mode == LNBLModeNodes) {
            if (isRemoteProxy(item)) s = strv(item, @"remoteUrl");
            else {
                s = strv(item, @"playload");
                if (!s.length) s = msg0(item, @"generateLoonFormat");
            }
        } else {
            id inner = msg0(item, @"remoteRule") ?: msg0(item, @"rule");
            if ([item isKindOfClass:NSClassFromString(@"RemoteRule")] || [inner isKindOfClass:NSClassFromString(@"RemoteRule")]) {
                s = strv([inner isKindOfClass:NSClassFromString(@"RemoteRule")] ? inner : item, @"remoteUrl");
            } else {
                s = strv(inner ?: item, @"playload");
            }
        }
        if (s.length) [lines addObject:s];
    }
    if (!lines.count) {
        [self showToast:@"没有可复制的内容"];
        return;
    }
    UIPasteboard.generalPasteboard.string = [lines componentsJoinedByString:@"\n"];
    [self showToast:[NSString stringWithFormat:@"已复制 %lu 项", (unsigned long)lines.count]];
}

- (void)setSelectedEnabled:(BOOL)enable {
    NSMutableArray *changedItems = [NSMutableArray array];
    NSMutableArray<NSNumber *> *oldStates = [NSMutableArray array];
    for (id item in [self.selected copy]) {
        if (![self batchItemCanToggle:item]) continue;
        BOOL old = itemEnabled(item);
        if (itemSetEnabled(item, enable)) {
            [changedItems addObject:item];
            [oldStates addObject:@(old)];
        }
    }
    if (!changedItems.count) {
        [self showToast:@"选中的项目不支持启用/禁用"];
        return;
    }
    BOOL saved = (self.mode == LNBLModePlugins) ? [self commitLight] : [self commitChange];
    if (!saved) {
        for (NSUInteger i = 0; i < changedItems.count; i++)
            itemSetEnabled(changedItems[i], [oldStates[i] boolValue]);
        saveConfigModelOnly(configForHost(self.host));
        [self reloadData];
        [self showResult:@"保存失败，改动未生效" ok:NO];
        return;
    }
    [self showToast:[NSString stringWithFormat:@"%@ %ld 项", enable ? @"已启用" : @"已禁用", (long)changedItems.count]];
}

- (NSArray *)itemsForKind:(NSString *)kind config:(LNDCConfigModel *)config {
    if ([kind isEqualToString:@"plugins"]) return config.plugins ?: @[];
    if ([kind isEqualToString:@"localRules"]) return config.localRule ?: @[];
    if ([kind isEqualToString:@"remoteRules"]) return config.remoteRules ?: @[];
    if ([kind isEqualToString:@"localNodes"]) return config.proxys ?: @[];
    if ([kind isEqualToString:@"remoteProxies"]) return config.remoteProxys ?: @[];
    return @[];
}

- (NSArray *)allKindsForMode {
    if (self.mode == LNBLModeRules) return @[@"localRules", @"remoteRules"];
    if (self.mode == LNBLModeNodes) return @[@"localNodes", @"remoteProxies"];
    return @[@"plugins"];
}

- (void)refreshRuleArchive {
    // 远程规则的启停/删除还要让规则归档库按配置重算一次，否则隧道仍按旧集合跑。
    if (self.mode != LNBLModeRules) return;
    msgv(ruleManager(), @"flagArchivedRules");
}

- (void)syncConfigSectionsWithRemovals:(NSDictionary *)removals kinds:(NSArray *)kinds {
    LNDCConfigModel *config = configForHost(self.host);
    NSString *path = configFilePath(config);
    if (!config || !path.length) return;
    for (NSString *kind in [self allKindsForMode]) {
        if (kinds && ![kinds containsObject:kind]) continue;
        if ([kind isEqualToString:@"plugins"]) {
            reorderPluginSection(path, [config.plugins copy]);
            continue;
        }
        rewriteSectionFromItems(path, kind, [self itemsForKind:kind config:config], removals[kind]);
    }
}

- (void)scheduleSectionSyncWithRemovals:(NSDictionary *)removals kinds:(NSArray *)kinds {
    NSUInteger gen = ++gSectionSyncGeneration;
    [self syncConfigSectionsWithRemovals:removals kinds:kinds];
    // Loon 保存后常会自己再写一次盘，延迟同步一次覆盖它写回的旧顺序，
    // 期间重新取模型，避免把新发生的启停回退。
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (gen != gSectionSyncGeneration) return;
        [weakSelf syncConfigSectionsWithRemovals:removals kinds:kinds];
    });
}

- (BOOL)commitChange {
    LNDCConfigModel *config = configForHost(self.host);
    BOOL native = nativeConfigSaveAvailable(config);
    BOOL saved = native ? nativeSaveCurrentConfig(config) : saveConfigModelOnly(config);
    if (!saved) return NO;
    // 启停只影响远程项的 enabled，没必要顺手重排本地段落。
    NSArray *kinds = (self.mode == LNBLModeRules) ? @[@"remoteRules"]
                    : (self.mode == LNBLModeNodes) ? @[@"remoteProxies"] : nil;
    if (!native) [self scheduleSectionSyncWithRemovals:nil kinds:kinds];
    [self refreshRuleArchive];
    msgv(dataManager(), @"postChangeNoti");
    [self refreshHost];
    [self reloadData];
    return YES;
}

- (BOOL)commitLight { return [self commitLightForKinds:nil]; }

- (BOOL)commitLightForKinds:(NSArray *)kinds {
    LNDCConfigModel *config = configForHost(self.host);
    BOOL native = nativeConfigSaveAvailable(config);
    BOOL saved = native ? nativeSaveCurrentConfig(config) : saveConfigModelOnly(config);
    if (!saved) return NO;
    if (!native && self.mode == LNBLModePlugins) {
        NSString *path = configFilePath(config);
        NSUInteger gen = ++gPluginOrderGeneration;
        reorderPluginSection(path, [config.plugins copy]);
        // 旧版 Loon 没有可用的解析器保存链路时，保留延迟重排兜底。
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            if (gen != gPluginOrderGeneration) return;
            LNDCConfigModel *latest = configForHost(weakSelf.host) ?: config;
            reorderPluginSection(path, [latest.plugins copy]);
        });
    }
    if (self.mode == LNBLModePlugins) {
        UIViewController *vc = self.host;
        if (vc) {
            @try {
                if ([vc respondsToSelector:NSSelectorFromString(@"setPlugins:")]) {
                    [vc setValue:(config.plugins ?: @[]) forKey:@"plugins"];
                }
            } @catch (NSException *e) {}
            [self reloadHostListsOnly];
        }
    } else {
        // 规则/节点页靠 initData 从配置模型重建 section，单纯 reloadData 不够。
        if (!native) [self scheduleSectionSyncWithRemovals:nil kinds:kinds];
        [self refreshRuleArchive];
        [self refreshHost];
    }
    [self reloadData];
    return YES;
}

- (void)reloadHostListsOnly {
    UIViewController *vc = self.host;
    if (!vc) return;
    @try {
        id list = msg0(vc, @"listView");
        if ([list respondsToSelector:NSSelectorFromString(@"reloadData")]) msgv(list, @"reloadData");
        id icon = msg0(vc, @"iconView");
        if ([icon respondsToSelector:NSSelectorFromString(@"reloadData")]) msgv(icon, @"reloadData");
        for (NSString *key in @[@"collectionView", @"tableView"]) {
            id v = nil;
            @try { v = [vc valueForKey:key]; } @catch (NSException *e) {}
            if ([v respondsToSelector:NSSelectorFromString(@"reloadData")]) msgv(v, @"reloadData");
        }
    } @catch (NSException *e) { LBL(@"轻量刷新异常 %@", e); }
}

- (void)refreshPluginHostLight {
    UIViewController *vc = self.host;
    if (!vc) return;
    if ([vc respondsToSelector:NSSelectorFromString(@"configHasChanged")]) msgv(vc, @"configHasChanged");
    [self reloadHostListsOnly];
}

- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)deleteTapped {
    NSUInteger n = self.selected.count;
    if (!n) return;
    NSString *what = (self.mode == LNBLModePlugins) ? @"插件" : ((self.mode == LNBLModeNodes) ? @"节点" : @"规则");
    NSString *extra;
    if (self.mode == LNBLModePlugins) extra = @"\n相关插件规则也会被移除。";
    else if (self.mode == LNBLModeNodes) extra = @"\n本地节点会从配置删除；订阅只会移除引用，不会删除已下载的节点文件。";
    else extra = @"\n远程规则只会移除引用，不会删除已下载的规则文件。";
    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:[NSString stringWithFormat:@"删除 %lu 个%@？", (unsigned long)n, what]
                         message:[NSString stringWithFormat:@"会先备份当前配置。%@", extra]
                  preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak LNBatchVC *ws = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [ws performDelete];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)performDelete {
    LNDCConfigModel *config = configForHost(self.host);
    if (!config) {
        [self showResult:@"未取到当前配置" ok:NO];
        return;
    }
    if (!backupConfig(config)) {
        [self showResult:@"备份失败，已取消删除" ok:NO];
        return;
    }
    BOOL light = (self.mode == LNBLModePlugins);
    BOOL native = nativeConfigSaveAvailable(config);
    NSArray *picked = [self.selected copy];
    NSArray *origPlugins = config.plugins ?: @[];
    NSArray *origLocal = config.localRule ?: @[];
    NSArray *origRemote = config.remoteRules ?: @[];
    NSArray *origProxys = config.proxys ?: @[];
    NSArray *origRemoteProxys = config.remoteProxys ?: @[];
    NSArray *newLocal = origLocal;
    NSArray *newRemote = origRemote;
    NSArray *pluginSurvivors = nil;
    NSMutableArray *removedModelItems = [NSMutableArray array];
    NSMutableArray *removedPlugins = [NSMutableArray array];
    NSMutableSet *removedPluginURLs = [NSMutableSet set];
    NSMutableDictionary *sectionRemovals = [NSMutableDictionary dictionary];
    NSMutableArray *parserSnapshot = native ? [configParserConfigs() mutableCopy] : nil;
    NSUInteger repairGen = (!native && light) ? ++gPluginRepairGeneration : 0;
    NSError *error = nil;
    @try {
        if (self.mode == LNBLModePlugins) {
            for (id x in picked) {
                NSString *url = pluginURLForObject(x);
                if (url.length) [removedPluginURLs addObject:url];
            }
            pluginSurvivors = arrayByRemovingPlugins(origPlugins, picked);
            NSArray *removed = removedItemsByIdentity(origPlugins, pluginSurvivors);
            for (id p in removed) {
                id plugin = pluginObject(p) ?: p;
                [removedPlugins addObject:plugin];
                [removedModelItems addObject:p];
                NSString *url = pluginURLForObject(p);
                if (url.length) [removedPluginURLs addObject:url];
            }
            config.plugins = pluginSurvivors;
        } else if (self.mode == LNBLModeNodes) {
            NSMutableArray *local = [NSMutableArray array];
            NSMutableArray *remote = [NSMutableArray array];
            for (id x in picked) {
                if (isRemoteProxy(x)) [remote addObject:x];
                else [local addObject:x];
            }
            NSMutableSet *localKeys = [NSMutableSet set];
            NSMutableSet *remoteKeys = [NSMutableSet set];
            for (id n in local) {
                NSString *k = keyForItem(@"localNodes", n);
                if (k.length) [localKeys addObject:k];
            }
            for (id r in remote) {
                NSString *k = keyForItem(@"remoteProxies", r);
                if (k.length) [remoteKeys addObject:k];
            }
            // 页面对象通常就是模型数组里的同一个指针，先精确移除；名称 key 只兜底
            // 页面包装对象和模型对象不一致的情况，避免多个同名节点被一起删除。
            NSArray *newProxys = arrayByRemovingKeys(arrayByRemovingPtrs(origProxys, local), @"localNodes", localKeys);
            NSArray *newRemoteProxys = arrayByRemovingKeys(arrayByRemovingPtrs(origRemoteProxys, remote), @"remoteProxies", remoteKeys);
            config.proxys = newProxys;
            config.remoteProxys = newRemoteProxys;
            NSArray *removedLocal = removedItemsByIdentity(origProxys, newProxys);
            NSArray *removedRemote = removedItemsByIdentity(origRemoteProxys, newRemoteProxys);
            for (id n in removedLocal) {
                NSString *k = keyForItem(@"localNodes", n);
                if (k.length) [localKeys addObject:k];
            }
            for (id n in removedRemote) {
                NSString *k = keyForItem(@"remoteProxies", n);
                if (k.length) [remoteKeys addObject:k];
            }
            [removedModelItems addObjectsFromArray:removedLocal];
            [removedModelItems addObjectsFromArray:removedRemote];
            sectionRemovals[@"localNodes"] = localKeys;
            sectionRemovals[@"remoteProxies"] = remoteKeys;
            LBL(@"节点删除 local=%lu remote=%lu 剩余 local=%lu remote=%lu",
                (unsigned long)local.count, (unsigned long)remote.count,
                (unsigned long)config.proxys.count, (unsigned long)config.remoteProxys.count);
        } else {
            NSMutableArray *local = [NSMutableArray array];
            NSMutableArray *remote = [NSMutableArray array];
            for (id x in picked) {
                if ([x isKindOfClass:NSClassFromString(@"RemoteRule")]) [remote addObject:x];
                else if ([x isKindOfClass:NSClassFromString(@"Rule")]) [local addObject:x];
                else {
                    id rr = msg0(x, @"remoteRule");
                    id r = msg0(x, @"rule");
                    if (rr) [remote addObject:rr];
                    else if (r) [local addObject:r];
                }
            }
            NSMutableSet *localKeys = [NSMutableSet set];
            NSMutableSet *remoteKeys = [NSMutableSet set];
            for (id r in local) {
                NSString *k = keyForItem(@"localRules", r);
                if (k.length) [localKeys addObject:k];
            }
            for (id r in remote) {
                NSString *k = keyForItem(@"remoteRules", r);
                if (k.length) [remoteKeys addObject:k];
            }
            newLocal = arrayByRemovingKeys(arrayByRemovingPtrs(origLocal, local), @"localRules", localKeys);
            newRemote = arrayByRemovingKeys(arrayByRemovingPtrs(origRemote, remote), @"remoteRules", remoteKeys);
            config.localRule = newLocal;
            config.remoteRules = newRemote;
            NSArray *removedLocal = removedItemsByIdentity(origLocal, newLocal);
            NSArray *removedRemote = removedItemsByIdentity(origRemote, newRemote);
            for (id r in removedLocal) {
                NSString *k = keyForItem(@"localRules", r);
                if (k.length) [localKeys addObject:k];
            }
            for (id r in removedRemote) {
                NSString *k = keyForItem(@"remoteRules", r);
                if (k.length) [remoteKeys addObject:k];
            }
            [removedModelItems addObjectsFromArray:removedLocal];
            [removedModelItems addObjectsFromArray:removedRemote];
            sectionRemovals[@"localRules"] = localKeys;
            sectionRemovals[@"remoteRules"] = remoteKeys;
        }

        if (removedModelItems.count == 0) {
            error = [NSError errorWithDomain:@"LoonBatch" code:2
                                    userInfo:@{NSLocalizedDescriptionKey: @"未找到要删除的配置项"}];
        } else if (native) {
            if (!removeConfigParserLines(removedModelItems)) {
                error = [NSError errorWithDomain:@"LoonBatch" code:2
                                        userInfo:@{NSLocalizedDescriptionKey: @"未找到要删除的配置行"}];
            } else if (!nativeSaveCurrentConfig(config)) {
                error = [NSError errorWithDomain:@"LoonBatch" code:3
                                        userInfo:@{NSLocalizedDescriptionKey: @"保存配置失败"}];
            }
        } else {
            [config saveConfigPlayload];
        }
    } @catch (NSException *e) {
        error = [NSError errorWithDomain:@"LoonBatch" code:1 userInfo:@{NSLocalizedDescriptionKey: e.reason ?: e.name}];
        LBL(@"删除异常 %@", e);
    }

    if (error) {
        // 保存失败时把内存模型和解析器恢复到删除前，失败项继续留在列表。
        @try {
            config.plugins = origPlugins;
            config.localRule = origLocal;
            config.remoteRules = origRemote;
            config.proxys = origProxys;
            config.remoteProxys = origRemoteProxys;
            if (native && parserSnapshot) restoreConfigParserConfigs(parserSnapshot);
            saveConfigModelOnly(config);
        } @catch (NSException *e) { LBL(@"回滚异常 %@", e); }
    }
    if (!error && !light) msgv(dataManager(), @"postChangeNoti");

    NSString *warning = nil;
    if (!error && light && pluginSurvivors) {
        config.plugins = pluginSurvivors;
        dropDeletedPluginCache(config, removedPluginURLs);
        LNRuleArchieveManager *mgr = (LNRuleArchieveManager *)ruleManager();
        for (id p in removedPlugins) {
            @try {
                [mgr deletePluginRules:p];
            } @catch (NSException *e) {
                LBL(@"删除插件规则异常 %@", e);
            }
        }
        if (!native) {
            NSString *path = configFilePath(config);
            NSInteger repaired = 0;
            if (!repairPluginSection(path, removedPluginURLs, &repaired))
                warning = @"已删除，但配置修复失败，请检查插件列表";
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                if (repairGen == gPluginRepairGeneration)
                    repairPluginSection(path, removedPluginURLs, NULL);
            });
        }
    }
    if (light) [self refreshPluginHostLight];
    else {
        if (!native) [self scheduleSectionSyncWithRemovals:sectionRemovals kinds:nil];
        [self refreshRuleArchive];
        [self refreshHost];
    }
    [self reloadData];
    LBL(@"已删除 %lu 项 mode=%ld error=%@", (unsigned long)picked.count, (long)self.mode, error);
    if (error) [self showResult:[NSString stringWithFormat:@"删除失败：%@", error.localizedDescription] ok:NO];
    else if (warning) [self showResult:warning ok:NO];
    else [self showResult:@"已删除" ok:YES];
}

- (void)refreshHost {
    UIViewController *vc = self.host;
    if (!vc) return;
    LNDCConfigModel *cfg = configForHost(vc);
    if (!cfg) return;
    NSArray *local = cfg.localRule ?: @[];
    NSArray *remote = cfg.remoteRules ?: @[];
    @try {
        if ([vc respondsToSelector:NSSelectorFromString(@"setRules:")]) [vc setValue:local forKey:@"rules"];
        if ([vc respondsToSelector:NSSelectorFromString(@"setRemoteAllRules:")]) [vc setValue:remote forKey:@"remoteAllRules"];
        if ([vc respondsToSelector:NSSelectorFromString(@"setAllRemoteRules:")]) [vc setValue:remote forKey:@"allRemoteRules"];
        // AllRulesVC 用 configHasChanged，PolicyGroupSelectVC 用 configDidChanged，
        // 这两个入口本来就是为了外部改配置后重建列表准备的。插件页沿用
        // refreshPlugins / initData。
        if ([vc respondsToSelector:NSSelectorFromString(@"configHasChanged")]) msgv(vc, @"configHasChanged");
        else if ([vc respondsToSelector:NSSelectorFromString(@"configDidChanged")]) msgv(vc, @"configDidChanged");
        else if ([vc respondsToSelector:NSSelectorFromString(@"refreshPlugins")]) msgv(vc, @"refreshPlugins");
        else if ([vc respondsToSelector:NSSelectorFromString(@"initData")]) msgv(vc, @"initData");
        id list = msg0(vc, @"listView");
        if ([list respondsToSelector:NSSelectorFromString(@"reloadData")]) msgv(list, @"reloadData");
        id col = msg0(vc, @"iconView");
        if ([col respondsToSelector:NSSelectorFromString(@"reloadData")]) msgv(col, @"reloadData");
        if ([vc respondsToSelector:NSSelectorFromString(@"tableView")]) {
            id tv = msg0(vc, @"tableView");
            if ([tv respondsToSelector:NSSelectorFromString(@"reloadData")]) msgv(tv, @"reloadData");
        }
    } @catch (NSException *e) { LBL(@"刷新异常 %@", e); }
}

- (void)showToast:(NSString *)text {
    if (!self.toastLabel) {
        UILabel *l = [[UILabel alloc] init];
        l.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
        l.textColor = UIColor.whiteColor;
        l.backgroundColor = [UIColor.blackColor colorWithAlphaComponent:0.78];
        l.textAlignment = NSTextAlignmentCenter;
        l.layer.cornerRadius = 14;
        l.clipsToBounds = YES;
        l.alpha = 0;
        l.userInteractionEnabled = NO;
        l.translatesAutoresizingMaskIntoConstraints = NO;
        [self.view addSubview:l];
        [NSLayoutConstraint activateConstraints:@[
            [l.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
            [l.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-20],
            [l.heightAnchor constraintEqualToConstant:36],
            [l.widthAnchor constraintGreaterThanOrEqualToConstant:100],
        ]];
        self.toastLabel = l;
    }
    self.toastLabel.text = [NSString stringWithFormat:@"  %@  ", text];
    self.toastLabel.alpha = 1;
    [self.view bringSubviewToFront:self.toastLabel];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideToast) object:nil];
    [self performSelector:@selector(hideToast) withObject:nil afterDelay:1.4];
}

- (void)hideToast {
    [UIView animateWithDuration:0.25 animations:^{ self.toastLabel.alpha = 0; }];
}

- (void)showResult:(NSString *)msg ok:(BOOL)ok {
    if (!self.view.window) return;
    if (ok) {
        [self showToast:msg];
        return;
    }
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"失败"
                                                                 message:msg
                                                          preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}
@end

#pragma mark - 入口按钮

static const NSInteger kLoonBatchButtonTag = 0x4C42;
static char kLBModeKey;

static BOOL gLNFabCustomPosition;
static CGPoint gLNFabCustomCenter;
static BOOL gLNFabDidDrag;

static UITabBar *LNFabVisibleTabBar(UIView *root, int depth) {
    if (!root || root.hidden || root.alpha < 0.05 || depth > 12) return nil;
    if ([root isKindOfClass:[UITabBar class]]) return (UITabBar *)root;
    for (UIView *sub in root.subviews) {
        UITabBar *bar = LNFabVisibleTabBar(sub, depth + 1);
        if (bar) return bar;
    }
    return nil;
}

static CGFloat LNFabBottomY(UIView *root) {
    CGFloat bottomY = root.bounds.size.height - root.safeAreaInsets.bottom;
    UITabBar *tab = root.window ? LNFabVisibleTabBar(root.window, 0) : nil;
    if (tab) {
        CGRect r = [tab convertRect:tab.bounds toView:root];
        if (r.size.height > 1 && CGRectGetMinY(r) < bottomY) bottomY = CGRectGetMinY(r);
    }
    return bottomY;
}

static CGPoint LNFabClampCenter(CGPoint center, UIView *root, CGSize size) {
    CGFloat minX = root.safeAreaInsets.left + size.width / 2.0 + 8.0;
    CGFloat maxX = root.bounds.size.width - root.safeAreaInsets.right - size.width / 2.0 - 8.0;
    CGFloat minY = root.safeAreaInsets.top + size.height / 2.0 + 8.0;
    CGFloat maxY = LNFabBottomY(root) - size.height / 2.0 - 8.0;
    if (maxX < minX) maxX = minX;
    if (maxY < minY) maxY = minY;
    return CGPointMake(MIN(MAX(center.x, minX), maxX), MIN(MAX(center.y, minY), maxY));
}

static UIImage *LNFabBackground(CGSize size) {
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGContextRef c = ctx.CGContext;
        CGFloat radius = size.height / 2.0;
        UIBezierPath *clip = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, size.width, size.height)
                                                            cornerRadius:radius];
        [clip addClip];
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGFloat components[] = {0.04, 0.52, 1.00, 1.0, 0.37, 0.36, 0.90, 1.0};
        CGFloat locations[] = {0.0, 1.0};
        CGGradientRef gradient = CGGradientCreateWithColorComponents(space, components, locations, 2);
        CGContextDrawLinearGradient(c, gradient, CGPointMake(0, 0), CGPointMake(size.width, size.height), 0);
        CGGradientRelease(gradient);
        CGColorSpaceRelease(space);
        [[UIColor colorWithWhite:1.0 alpha:0.20] setStroke];
        UIBezierPath *border = [UIBezierPath bezierPathWithRoundedRect:
            CGRectInset(CGRectMake(0, 0, size.width, size.height), 0.5, 0.5)
                                                              cornerRadius:radius - 0.5];
        border.lineWidth = 1.0;
        [border stroke];
    }];
}

@interface LNFabDrag : NSObject
@property (nonatomic, assign) CGPoint startCenter;
@end

@implementation LNFabDrag
- (void)pan:(UIPanGestureRecognizer *)g {
    UIView *v = g.view;
    UIView *root = v.superview;
    if (!v || !root) return;
    CGPoint t = [g translationInView:root];
    if (g.state == UIGestureRecognizerStateBegan) {
        gLNFabDidDrag = YES;
        self.startCenter = v.center;
        [v.layer removeAllAnimations];
        v.transform = CGAffineTransformMakeScale(1.04, 1.04);
        v.layer.shadowOpacity = 0.42;
    } else if (g.state == UIGestureRecognizerStateChanged) {
        v.center = LNFabClampCenter(CGPointMake(self.startCenter.x + t.x, self.startCenter.y + t.y), root, v.bounds.size);
    } else if (g.state == UIGestureRecognizerStateEnded ||
               g.state == UIGestureRecognizerStateCancelled ||
               g.state == UIGestureRecognizerStateFailed) {
        gLNFabCustomPosition = YES;
        gLNFabCustomCenter = v.center;
        [UIView animateWithDuration:0.32 delay:0 usingSpringWithDamping:0.62 initialSpringVelocity:0.5
                            options:UIViewAnimationOptionAllowUserInteraction
                         animations:^{
                             v.transform = CGAffineTransformIdentity;
                             v.layer.shadowOpacity = 0.30;
                         } completion:nil];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ gLNFabDidDrag = NO; });
    }
}
@end

static LNFabDrag *gLNFabDrag;

@interface LNBLShared : NSObject
+ (instancetype)shared;
- (void)installOn:(UIViewController *)vc;
- (void)openBatch:(UIButton *)sender;
- (void)fabTouchDown:(UIButton *)sender;
- (void)fabTouchUp:(UIButton *)sender;
@end

@implementation LNBLShared

+ (instancetype)shared {
    static LNBLShared *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [LNBLShared new]; });
    return s;
}

- (LNBLMode)modeForClass:(NSString *)cn {
    if ([cn isEqualToString:@"PolicyGroupSelectVC"]) return LNBLModeNodes;
    if ([cn containsString:@"PluginList"]) return LNBLModePlugins;
    if ([cn containsString:@"AllRulesVC"]) return LNBLModeRules;
    return 0;
}

- (void)fabTouchDown:(UIButton *)sender {
    [UIView animateWithDuration:0.10 animations:^{
        sender.transform = CGAffineTransformMakeScale(0.94, 0.94);
    }];
}

- (void)fabTouchUp:(UIButton *)sender {
    [UIView animateWithDuration:0.35 delay:0 usingSpringWithDamping:0.55 initialSpringVelocity:0.6
                        options:UIViewAnimationOptionAllowUserInteraction
                     animations:^{ sender.transform = CGAffineTransformIdentity; }
                     completion:nil];
}

- (UIButton *)buttonIn:(UIViewController *)vc {
    for (UIView *v in vc.view.subviews)
        if (v.tag == kLoonBatchButtonTag && [v isKindOfClass:[UIButton class]]) return (UIButton *)v;
    return nil;
}

- (void)placeButton:(UIButton *)b on:(UIViewController *)vc {
    if (gLNFabDidDrag) return;
    UIView *root = vc.view;
    CGSize size = b.bounds.size;
    CGPoint fallback = CGPointMake(root.bounds.size.width - size.width / 2.0 - 16.0,
                                   LNFabBottomY(root) - size.height / 2.0 - 16.0);
    CGPoint center = gLNFabCustomPosition ? gLNFabCustomCenter : fallback;
    b.center = LNFabClampCenter(center, root, size);
    b.hidden = vc.presentedViewController != nil;
}

- (void)installOn:(UIViewController *)vc {
    if (!vc || [vc isKindOfClass:NSClassFromString(@"LNBatchVC")]) return;
    NSString *cn = NSStringFromClass([vc class]);
    LNBLMode mode = [self modeForClass:cn];
    if (!mode) return;
    if ([cn isEqualToString:@"PolicyGroupSelectVC"] && boolIvar(vc, "_embeddedInPolicyPager")) return;
    UIButton *b = [self buttonIn:vc];
    if (!b) {
        b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.tag = kLoonBatchButtonTag;
        b.frame = CGRectMake(0, 0, 54, 54);
        b.adjustsImageWhenHighlighted = NO;
        b.showsTouchWhenHighlighted = NO;
        b.tintColor = UIColor.whiteColor;
        UIImageSymbolConfiguration *cfg =
            [UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightSemibold];
        UIImage *icon = [UIImage systemImageNamed:@"checklist" withConfiguration:cfg];
        if (!icon) icon = [UIImage systemImageNamed:@"checkmark.circle" withConfiguration:cfg];
        [b setImage:icon forState:UIControlStateNormal];
        b.imageView.contentMode = UIViewContentModeScaleAspectFit;
        UIImage *bg = LNFabBackground(b.bounds.size);
        [b setBackgroundImage:bg forState:UIControlStateNormal];
        [b setBackgroundImage:bg forState:UIControlStateHighlighted];
        b.layer.shadowColor = [UIColor colorWithRed:0.05 green:0.35 blue:0.85 alpha:1.0].CGColor;
        b.layer.shadowOpacity = 0.30;
        b.layer.shadowRadius = 12;
        b.layer.shadowOffset = CGSizeMake(0, 6);
        b.layer.shadowPath = [UIBezierPath bezierPathWithOvalInRect:b.bounds].CGPath;
        b.accessibilityLabel = @"批量管理";
        b.accessibilityHint = @"打开插件、规则或节点批量管理";
        [b addTarget:self action:@selector(fabTouchDown:) forControlEvents:UIControlEventTouchDown];
        [b addTarget:self action:@selector(fabTouchUp:) forControlEvents:
            UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        if (!gLNFabDrag) gLNFabDrag = [LNFabDrag new];
        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:gLNFabDrag action:@selector(pan:)];
        pan.maximumNumberOfTouches = 1;
        [b addGestureRecognizer:pan];
        [b addTarget:self action:@selector(openBatch:) forControlEvents:UIControlEventTouchUpInside];
        [vc.view addSubview:b];
        LBL(@"入口已加 %@ mode=%ld", cn, (long)mode);
    }
    objc_setAssociatedObject(b, &kLBModeKey, @(mode), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [vc.view bringSubviewToFront:b];
    [self placeButton:b on:vc];
}

- (void)openBatch:(UIButton *)sender {
    if (gLNFabDidDrag) return;
    LNBLMode mode = [objc_getAssociatedObject(sender, &kLBModeKey) integerValue];
    UIViewController *host = nil;
    UIResponder *r = sender;
    while (r) {
        if ([r isKindOfClass:[UIViewController class]]) { host = (UIViewController *)r; break; }
        r = r.nextResponder;
    }
    if (!host) return;
    LNBatchVC *vc = [[LNBatchVC alloc] initWithMode:mode host:host];
    vc.onClose = ^{ sender.hidden = NO; };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    UISheetPresentationController *sheet = nav.sheetPresentationController;
    if (sheet) {
        sheet.detents = @[UISheetPresentationControllerDetent.mediumDetent,
                          UISheetPresentationControllerDetent.largeDetent];
        sheet.selectedDetentIdentifier = UISheetPresentationControllerDetentIdentifierLarge;
        sheet.prefersGrabberVisible = YES;
        sheet.preferredCornerRadius = 16;
        sheet.prefersScrollingExpandsWhenScrolledToEdge = NO;
    }
    sender.hidden = YES;
    [host presentViewController:nav animated:YES completion:nil];
    LBL(@"打开批量页 mode=%ld host=%@", (long)mode, NSStringFromClass([host class]));
}
@end

// 给具体列表类补 viewDidAppear，防止 Swift 覆盖后不调用 super。
// 基类 hook 负责“继承默认实现”的 VC；具体类只包装它自己的 override，并保留原实现。
static void hookViewDidAppear(Class c) {
    if (!c) return;
    SEL sel = sel_registerName("viewDidAppear:");
    Method m = class_getInstanceMethod(c, sel);
    if (!m) return;
    Class super = class_getSuperclass(c);
    Method sm = super ? class_getInstanceMethod(super, sel) : NULL;
    if (m == sm) return;   // 继承来的，基类 hook 已经覆盖
    IMP old = method_getImplementation(m);
    IMP repl = imp_implementationWithBlock(^(id recv, BOOL animated) {
        ((void (*)(id, SEL, BOOL))old)(recv, sel, animated);
        [[LNBLShared shared] installOn:recv];
    });
    method_setImplementation(m, repl);
}

static void hookViewDidLayoutSubviews(Class c) {
    if (!c) return;
    SEL sel = sel_registerName("viewDidLayoutSubviews");
    Method m = class_getInstanceMethod(c, sel);
    if (!m) return;
    Class super = class_getSuperclass(c);
    Method sm = super ? class_getInstanceMethod(super, sel) : NULL;
    if (m == sm) return;
    IMP old = method_getImplementation(m);
    IMP repl = imp_implementationWithBlock(^(id recv) {
        ((void (*)(id, SEL))old)(recv, sel);
        [[LNBLShared shared] installOn:recv];
    });
    method_setImplementation(m, repl);
}

__attribute__((constructor)) static void init(void) {
    @try {
        LBL(@"=== LoonBatch loaded ===");
        LNDCConfigModel *cfg = currentConfig();
        LBL(@"启动配置 %@ plugins=%lu local=%lu remote=%lu", NSStringFromClass([cfg class]),
            (unsigned long)[cfg.plugins count], (unsigned long)[cfg.localRule count], (unsigned long)[cfg.remoteRules count]);
        Class base = [UIViewController class];
        SEL baseSel = sel_registerName("viewDidAppear:");
        Method m = class_getInstanceMethod(base, baseSel);
        if (m) {
            IMP old = method_getImplementation(m);
            IMP repl = imp_implementationWithBlock(^(id recv, BOOL animated) {
                ((void (*)(id, SEL, BOOL))old)(recv, baseSel, animated);
                [[LNBLShared shared] installOn:recv];
            });
            method_setImplementation(m, repl);
        }
        hookViewDidAppear(NSClassFromString(@"PluginListVC"));
        hookViewDidAppear(NSClassFromString(@"_TtC4Loon17PluginListSwiftVC"));
        hookViewDidAppear(NSClassFromString(@"AllRulesVC"));
        hookViewDidAppear(NSClassFromString(@"PolicyGroupSelectVC"));
        hookViewDidLayoutSubviews(NSClassFromString(@"PluginListVC"));
        hookViewDidLayoutSubviews(NSClassFromString(@"_TtC4Loon17PluginListSwiftVC"));
        hookViewDidLayoutSubviews(NSClassFromString(@"AllRulesVC"));
        hookViewDidLayoutSubviews(NSClassFromString(@"PolicyGroupSelectVC"));
    } @catch (NSException *e) { LBL(@"init 异常 %@", e); }
}
