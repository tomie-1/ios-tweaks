#import "AdPurify.h"
#import "../Core/Config.h"
#import "../Core/Logger.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>

static void InstallHook(Class cls, SEL sel, IMP newImp, IMP *orig) {
    if (!cls) return;
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    if (method_getImplementation(m) == newImp) return;
    if (orig) *orig = method_getImplementation(m);
    if (!class_addMethod(cls, sel, newImp, method_getTypeEncoding(m))) {
        method_setImplementation(m, newImp);
    }
}

static const void *kHiddenByTweakKey = &kHiddenByTweakKey;

static BOOL HookHideOnWindow(const char *className, BOOL (^shouldHide)(void)) {
    Class cls = objc_getClass(className);
    if (!cls) return NO;
    SEL sel = @selector(didMoveToWindow);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return NO;
    void (*orig)(id, SEL) = (void (*)(id, SEL))method_getImplementation(m);
    IMP newImp = imp_implementationWithBlock(^(id selfObj) {
        if (orig) orig(selfObj, sel);
        if (![selfObj isKindOfClass:UIView.class]) return;
        UIView *view = (UIView *)selfObj;
        if (shouldHide()) {
            if (!view.hidden) {
                objc_setAssociatedObject(view, kHiddenByTweakKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            view.hidden = YES;
        } else if (objc_getAssociatedObject(view, kHiddenByTweakKey)) {
            view.hidden = NO;
            objc_setAssociatedObject(view, kHiddenByTweakKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    });
    if (!class_addMethod(cls, sel, newImp, method_getTypeEncoding(m))) {
        method_setImplementation(m, newImp);
    }
    return YES;
}

#pragma mark - 应用内广告拦截（6.17–6.46）

static BOOL (*gOrigSquareAdEnabled)(id, SEL);
static BOOL HookSquareAdEnabled(id self, SEL _cmd) {
    if (SoulDef(kSoulNoAds)) return NO;
    return gOrigSquareAdEnabled ? gOrigSquareAdEnabled(self, _cmd) : NO;
}

static BOOL (*gOrigRecAdEnabled)(id, SEL);
static BOOL HookRecAdEnabled(id self, SEL _cmd) {
    if (SoulDef(kSoulNoAds)) return NO;
    return gOrigRecAdEnabled ? gOrigRecAdEnabled(self, _cmd) : NO;
}

static BOOL (*gOrigGCAdAutoDisplay)(id, SEL);
static BOOL HookGCAdAutoDisplay(id self, SEL _cmd) {
    if (SoulDef(kSoulNoAds)) return NO;
    return gOrigGCAdAutoDisplay ? gOrigGCAdAutoDisplay(self, _cmd) : NO;
}

static void (*gOrigCommentAdRequest)(id, SEL, id);
static void HookCommentAdRequest(id self, SEL _cmd, id done) {
    if (SoulDef(kSoulNoAds)) {
        SoulLog(@"ads: comment request skipped");
        if (done) {
            @try { ((void (^)(BOOL, id))done)(NO, nil); }
            @catch (NSException *e) { SoulLog(@"ads: comment completion threw %@", e.name); }
        }
        return;
    }
    if (gOrigCommentAdRequest) gOrigCommentAdRequest(self, _cmd, done);
}

static void (*gOrigSearchAdRequest)(id, SEL, id, id, id);
static void HookSearchAdRequest(id self, SEL _cmd, id request, id success, id failure) {
    if (SoulDef(kSoulNoAds)) { SoulLog(@"ads: search request skipped"); return; }
    if (gOrigSearchAdRequest) gOrigSearchAdRequest(self, _cmd, request, success, failure);
}

static BOOL (*gOrigSuspendShowAd)(id, SEL);
static BOOL HookSuspendShowAd(id self, SEL _cmd) {
    if (SoulDef(kSoulNoAds)) { SoulLog(@"ads: suspend ad view suppressed"); return NO; }
    return gOrigSuspendShowAd ? gOrigSuspendShowAd(self, _cmd) : NO;
}

static void (*gOrigSuspendShowView)(id, SEL);
static void HookSuspendShowView(id self, SEL _cmd) {
    if (SoulDef(kSoulNoAds)) { SoulLog(@"ads: suspend view suppressed"); return; }
    if (gOrigSuspendShowView) gOrigSuspendShowView(self, _cmd);
}

static void (*gOrigSuspendFirstFloat)(id, SEL, id);
static void HookSuspendFirstFloat(id self, SEL _cmd, id ad) {
    if (SoulDef(kSoulNoAds)) { SoulLog(@"ads: first float ad suppressed"); return; }
    if (gOrigSuspendFirstFloat) gOrigSuspendFirstFloat(self, _cmd, ad);
}

static void (*gOrigAccelPopupPlay)(id, SEL);
static void HookAccelPopupPlay(id self, SEL _cmd) {
    if (SoulDef(kSoulNoAds)) {
        SoulLog(@"ads: accelerate popup suppressed");
        ((UIView *)self).hidden = YES;
        SEL dismissSel = NSSelectorFromString(@"dismiss");
        if ([self respondsToSelector:dismissSel]) {
            ((void (*)(id, SEL))objc_msgSend)(self, dismissSel);
        }
        return;
    }
    if (gOrigAccelPopupPlay) gOrigAccelPopupPlay(self, _cmd);
}

static void (*gOrigRequestTopAdCard)(id, SEL);
static void HookRequestTopAdCard(id self, SEL _cmd) {
    if (SoulDef(kSoulNoAds)) { SoulLog(@"ads: square top ad card skipped"); return; }
    if (gOrigRequestTopAdCard) gOrigRequestTopAdCard(self, _cmd);
}

static id (*gOrigMockVasAdPost)(id, SEL);
static id HookMockVasAdPost(id self, SEL _cmd) {
    if (SoulDef(kSoulNoAds)) { SoulLog(@"ads: vas ad post suppressed"); return nil; }
    return gOrigMockVasAdPost ? gOrigMockVasAdPost(self, _cmd) : nil;
}

static id (*gOrigFollowSectionAd)(id, SEL);
static id HookFollowSectionAd(id self, SEL _cmd) {
    if (SoulDef(kSoulNoAds)) { SoulLog(@"ads: follow feed ad suppressed"); return nil; }
    return gOrigFollowSectionAd ? gOrigFollowSectionAd(self, _cmd) : nil;
}

static BOOL gAdsDone = NO;
BOOL SoulInstallAdHooks(void) {
    if (gAdsDone) return YES;
    BOOL any = NO;
    Class square = objc_getClass("SoulAdSquareViewModel");
    if (square) {
        InstallHook(square, NSSelectorFromString(@"requestAdEnabed"),
                    (IMP)HookSquareAdEnabled, (IMP *)&gOrigSquareAdEnabled);
        any = YES;
    }
    Class rec = objc_getClass("SORecommandSubViewModel");
    if (rec) {
        InstallHook(rec, NSSelectorFromString(@"requestAdEnabed"),
                    (IMP)HookRecAdEnabled, (IMP *)&gOrigRecAdEnabled);
        any = YES;
    }
    Class gc = objc_getClass("SOGCViewController");
    if (gc) {
        InstallHook(gc, NSSelectorFromString(@"nativeAdEnableAutoDisplay"),
                    (IMP)HookGCAdAutoDisplay, (IMP *)&gOrigGCAdAutoDisplay);
        any = YES;
    }
    Class comments = objc_getClass("SOPostCommentsViewModel");
    if (comments) {
        InstallHook(comments, NSSelectorFromString(@"requestAdData:"),
                    (IMP)HookCommentAdRequest, (IMP *)&gOrigCommentAdRequest);
        any = YES;
    }
    Class search = objc_getClass("SOSearchVC");
    if (search) {
        InstallHook(search, NSSelectorFromString(@"requestAd:success:failure:"),
                    (IMP)HookSearchAdRequest, (IMP *)&gOrigSearchAdRequest);
        any = YES;
    }
    Class suspend = objc_getClass("SOSuspendAdManager");
    if (suspend) {
        InstallHook(suspend, NSSelectorFromString(@"showAdView"),
                    (IMP)HookSuspendShowAd, (IMP *)&gOrigSuspendShowAd);
        InstallHook(suspend, NSSelectorFromString(@"showSuspendView"),
                    (IMP)HookSuspendShowView, (IMP *)&gOrigSuspendShowView);
        InstallHook(suspend, NSSelectorFromString(@"tryShowFirsFloatViewWithNativeAd:"),
                    (IMP)HookSuspendFirstFloat, (IMP *)&gOrigSuspendFirstFloat);
        any = YES;
    }
    // 6.46+ 新增独立广告视图与信息流广告位（各自独立基类，避免重复 Hook）
    BOOL (^adsEnabled)(void) = ^BOOL { return SoulDef(kSoulNoAds); };
    const char *adViewClasses[] = {
        "SoulBannerAdBaseView",
        "SoulFlowAdBaseView",
        "SoulAdChatBannerAdView",
        "SoulPersonalBannerAdView",
        "SoulDrawBannerAdView",
        "SoulAdAcceleratePopupView",
    };
    for (size_t i = 0; i < sizeof(adViewClasses) / sizeof(adViewClasses[0]); i++) {
        if (HookHideOnWindow(adViewClasses[i], adsEnabled)) any = YES;
    }
    Class accelPopup = objc_getClass("SoulAdAcceleratePopupView");
    if (accelPopup) {
        InstallHook(accelPopup, NSSelectorFromString(@"playShowAnimation"),
                    (IMP)HookAccelPopupPlay, (IMP *)&gOrigAccelPopupPlay);
        any = YES;
    }
    Class sqMain = objc_getClass("SquareMainRecommandViewModel");
    if (sqMain) {
        InstallHook(sqMain, NSSelectorFromString(@"requestTopAdCard"),
                    (IMP)HookRequestTopAdCard, (IMP *)&gOrigRequestTopAdCard);
        InstallHook(sqMain, NSSelectorFromString(@"mockVasAdPostModel"),
                    (IMP)HookMockVasAdPost, (IMP *)&gOrigMockVasAdPost);
        any = YES;
    }
    Class sqFollow = objc_getClass("SoulSquareFollowedViewModel");
    if (sqFollow) {
        InstallHook(sqFollow, NSSelectorFromString(@"sectionModelForAD"),
                    (IMP)HookFollowSectionAd, (IMP *)&gOrigFollowSectionAd);
        any = YES;
    }
    if (any) {
        gAdsDone = YES;
        SoulLog(@"ads: hooks installed");
    }
    return any;
}

#pragma mark - 界面净化（分项自定义 + 星球卡片数据源级过滤自动重排）

static void InvokeVoidBlock(id block) {
    if (!block) return;
    @try { ((void (^)(void))block)(); }
    @catch (NSException *e) { SoulLog(@"purify: callback threw %@", e.name); }
}

// 1. 聊天页顶部推荐引导
static BOOL (*gOrigTopGuideAllow)(id, SEL, id);
static BOOL HookTopGuideAllow(id self, SEL _cmd, id account) {
    if (SoulPurifyItemOn(kSoulPurifyChatGuide, YES)) { SoulLog(@"purify: chatlist top guide blocked"); return NO; }
    return gOrigTopGuideAllow ? gOrigTopGuideAllow(self, _cmd, account) : NO;
}

static void (*gOrigTopGuideShow)(id, SEL, id, id);
static void HookTopGuideShow(id self, SEL _cmd, id view, id completion) {
    if (SoulPurifyItemOn(kSoulPurifyChatGuide, YES)) {
        SoulLog(@"purify: chatlist top guide view suppressed");
        InvokeVoidBlock(completion);
        return;
    }
    if (gOrigTopGuideShow) gOrigTopGuideShow(self, _cmd, view, completion);
}

// 2. 私聊长按菜单「问问豚豚」
static BOOL (*gOrigAllowAskTunTun)(id, SEL, id);
static BOOL HookAllowAskTunTun(id self, SEL _cmd, id msg) {
    if (SoulPurifyItemOn(kSoulPurifyTunTun, YES)) return NO;
    return gOrigAllowAskTunTun ? gOrigAllowAskTunTun(self, _cmd, msg) : NO;
}

// 3. 全局活动弹窗 + Furion 星球弹窗/引导卡
static void (*gOrigGlobalShowModel)(id, SEL, id);
static void HookGlobalShowModel(id self, SEL _cmd, id model) {
    if (SoulPurifyItemOn(kSoulPurifyGlobalPopup, YES)) {
        SoulLog(@"purify: global popup model suppressed");
        return;
    }
    if (gOrigGlobalShowModel) gOrigGlobalShowModel(self, _cmd, model);
}

static BOOL (*gOrigGlobalShowPopup)(id, SEL, id, id, BOOL, id, double, id, id, id);
static BOOL HookGlobalShowPopup(id self, SEL _cmd, id a, id pid, BOOL pull, id type,
                                double exp, id report, id ext, id closeBlock) {
    if (SoulPurifyItemOn(kSoulPurifyGlobalPopup, YES)) {
        SoulLog(@"purify: global popup suppressed");
        InvokeVoidBlock(closeBlock);
        return NO;
    }
    return gOrigGlobalShowPopup ? gOrigGlobalShowPopup(self, _cmd, a, pid, pull, type, exp, report, ext, closeBlock) : NO;
}

static void (*gOrigFurionPlanetPopup)(id, SEL, id, id);
static void HookFurionPlanetPopup(id self, SEL _cmd, id model, id closeHandle) {
    if (SoulPurifyItemOn(kSoulPurifyGlobalPopup, YES)) {
        SoulLog(@"purify: furion planet popup suppressed");
        InvokeVoidBlock(closeHandle);
        return;
    }
    if (gOrigFurionPlanetPopup) gOrigFurionPlanetPopup(self, _cmd, model, closeHandle);
}

static void (*gOrigFurionNewUserPopup)(id, SEL, id, id);
static void HookFurionNewUserPopup(id self, SEL _cmd, id model, id closeHandle) {
    if (SoulPurifyItemOn(kSoulPurifyGlobalPopup, YES)) {
        SoulLog(@"purify: furion undertake popup suppressed");
        InvokeVoidBlock(closeHandle);
        return;
    }
    if (gOrigFurionNewUserPopup) gOrigFurionNewUserPopup(self, _cmd, model, closeHandle);
}

static void (*gOrigFurionCardGuide25)(id, SEL, id, id);
static void HookFurionCardGuide25(id self, SEL _cmd, id model, id closeHandle) {
    if (SoulPurifyItemOn(kSoulPurifyGlobalPopup, YES)) {
        SoulLog(@"purify: furion card guide suppressed");
        InvokeVoidBlock(closeHandle);
        return;
    }
    if (gOrigFurionCardGuide25) gOrigFurionCardGuide25(self, _cmd, model, closeHandle);
}

static void (*gOrigFurionCardGuideSix)(id, SEL, id, id);
static void HookFurionCardGuideSix(id self, SEL _cmd, id model, id closeHandle) {
    if (SoulPurifyItemOn(kSoulPurifyGlobalPopup, YES)) {
        SoulLog(@"purify: furion six card guide suppressed");
        InvokeVoidBlock(closeHandle);
        return;
    }
    if (gOrigFurionCardGuideSix) gOrigFurionCardGuideSix(self, _cmd, model, closeHandle);
}

// 4. 广场关注页语聊房插卡
static id (*gOrigFollowChatRooms)(id, SEL);
static id HookFollowChatRooms(id self, SEL _cmd) {
    if (SoulPurifyItemOn(kSoulPurifyFollowRooms, YES)) return @[];
    return gOrigFollowChatRooms ? gOrigFollowChatRooms(self, _cmd) : nil;
}

// 5. 星球福袋与红点 + 星球卡片数据源过滤（兼容 Planet 5 / Planet 6 + 合并探索叠卡 + 槽位自动重排）
static char kPlanetOrigStyleKey;
static BOOL gPlanetCompactReflow = NO;

static NSString *PlanetCardStringProp(id card, const char *selName) {
    SEL sel = sel_registerName(selName);
    if (![card respondsToSelector:sel]) return @"";
    id v = ((id (*)(id, SEL))objc_msgSend)(card, sel);
    return [v isKindOfClass:NSString.class] ? (NSString *)v : @"";
}

static NSInteger PlanetCardIntProp(id card, const char *selName, NSInteger fallback) {
    SEL sel = sel_registerName(selName);
    if (![card respondsToSelector:sel]) return fallback;
    return ((NSInteger (*)(id, SEL))objc_msgSend)(card, sel);
}

static BOOL ShouldHideSinglePlanetCard(id card) {
    if (!card) return NO;
    NSInteger t = PlanetCardIntProp(card, "type", -1);
    NSString *title = PlanetCardStringProp(card, "title");
    NSString *typeName = PlanetCardStringProp(card, "typeName").uppercaseString;
    NSString *jumpUrl = PlanetCardStringProp(card, "jumpUrl").lowercaseString;

    if (SoulPurifyItemOn(kSoulPurifyCardParty, NO)) {
        if (t == 5 || [title containsString:@"派对"] || [typeName containsString:@"PARTY"]) return YES;
    }
    if (SoulPurifyItemOn(kSoulPurifyCardMask, NO)) {
        if (t == 7 || [title containsString:@"萌面"] || [typeName containsString:@"MASK"]) return YES;
    }
    if (SoulPurifyItemOn(kSoulPurifyCardTavern, NO)) {
        if (t == 23 || [title containsString:@"酒馆"] || [typeName containsString:@"TAVERN"]) return YES;
    }
    if (SoulPurifyItemOn(kSoulPurifyCardExplore, NO)) {
        if (t == 15 ||
            [title containsString:@"同城群"] || [title containsString:@"兴趣群"] || [title containsString:@"群组"] ||
            [title containsString:@"校园"] || [title containsString:@"实验室"] ||
            [typeName containsString:@"GROUP"] || [typeName containsString:@"CAMPUS"] ||
            [typeName containsString:@"SCHOOL"] || [typeName containsString:@"LAB"] ||
            [jumpUrl containsString:@"groupsquare"] || [jumpUrl containsString:@"campus"] ||
            [jumpUrl containsString:@"planet-lab"]) return YES;
    }
    if (SoulPurifyItemOn(kSoulPurifyCardLoveBell, NO)) {
        if ([title containsString:@"奇遇铃"] || [typeName containsString:@"LOVEBELL"] ||
            [jumpUrl containsString:@"love_bell"]) return YES;
    }
    if (SoulPurifyItemOn(kSoulPurifyCardVoice, NO)) {
        if (t == 2 || [title containsString:@"语音匹配"]) return YES;
    }
    if (SoulPurifyItemOn(kSoulPurifyCardSoul, NO)) {
        if (t == 3 || [title containsString:@"灵魂匹配"]) return YES;
    }
    return NO;
}

static BOOL AnyPlanetCardFilterEnabled(void) {
    return SoulPurifyItemOn(kSoulPurifyCardParty, NO) ||
           SoulPurifyItemOn(kSoulPurifyCardMask, NO) ||
           SoulPurifyItemOn(kSoulPurifyCardTavern, NO) ||
           SoulPurifyItemOn(kSoulPurifyCardLoveBell, NO) ||
           SoulPurifyItemOn(kSoulPurifyCardExplore, NO) ||
           SoulPurifyItemOn(kSoulPurifyCardVoice, NO) ||
           SoulPurifyItemOn(kSoulPurifyCardSoul, NO);
}

static NSArray *FilterPlanetSubCards(NSArray *orig) {
    if (![orig isKindOfClass:NSArray.class] || !orig.count) return orig;
    if (!AnyPlanetCardFilterEnabled()) return orig;
    NSMutableArray *kept = [NSMutableArray arrayWithCapacity:orig.count];
    for (id item in orig) {
        if (!ShouldHideSinglePlanetCard(item)) [kept addObject:item];
    }
    return kept;
}

static BOOL ShouldHidePlanetContainerCard(id card) {
    if (!card) return NO;
    // 若容器卡片本身已挂载子卡（如 奇遇铃/同城群/校园吧/实验室 叠卡），检查过滤后是否还有剩余子卡
    const char *ivars[] = { "_childCards", "_secondCards", "_scrollCards", "_switchCards" };
    BOOL sawSubContainer = NO;
    for (size_t i = 0; i < sizeof(ivars) / sizeof(ivars[0]); i++) {
        Ivar iv = class_getInstanceVariable([card class], ivars[i]);
        id raw = iv ? object_getIvar(card, iv) : nil;
        if ([raw isKindOfClass:NSArray.class] && [(NSArray *)raw count] > 0) {
            sawSubContainer = YES;
            NSArray *kept = FilterPlanetSubCards((NSArray *)raw);
            if (kept.count > 0) return NO;
        }
    }
    if (sawSubContainer) return YES;
    return ShouldHideSinglePlanetCard(card);
}

static void SyncCardStyleForReflow(id card, BOOL compact) {
    SEL styleSel = NSSelectorFromString(@"style");
    SEL setStyleSel = NSSelectorFromString(@"setStyle:");
    if (![card respondsToSelector:styleSel] || ![card respondsToSelector:setStyleSel]) return;
    NSNumber *saved = objc_getAssociatedObject(card, &kPlanetOrigStyleKey);
    NSInteger current = ((NSInteger (*)(id, SEL))objc_msgSend)(card, styleSel);
    if (!saved) {
        saved = @(current);
        objc_setAssociatedObject(card, &kPlanetOrigStyleKey, saved, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSInteger origStyle = saved.integerValue;
    NSInteger target = (compact && origStyle == 2) ? 1 : origStyle;
    if (current != target) {
        ((void (*)(id, SEL, NSInteger))objc_msgSend)(card, setStyleSel, target);
    }
}

static NSArray *FilterPlanetCoreCards(NSArray *orig) {
    if (![orig isKindOfClass:NSArray.class] || !orig.count) return orig;
    if (!AnyPlanetCardFilterEnabled()) {
        gPlanetCompactReflow = NO;
        for (id card in orig) SyncCardStyleForReflow(card, NO);
        return orig;
    }
    NSMutableArray *kept = [NSMutableArray arrayWithCapacity:orig.count];
    for (id card in orig) {
        if (!ShouldHidePlanetContainerCard(card)) [kept addObject:card];
    }
    BOOL compact = (kept.count > 0 && kept.count <= 2);
    gPlanetCompactReflow = compact;
    for (id card in kept) SyncCardStyleForReflow(card, compact);
    return kept;
}

static NSArray *FilterPlanetCardModels(NSArray *orig) {
    if (![orig isKindOfClass:NSArray.class] || !orig.count) return orig;
    if (!AnyPlanetCardFilterEnabled()) return orig;
    SEL cfgSel = NSSelectorFromString(@"config");
    NSMutableArray *kept = [NSMutableArray arrayWithCapacity:orig.count];
    for (id item in orig) {
        id cfg = [item respondsToSelector:cfgSel] ? ((id (*)(id, SEL))objc_msgSend)(item, cfgSel) : item;
        if (!ShouldHidePlanetContainerCard(cfg)) [kept addObject:item];
    }
    gPlanetCompactReflow = (kept.count > 0 && kept.count <= 2);
    return kept;
}

static BOOL (*gOrigPlanetShowLuckyBag)(id, SEL);
static BOOL HookPlanetShowLuckyBag(id self, SEL _cmd) {
    if (SoulPurifyItemOn(kSoulPurifyLuckyBag, YES)) return NO;
    return gOrigPlanetShowLuckyBag ? gOrigPlanetShowLuckyBag(self, _cmd) : NO;
}

static BOOL (*gOrigPlanetShowRedMind)(id, SEL);
static BOOL HookPlanetShowRedMind(id self, SEL _cmd) {
    if (SoulPurifyItemOn(kSoulPurifyLuckyBag, YES)) return NO;
    return gOrigPlanetShowRedMind ? gOrigPlanetShowRedMind(self, _cmd) : NO;
}

static BOOL (*gOrigPlanetHeaderHideLucky)(id, SEL);
static BOOL HookPlanetHeaderHideLucky(id self, SEL _cmd) {
    if (SoulPurifyItemOn(kSoulPurifyLuckyBag, YES)) return YES;
    return gOrigPlanetHeaderHideLucky ? gOrigPlanetHeaderHideLucky(self, _cmd) : NO;
}

static BOOL (*gOrigPlanetLuckyRed)(id, SEL);
static BOOL HookPlanetLuckyRed(id self, SEL _cmd) {
    if (SoulPurifyItemOn(kSoulPurifyLuckyBag, YES)) return NO;
    return gOrigPlanetLuckyRed ? gOrigPlanetLuckyRed(self, _cmd) : NO;
}

static BOOL (*gOrigPlanetShowChatRoom)(id, SEL);
static BOOL HookPlanetShowChatRoom(id self, SEL _cmd) {
    if (SoulPurifyItemOn(kSoulPurifyCardParty, NO)) return NO;
    return gOrigPlanetShowChatRoom ? gOrigPlanetShowChatRoom(self, _cmd) : NO;
}

static BOOL (*gOrigPlanetShowLab)(id, SEL);
static BOOL HookPlanetShowLab(id self, SEL _cmd) {
    if (SoulPurifyItemOn(kSoulPurifyCardExplore, NO)) return NO;
    return gOrigPlanetShowLab ? gOrigPlanetShowLab(self, _cmd) : NO;
}

static id (*gOrigPlanetConfigCards)(id, SEL);
static id HookPlanetConfigCards(id self, SEL _cmd) {
    id cards = gOrigPlanetConfigCards ? gOrigPlanetConfigCards(self, _cmd) : nil;
    return FilterPlanetCoreCards(cards);
}

static id (*gOrigPlanetSectionCoreCards)(id, SEL);
static id HookPlanetSectionCoreCards(id self, SEL _cmd) {
    id cards = gOrigPlanetSectionCoreCards ? gOrigPlanetSectionCoreCards(self, _cmd) : nil;
    return FilterPlanetCoreCards(cards);
}

static id (*gOrigPlanetSectionCards)(id, SEL);
static id HookPlanetSectionCards(id self, SEL _cmd) {
    id cards = gOrigPlanetSectionCards ? gOrigPlanetSectionCards(self, _cmd) : nil;
    return FilterPlanetCardModels(cards);
}

static id (*gOrigPlanetSecondCards)(id, SEL);
static id HookPlanetSecondCards(id self, SEL _cmd) {
    id cards = gOrigPlanetSecondCards ? gOrigPlanetSecondCards(self, _cmd) : nil;
    return FilterPlanetSubCards(cards);
}

static id (*gOrigPlanetChildCards)(id, SEL);
static id HookPlanetChildCards(id self, SEL _cmd) {
    id cards = gOrigPlanetChildCards ? gOrigPlanetChildCards(self, _cmd) : nil;
    return FilterPlanetSubCards(cards);
}

static id (*gOrigPlanetSwitchCards)(id, SEL);
static id HookPlanetSwitchCards(id self, SEL _cmd) {
    id cards = gOrigPlanetSwitchCards ? gOrigPlanetSwitchCards(self, _cmd) : nil;
    return FilterPlanetSubCards(cards);
}

static id (*gOrigPlanetSixCardList)(id, SEL);
static id HookPlanetSixCardList(id self, SEL _cmd) {
    id cards = gOrigPlanetSixCardList ? gOrigPlanetSixCardList(self, _cmd) : nil;
    return FilterPlanetCoreCards(cards);
}

static id (*gOrigPlanetSixScrollCards)(id, SEL);
static id HookPlanetSixScrollCards(id self, SEL _cmd) {
    id cards = gOrigPlanetSixScrollCards ? gOrigPlanetSixScrollCards(self, _cmd) : nil;
    return FilterPlanetSubCards(cards);
}

static NSInteger (*gOrigPlanetSixSlotIndex)(id, SEL, id, NSInteger);
static NSInteger HookPlanetSixSlotIndex(id self, SEL _cmd, id card, NSInteger fallbackIndex) {
    if (AnyPlanetCardFilterEnabled()) return fallbackIndex;
    return gOrigPlanetSixSlotIndex ? gOrigPlanetSixSlotIndex(self, _cmd, card, fallbackIndex) : fallbackIndex;
}

static NSUInteger (*gOrigPlanetHeightFlex)(id, SEL);
static NSUInteger HookPlanetHeightFlex(id self, SEL _cmd) {
    if (gPlanetCompactReflow && AnyPlanetCardFilterEnabled()) return 1;
    return gOrigPlanetHeightFlex ? gOrigPlanetHeightFlex(self, _cmd) : 1;
}

static BOOL gPurifyDone = NO;
BOOL SoulInstallPurifyHooks(void) {
    if (gPurifyDone) return YES;
    BOOL any = NO;
    if (HookHideOnWindow("_TtC12SOMainSquare24SOMainSquareFloatingBall",
                         ^BOOL { return SoulPurifyItemOn(kSoulPurifyFloatingBall, YES); })) any = YES;
    if (HookHideOnWindow("PlanetLuckyView",
                         ^BOOL { return SoulPurifyItemOn(kSoulPurifyLuckyBag, YES); })) any = YES;

    Class guideMgr = objc_getClass("SOChatListTopRecommendGuideManager");
    if (guideMgr) {
        InstallHook(guideMgr, NSSelectorFromString(@"frequencyAllowsAccount:"),
                    (IMP)HookTopGuideAllow, (IMP *)&gOrigTopGuideAllow);
        any = YES;
    }
    Class guideView = objc_getClass("SOChatListTopRecommendGuideView");
    if (guideView) {
        InstallHook(guideView, NSSelectorFromString(@"showInView:completion:"),
                    (IMP)HookTopGuideShow, (IMP *)&gOrigTopGuideShow);
        any = YES;
    }
    Class menuHandler = objc_getClass("SOPCMenuHandler");
    if (menuHandler) {
        InstallHook(menuHandler, NSSelectorFromString(@"msgTypeAllowsAskTunTun:"),
                    (IMP)HookAllowAskTunTun, (IMP *)&gOrigAllowAskTunTun);
        any = YES;
    }
    Class globalPopup = objc_getClass("SOGlobalPopupViewManager");
    if (globalPopup) {
        InstallHook(globalPopup, NSSelectorFromString(@"showPopViewWithModel:"),
                    (IMP)HookGlobalShowModel, (IMP *)&gOrigGlobalShowModel);
        InstallHook(globalPopup, NSSelectorFromString(@"showPopup:pid:needPull:messageType:expirationTimeStamp:dataReport:extMap:closeBlock:"),
                    (IMP)HookGlobalShowPopup, (IMP *)&gOrigGlobalShowPopup);
        any = YES;
    }
    Class furion25 = objc_getClass("SOFurionHandler25");
    if (furion25) {
        InstallHook(furion25, NSSelectorFromString(@"handleDetailCode_planetPopupWindow:closeHandle:"),
                    (IMP)HookFurionPlanetPopup, (IMP *)&gOrigFurionPlanetPopup);
        InstallHook(furion25, NSSelectorFromString(@"handleDetailCode_newUserUndertakePopup:closeHandle:"),
                    (IMP)HookFurionNewUserPopup, (IMP *)&gOrigFurionNewUserPopup);
        InstallHook(furion25, NSSelectorFromString(@"handleCardGuide:closeHandle:"),
                    (IMP)HookFurionCardGuide25, (IMP *)&gOrigFurionCardGuide25);
        any = YES;
    }
    Class furionSix = objc_getClass("SOFurionSixHandler25");
    if (furionSix) {
        InstallHook(furionSix, NSSelectorFromString(@"handleCardGuide:closeHandle:"),
                    (IMP)HookFurionCardGuideSix, (IMP *)&gOrigFurionCardGuideSix);
        any = YES;
    }
    Class followRooms = objc_getClass("SORecommandSquareChatModel");
    if (followRooms) {
        InstallHook(followRooms, NSSelectorFromString(@"chatRoomInfos"),
                    (IMP)HookFollowChatRooms, (IMP *)&gOrigFollowChatRooms);
        any = YES;
    }
    Class planetCfg = objc_getClass("SoulPlanetConfig");
    if (planetCfg) {
        InstallHook(planetCfg, NSSelectorFromString(@"showLuckyBag"),
                    (IMP)HookPlanetShowLuckyBag, (IMP *)&gOrigPlanetShowLuckyBag);
        InstallHook(planetCfg, NSSelectorFromString(@"showRedMind"),
                    (IMP)HookPlanetShowRedMind, (IMP *)&gOrigPlanetShowRedMind);
        InstallHook(planetCfg, NSSelectorFromString(@"coreCards"),
                    (IMP)HookPlanetConfigCards, (IMP *)&gOrigPlanetConfigCards);
        any = YES;
    }
    Class planetSection = objc_getClass("SoulPlanetCardsSectionModel");
    if (planetSection) {
        InstallHook(planetSection, NSSelectorFromString(@"coreCards"),
                    (IMP)HookPlanetSectionCoreCards, (IMP *)&gOrigPlanetSectionCoreCards);
        InstallHook(planetSection, NSSelectorFromString(@"cards"),
                    (IMP)HookPlanetSectionCards, (IMP *)&gOrigPlanetSectionCards);
        any = YES;
    }
    Class planetCardCfg = objc_getClass("SoulPlanetCardConfig");
    if (planetCardCfg) {
        InstallHook(planetCardCfg, NSSelectorFromString(@"secondCards"),
                    (IMP)HookPlanetSecondCards, (IMP *)&gOrigPlanetSecondCards);
        InstallHook(planetCardCfg, NSSelectorFromString(@"childCards"),
                    (IMP)HookPlanetChildCards, (IMP *)&gOrigPlanetChildCards);
        InstallHook(planetCardCfg, NSSelectorFromString(@"switchCards"),
                    (IMP)HookPlanetSwitchCards, (IMP *)&gOrigPlanetSwitchCards);
        any = YES;
    }
    Class planetSixCfg = objc_getClass("SoulPlanetSixCardConfigModel");
    if (planetSixCfg) {
        InstallHook(planetSixCfg, NSSelectorFromString(@"cardList"),
                    (IMP)HookPlanetSixCardList, (IMP *)&gOrigPlanetSixCardList);
        any = YES;
    }
    Class planetSixItem = objc_getClass("SoulPlanetSixCardItemModel");
    if (planetSixItem) {
        InstallHook(planetSixItem, NSSelectorFromString(@"scrollCards"),
                    (IMP)HookPlanetSixScrollCards, (IMP *)&gOrigPlanetSixScrollCards);
        any = YES;
    }
    Class planetSixView = objc_getClass("SoulPlanetSixFlexCardsView");
    if (planetSixView) {
        InstallHook(planetSixView, NSSelectorFromString(@"slotIndexForCard:fallbackIndex:"),
                    (IMP)HookPlanetSixSlotIndex, (IMP *)&gOrigPlanetSixSlotIndex);
        any = YES;
    }
    Class planetParties = objc_getClass("SoulPlanetPartiesConfig");
    if (planetParties) {
        InstallHook(planetParties, NSSelectorFromString(@"showChatRoom"),
                    (IMP)HookPlanetShowChatRoom, (IMP *)&gOrigPlanetShowChatRoom);
        any = YES;
    }
    Class planetLab = objc_getClass("SoulPlanetLaboratoryConfig");
    if (planetLab) {
        InstallHook(planetLab, NSSelectorFromString(@"showLaboratory"),
                    (IMP)HookPlanetShowLab, (IMP *)&gOrigPlanetShowLab);
        any = YES;
    }
    Class planetHeader = objc_getClass("SoulPlanetCardsSectionHeader");
    if (planetHeader) {
        InstallHook(planetHeader, NSSelectorFromString(@"hideLuckyBagEntry"),
                    (IMP)HookPlanetHeaderHideLucky, (IMP *)&gOrigPlanetHeaderHideLucky);
        any = YES;
    }
    Class planetLucky = objc_getClass("PlanetLuckyView");
    if (planetLucky) {
        InstallHook(planetLucky, NSSelectorFromString(@"soulRedShouldShow"),
                    (IMP)HookPlanetLuckyRed, (IMP *)&gOrigPlanetLuckyRed);
        any = YES;
    }
    Class planetCardModel = objc_getClass("SoulPlanetCardModel");
    if (planetCardModel) {
        InstallHook(planetCardModel, NSSelectorFromString(@"heightFlex"),
                    (IMP)HookPlanetHeightFlex, (IMP *)&gOrigPlanetHeightFlex);
        any = YES;
    }
    if (any) {
        gPurifyDone = YES;
        SoulLog(@"purify: hooks installed");
    }
    return any;
}
