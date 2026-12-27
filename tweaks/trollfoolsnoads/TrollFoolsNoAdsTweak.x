%config(generator=internal);
//
//  TrollFoolsNoAdsTweak.x — TrollFools 去广告（越狱 dylib）
//  通过 MobileSubstrate/ElleKit filter 注入 wiki.qaq.TrollFools。
//
//  官方与修改版都用 @AppStorage("isAdvertisementHiddenV2") 控制应用列表里的
//  推广卡片（TrollRecorder / Reveil / XXTouch Elite / TrollVNC，修改版还多了 Letterpress）。
//  官方 .onAppear 里有 `Double.random(in: 0..<1) < 0.1` 的 10% 重置逻辑，
//  所以右滑 Hide 之后还会不定期冒出来。
//
//  这里直接接管该键：读取恒为 YES，写入一律改写成 YES → 广告 section 永远不渲染，
//  官方那句 10% 概率的重置也改不掉这个值。
//  官方版 / 修改版同 key，一份 dylib 通吃。
//

#import <Foundation/Foundation.h>
#import <objc/runtime.h>

static NSString * const kTFAdHiddenKey = @"isAdvertisementHiddenV2";

static inline BOOL TFNAIsAdKey(NSString *key) {
    return [key isKindOfClass:[NSString class]] && [key isEqualToString:kTFAdHiddenKey];
}

%hook TFDefaults
- (id)objectForKey:(NSString *)key {
    if (TFNAIsAdKey(key)) return @YES;
    return %orig;
}
- (BOOL)boolForKey:(NSString *)key {
    if (TFNAIsAdKey(key)) return YES;
    return %orig;
}
- (id)valueForKey:(NSString *)key {
    if (TFNAIsAdKey(key)) return @YES;
    return %orig;
}
- (void)setBool:(BOOL)value forKey:(NSString *)key {
    %orig(TFNAIsAdKey(key) ? YES : value, key);
}
- (void)setObject:(id)value forKey:(NSString *)key {
    %orig(TFNAIsAdKey(key) ? @YES : value, key);
}
- (void)setValue:(id)value forKey:(NSString *)key {
    %orig(TFNAIsAdKey(key) ? @YES : value, key);
}
%end

%ctor {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    Class cls = [defaults class] ?: [NSUserDefaults class];
    %init(TFDefaults = cls);
    [defaults setBool:YES forKey:kTFAdHiddenKey];
    NSLog(@"[TrollFoolsNoAds] loaded — advertisement hidden");
}
