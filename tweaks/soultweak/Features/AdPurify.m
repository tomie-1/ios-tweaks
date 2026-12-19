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

static BOOL HookHideOnWindow(const char *className, BOOL (^shouldHide)(void)) {
    Class cls = objc_getClass(className);
    if (!cls) return NO;
    SEL sel = @selector(didMoveToWindow);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return NO;
    void (*orig)(id, SEL) = (void (*)(id, SEL))method_getImplementation(m);
    IMP newImp = imp_implementationWithBlock(^(id selfObj) {
        if (orig) orig(selfObj, sel);
        if (shouldHide()) ((UIView *)selfObj).hidden = YES;
    });
    if (!class_addMethod(cls, sel, newImp, method_getTypeEncoding(m))) {
        method_setImplementation(m, newImp);
    }
    return YES;
}

#pragma mark - 应用内广告拦截（6.17–6.46）

static BOOL (*gOrigSquareAdEnabled)(id, SEL);
static BOOL HookSquareAdEnabled(id self, SEL _cmd) {
    if (SoulDef(kFxNoAds)) return NO;
    return gOrigSquareAdEnabled ? gOrigSquareAdEnabled(self, _cmd) : NO;
}

static BOOL (*gOrigRecAdEnabled)(id, SEL);
static BOOL HookRecAdEnabled(id self, SEL _cmd) {
    if (SoulDef(kFxNoAds)) return NO;
    return gOrigRecAdEnabled ? gOrigRecAdEnabled(self, _cmd) : NO;
}

static BOOL (*gOrigGCAdAutoDisplay)(id, SEL);
static BOOL HookGCAdAutoDisplay(id self, SEL _cmd) {
    if (SoulDef(kFxNoAds)) return NO;
    return gOrigGCAdAutoDisplay ? gOrigGCAdAutoDisplay(self, _cmd) : NO;
}

static void (*gOrigCommentAdRequest)(id, SEL, id);
static void HookCommentAdRequest(id self, SEL _cmd, id done) {
    if (SoulDef(kFxNoAds)) {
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
    if (SoulDef(kFxNoAds)) { SoulLog(@"ads: search request skipped"); return; }
    if (gOrigSearchAdRequest) gOrigSearchAdRequest(self, _cmd, request, success, failure);
}

static BOOL (*gOrigSuspendShowAd)(id, SEL);
static BOOL HookSuspendShowAd(id self, SEL _cmd) {
    if (SoulDef(kFxNoAds)) { SoulLog(@"ads: suspend ad view suppressed"); return NO; }
    return gOrigSuspendShowAd ? gOrigSuspendShowAd(self, _cmd) : NO;
}

static void (*gOrigSuspendShowView)(id, SEL);
static void HookSuspendShowView(id self, SEL _cmd) {
    if (SoulDef(kFxNoAds)) { SoulLog(@"ads: suspend view suppressed"); return; }
    if (gOrigSuspendShowView) gOrigSuspendShowView(self, _cmd);
}

static void (*gOrigSuspendFirstFloat)(id, SEL, id);
static void HookSuspendFirstFloat(id self, SEL _cmd, id ad) {
    if (SoulDef(kFxNoAds)) { SoulLog(@"ads: first float ad suppressed"); return; }
    if (gOrigSuspendFirstFloat) gOrigSuspendFirstFloat(self, _cmd, ad);
}

static void (*gOrigAccelPopupPlay)(id, SEL);
static void HookAccelPopupPlay(id self, SEL _cmd) {
    if (SoulDef(kFxNoAds)) {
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
    if (SoulDef(kFxNoAds)) { SoulLog(@"ads: square top ad card skipped"); return; }
    if (gOrigRequestTopAdCard) gOrigRequestTopAdCard(self, _cmd);
}

static id (*gOrigMockVasAdPost)(id, SEL);
static id HookMockVasAdPost(id self, SEL _cmd) {
    if (SoulDef(kFxNoAds)) { SoulLog(@"ads: vas ad post suppressed"); return nil; }
    return gOrigMockVasAdPost ? gOrigMockVasAdPost(self, _cmd) : nil;
}

static id (*gOrigFollowSectionAd)(id, SEL);
static id HookFollowSectionAd(id self, SEL _cmd) {
    if (SoulDef(kFxNoAds)) { SoulLog(@"ads: follow feed ad suppressed"); return nil; }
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
    BOOL (^adsEnabled)(void) = ^BOOL { return SoulDef(kFxNoAds); };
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
    if (SoulPurifyItemOn(kFxPurifyChatGuide, YES)) { SoulLog(@"purify: chatlist top guide blocked"); return NO; }
    return gOrigTopGuideAllow ? gOrigTopGuideAllow(self, _cmd, account) : NO;
}

static void (*gOrigTopGuideShow)(id, SEL, id, id);
static void HookTopGuideShow(id self, SEL _cmd, id view, id completion) {
    if (SoulPurifyItemOn(kFxPurifyChatGuide, YES)) {
        SoulLog(@"purify: chatlist top guide view suppressed");
        InvokeVoidBlock(completion);
        return;
    }
    if (gOrigTopGuideShow) gOrigTopGuideShow(self, _cmd, view, completion);
}

// 2. 私聊长按菜单「问问豚豚」
static BOOL (*gOrigAllowAskTunTun)(id, SEL, id);
static BOOL HookAllowAskTunTun(id self, SEL _cmd, id msg) {
    if (SoulPurifyItemOn(kFxPurifyTunTun, YES)) return NO;
    return gOrigAllowAskTunTun ? gOrigAllowAskTunTun(self, _cmd, msg) : NO;
}

// 3. 全局活动弹窗 + Furion 星球弹窗/引导卡
static void (*gOrigGlobalShowModel)(id, SEL, id);
static void HookGlobalShowModel(id self, SEL _cmd, id model) {
    if (SoulPurifyItemOn(kFxPurifyGlobalPopup, YES)) {
        SoulLog(@"purify: global popup model suppressed");
        return;
    }
    if (gOrigGlobalShowModel) gOrigGlobalShowModel(self, _cmd, model);
}

static BOOL (*gOrigGlobalShowPopup)(id, SEL, id, id, BOOL, id, double, id, id, id);
static BOOL HookGlobalShowPopup(id self, SEL _cmd, id a, id pid, BOOL pull, id type,
                                double exp, id report, id ext, id closeBlock) {
    if (SoulPurifyItemOn(kFxPurifyGlobalPopup, YES)) {
        SoulLog(@"purify: global popup suppressed");
        InvokeVoidBlock(closeBlock);
        return NO;
    }
    return gOrigGlobalShowPopup ? gOrigGlobalShowPopup(self, _cmd, a, pid, pull, type, exp, report, ext, closeBlock) : NO;
}

static void (*gOrigFurionPlanetPopup)(id, SEL, id, id);
static void HookFurionPlanetPopup(id self, SEL _cmd, id model, id closeHandle) {
    if (SoulPurifyItemOn(kFxPurifyGlobalPopup, YES)) {
        SoulLog(@"purify: furion planet popup suppressed");
        InvokeVoidBlock(closeHandle);
        return;
    }
    if (gOrigFurionPlanetPopup) gOrigFurionPlanetPopup(self, _cmd, model, closeHandle);
}

static void (*gOrigFurionNewUserPopup)(id, SEL, id, id);
static void HookFurionNewUserPopup(id self, SEL _cmd, id model, id closeHandle) {
    if (SoulPurifyItemOn(kFxPurifyGlobalPopup, YES)) {
        SoulLog(@"purify: furion undertake popup suppressed");
        InvokeVoidBlock(closeHandle);
        return;
    }
    if (gOrigFurionNewUserPopup) gOrigFurionNewUserPopup(self, _cmd, model, closeHandle);
}

static void (*gOrigFurionCardGuide25)(id, SEL, id, id);
static void HookFurionCardGuide25(id self, SEL _cmd, id model, id closeHandle) {
    if (SoulPurifyItemOn(kFxPurifyGlobalPopup, YES)) {
        SoulLog(@"purify: furion card guide suppressed");
        InvokeVoidBlock(closeHandle);
        return;
    }
    if (gOrigFurionCardGuide25) gOrigFurionCardGuide25(self, _cmd, model, closeHandle);
}

static void (*gOrigFurionCardGuideSix)(id, SEL, id, id);
static void HookFurionCardGuideSix(id self, SEL _cmd, id model, id closeHandle) {
    if (SoulPurifyItemOn(kFxPurifyGlobalPopup, YES)) {
        SoulLog(@"purify: furion six card guide suppressed");
        InvokeVoidBlock(closeHandle);
        return;
    }
    if (gOrigFurionCardGuideSix) gOrigFurionCardGuideSix(self, _cmd, model, closeHandle);
}

// 4. 广场关注页语聊房插卡
static id (*gOrigFollowChatRooms)(id, SEL);
static id HookFollowChatRooms(id self, SEL _cmd) {
    if (SoulPurifyItemOn(kFxPurifyFollowRooms, YES)) return @[];
    return gOrigFollowChatRooms ? gOrigFollowChatRooms(self, _cmd) : nil;
}

// 5. 星球福袋与红点 + 星球卡片数据源过滤（原生网格自动重排）
static char kPlanetOrigStyleKey;
static BOOL gPlanetCompactReflow = NO;

static BOOL ShouldHidePlanetCardType(NSInteger cardType) {
    switch (cardType) {
        case 5:   return SoulPurifyItemOn(kFxPurifyCardParty, NO);    // 群聊派对
        case 7:   return SoulPurifyItemOn(kFxPurifyCardMask, NO);     // 萌面匹配
        case 23:  return SoulPurifyItemOn(kFxPurifyCardTavern, NO);   // 蒙面酒馆
        case 100: return SoulPurifyItemOn(kFxPurifyCardLoveBell, NO); // 奇遇铃
        case 2:   return SoulPurifyItemOn(kFxPurifyCardVoice, NO);    // 语音匹配
        case 3:   return SoulPurifyItemOn(kFxPurifyCardSoul, NO);     // 灵魂匹配
        default:  return NO;
    }
}

static BOOL AnyPlanetCardFilterEnabled(void) {
    return SoulPurifyItemOn(kFxPurifyCardParty, NO) ||
           SoulPurifyItemOn(kFxPurifyCardMask, NO) ||
           SoulPurifyItemOn(kFxPurifyCardTavern, NO) ||
           SoulPurifyItemOn(kFxPurifyCardLoveBell, NO) ||
           SoulPurifyItemOn(kFxPurifyCardVoice, NO) ||
           SoulPurifyItemOn(kFxPurifyCardSoul, NO);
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
    SEL typeSel = NSSelectorFromString(@"type");
    NSMutableArray *kept = [NSMutableArray arrayWithCapacity:orig.count];
    for (id card in orig) {
        NSInteger t = [card respondsToSelector:typeSel]
            ? ((NSInteger (*)(id, SEL))objc_msgSend)(card, typeSel) : -1;
        if (!ShouldHidePlanetCardType(t)) [kept addObject:card];
    }
    BOOL compact = (kept.count > 0 && kept.count <= 2);
    gPlanetCompactReflow = compact;
    for (id card in kept) SyncCardStyleForReflow(card, compact);
    return kept;
}

static BOOL (*gOrigPlanetShowLuckyBag)(id, SEL);
static BOOL HookPlanetShowLuckyBag(id self, SEL _cmd) {
    if (SoulPurifyItemOn(kFxPurifyLuckyBag, YES)) return NO;
    return gOrigPlanetShowLuckyBag ? gOrigPlanetShowLuckyBag(self, _cmd) : NO;
}

static BOOL (*gOrigPlanetShowRedMind)(id, SEL);
static BOOL HookPlanetShowRedMind(id self, SEL _cmd) {
    if (SoulPurifyItemOn(kFxPurifyLuckyBag, YES)) return NO;
    return gOrigPlanetShowRedMind ? gOrigPlanetShowRedMind(self, _cmd) : NO;
}

static BOOL (*gOrigPlanetHeaderHideLucky)(id, SEL);
static BOOL HookPlanetHeaderHideLucky(id self, SEL _cmd) {
    if (SoulPurifyItemOn(kFxPurifyLuckyBag, YES)) return YES;
    return gOrigPlanetHeaderHideLucky ? gOrigPlanetHeaderHideLucky(self, _cmd) : NO;
}

static BOOL (*gOrigPlanetLuckyRed)(id, SEL);
static BOOL HookPlanetLuckyRed(id self, SEL _cmd) {
    if (SoulPurifyItemOn(kFxPurifyLuckyBag, YES)) return NO;
    return gOrigPlanetLuckyRed ? gOrigPlanetLuckyRed(self, _cmd) : NO;
}

static BOOL (*gOrigPlanetShowChatRoom)(id, SEL);
static BOOL HookPlanetShowChatRoom(id self, SEL _cmd) {
    if (SoulPurifyItemOn(kFxPurifyCardParty, NO)) return NO;
    return gOrigPlanetShowChatRoom ? gOrigPlanetShowChatRoom(self, _cmd) : NO;
}

static id (*gOrigPlanetConfigCards)(id, SEL);
static id HookPlanetConfigCards(id self, SEL _cmd) {
    id cards = gOrigPlanetConfigCards ? gOrigPlanetConfigCards(self, _cmd) : nil;
    return FilterPlanetCoreCards(cards);
}

static id (*gOrigPlanetSectionCards)(id, SEL);
static id HookPlanetSectionCards(id self, SEL _cmd) {
    id cards = gOrigPlanetSectionCards ? gOrigPlanetSectionCards(self, _cmd) : nil;
    return FilterPlanetCoreCards(cards);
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
                         ^BOOL { return SoulPurifyItemOn(kFxPurifyFloatingBall, YES); })) any = YES;
    if (HookHideOnWindow("PlanetLuckyView",
                         ^BOOL { return SoulPurifyItemOn(kFxPurifyLuckyBag, YES); })) any = YES;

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
                    (IMP)HookPlanetSectionCards, (IMP *)&gOrigPlanetSectionCards);
        any = YES;
    }
    Class planetParties = objc_getClass("SoulPlanetPartiesConfig");
    if (planetParties) {
        InstallHook(planetParties, NSSelectorFromString(@"showChatRoom"),
                    (IMP)HookPlanetShowChatRoom, (IMP *)&gOrigPlanetShowChatRoom);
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
