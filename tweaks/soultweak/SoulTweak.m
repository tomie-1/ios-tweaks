//
//  SoulTweak.m  — SOUL 助手（越狱 dylib）
//  纯 Objective-C 运行时 hook，无 Substrate 依赖。
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <mach-o/dyld.h>
#include <dlfcn.h>
#include <mach/mach.h>
#include <mach/vm_map.h>
#include <libkern/OSCacheControl.h>
#import <objc/message.h>
#import "Core/Logger.h"
#import "UI/Settings.h"
#import "Features/Notifications.h"
#import "Features/MessageTime.h"
#import "Features/RecallBadge.h"
#import "UI/Tools.h"

static void SoulSyncLoveBellPatch(void);
static void SoulRefreshRecallBadges(void);
void SoulSetDef(NSString *key, BOOL on) {
    SoulSaveSwitch(key, on);
    SoulLog(@"toggle %@ -> %d", key, (int)on);
    if ([key isEqualToString:kFxGiftFree]) {
        dispatch_async(dispatch_get_main_queue(), ^{ SoulSyncLoveBellPatch(); });
    } else if ([key isEqualToString:kFxAntiRecall]) {
        dispatch_async(dispatch_get_main_queue(), ^{ SoulRefreshRecallBadges(); });
    }
}
static BOOL SoulDiceOn(void) { return SoulDef(kDiceEnabledKey); }

#pragma mark - hook 安装工具

static void SoulInstallMethodHook(Class cls, SEL sel, IMP newImp, IMP *orig) {
    if (!cls) return;
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    if (method_getImplementation(m) == newImp) return;
    if (orig) *orig = method_getImplementation(m);
    /* 若该类本身没实现（方法是从父类继承来的），必须用 class_addMethod 挂到本类；
       直接 method_setImplementation 会改到父类的实现，波及整个 App。 */
    if (!class_addMethod(cls, sel, newImp, method_getTypeEncoding(m))) {
        method_setImplementation(m, newImp);
    }
}

static BOOL SoulClassImplements(Class c, SEL sel) {
    unsigned int mc = 0; Method *ms = class_copyMethodList(c, &mc);
    BOOL found = NO;
    for (unsigned int i = 0; i < mc; i++) { if (method_getName(ms[i]) == sel) { found = YES; break; } }
    if (ms) free(ms);
    return found;
}

#pragma mark - 骰子/猜拳 hook

static void (*gOrigSendRollDice)(id, SEL, long long, id);
static void (*gOrigSendFinger)(id, SEL, long long, id);
static BOOL gPickerShowing = NO;
static BOOL gInOrig = NO;
static int gSeq = 0;

static void SoulPresentPicker(SoulGameMode mode, void (^done)(NSInteger value)) {
    if (gPickerShowing) { SoulLog(@"picker already showing, drop"); return; }
    gPickerShowing = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *top = SoulTopViewController();
        if (!top) { SoulLog(@"picker: no top vc"); gPickerShowing = NO; return; }
        SoulPickerVC *picker = [[SoulPickerVC alloc] initWithMode:mode];
        if (@available(iOS 13.0, *)) {
            picker.overrideUserInterfaceStyle = SoulAppDark() ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
        }
        picker.onDone = ^(NSInteger value) {
            gPickerShowing = NO;
            if (done) done(value);
        };
        [top presentViewController:picker animated:YES completion:nil];
        SoulLog(@"picker presented on %@", NSStringFromClass([top class]));
    });
}

static void SoulHookSendDice(id self, SEL _cmd, long long value, id to) {
    gSeq++;
    SoulLog(@"dice hook #%d value=%lld inOrig=%d showing=%d self=%@", gSeq, value, (int)gInOrig, (int)gPickerShowing, NSStringFromClass([self class]));
    if (gInOrig || !SoulDiceOn()) { gOrigSendRollDice(self, _cmd, value, to); return; }
    SoulPresentPicker(SoulGameModeDice, ^(NSInteger chosen) {
        if (chosen == NSNotFound) { SoulLog(@"dice cancelled"); return; }
        long long out = (chosen < 0) ? value : (long long)chosen;
        SoulLog(@"dice send out=%lld", out);
        gInOrig = YES;
        gOrigSendRollDice(self, _cmd, out, to);
        gInOrig = NO;
    });
}

static void SoulHookSendFinger(id self, SEL _cmd, long long value, id to) {
    gSeq++;
    SoulLog(@"finger hook #%d value=%lld inOrig=%d showing=%d self=%@", gSeq, value, (int)gInOrig, (int)gPickerShowing, NSStringFromClass([self class]));
    if (gInOrig || !SoulDiceOn()) { gOrigSendFinger(self, _cmd, value, to); return; }
    SoulPresentPicker(SoulGameModeFinger, ^(NSInteger chosen) {
        if (chosen == NSNotFound) { SoulLog(@"finger cancelled"); return; }
        long long out = (chosen < 0) ? value : (long long)chosen;
        SoulLog(@"finger send out=%lld", out);
        gInOrig = YES;
        gOrigSendFinger(self, _cmd, out, to);
        gInOrig = NO;
    });
}

#pragma mark - 阅后即焚解锁（允许截屏 / 录屏 / 后台不失效）

static void (*gOrigSnapDidTakeScreenshot)(id, SEL);
static void (*gOrigSnapScreenCaptureChanged)(id, SEL);
static void (*gOrigSnapWillResignActive)(id, SEL);
static BOOL gSnapHooksInstalled = NO;

static void SoulSnapDidTakeScreenshot(id self, SEL _cmd) {
    if (SoulDef(kFxSnapUnlock) || SoulDef(kFxSnapUnlock)) { SoulLog(@"snap didTakeScreenshot swallowed"); return; }
    if (gOrigSnapDidTakeScreenshot) gOrigSnapDidTakeScreenshot(self, _cmd);
}
static void SoulSnapScreenCaptureChanged(id self, SEL _cmd) {
    if (SoulDef(kFxSnapUnlock) || SoulDef(kFxSnapUnlock)) { SoulLog(@"snap screenCaptureStatusChanged swallowed"); return; }
    if (gOrigSnapScreenCaptureChanged) gOrigSnapScreenCaptureChanged(self, _cmd);
}
static void SoulSnapWillResignActive(id self, SEL _cmd) {
    if (SoulDef(kFxSnapUnlock) || SoulDef(kFxSnapUnlock)) { SoulLog(@"snap willResignActive swallowed"); return; }
    if (gOrigSnapWillResignActive) gOrigSnapWillResignActive(self, _cmd);
}

static void SoulInstallSnapHooks(void) {
    if (gSnapHooksInstalled) return;
    Class cls = objc_getClass("_TtC15SoulPrivateChat23SOChatSnapshotPreviewVC");
    if (!cls) cls = objc_getClass("SOChatSnapshotPreviewVC");
    if (!cls) return;
    gSnapHooksInstalled = YES;
    SoulInstallMethodHook(cls, NSSelectorFromString(@"didTakeScreenshot"),
                          (IMP)SoulSnapDidTakeScreenshot, (IMP *)&gOrigSnapDidTakeScreenshot);
    SoulInstallMethodHook(cls, NSSelectorFromString(@"screenCaptureStatusChanged"),
                          (IMP)SoulSnapScreenCaptureChanged, (IMP *)&gOrigSnapScreenCaptureChanged);
    SoulInstallMethodHook(cls, NSSelectorFromString(@"willResignActive"),
                          (IMP)SoulSnapWillResignActive, (IMP *)&gOrigSnapWillResignActive);
    SoulLog(@"snap hooks installed on %@", NSStringFromClass(cls));
}

static void SoulInstallSnapHooksRetry(int n) {
    if (gSnapHooksInstalled) return;
    if (objc_getClass("_TtC15SoulPrivateChat23SOChatSnapshotPreviewVC") ||
        objc_getClass("SOChatSnapshotPreviewVC")) {
        SoulInstallSnapHooks();
        return;
    }
    if (n <= 0) { SoulLog(@"snap class not found after retries"); return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ SoulInstallSnapHooksRetry(n - 1); });
}

#pragma mark - 保存无水印（SOSaveAlbumWithWaterMarkUtils）

static void (*gOrigSaveImgWM)(id, SEL, id, BOOL, id);
static void (*gOrigSaveImgWMai)(id, SEL, id, BOOL, id, id);
static void (*gOrigWriteWM)(id, SEL, id, BOOL, BOOL, id);
static void (*gOrigWriteWMai)(id, SEL, id, BOOL, BOOL, id, id);
static void (*gOrigSaveVidWM)(id, SEL, id, BOOL, id);
static void (*gOrigSaveVidWMtoast)(id, SEL, id, BOOL, BOOL, id);
static void (*gOrigSaveVidWMprog)(id, SEL, id, BOOL, id, BOOL, id);

static void SoulHookSaveImgWM(id s, SEL c, id u, BOOL wm, id cb) {
    if (SoulDef(kFxSaveNoWM)) { wm = NO; SoulLog(@"save image: force no watermark"); }
    if (gOrigSaveImgWM) gOrigSaveImgWM(s, c, u, wm, cb);
}
static void SoulHookSaveImgWMai(id s, SEL c, id u, BOOL wm, id ai, id cb) {
    if (SoulDef(kFxSaveNoWM)) { wm = NO; SoulLog(@"save image(ai): force no watermark"); }
    if (gOrigSaveImgWMai) gOrigSaveImgWMai(s, c, u, wm, ai, cb);
}
static void SoulHookWriteWM(id s, SEL c, id u, BOOL toast, BOOL wm, id cb) {
    if (SoulDef(kFxSaveNoWM)) { wm = NO; SoulLog(@"save write: force no watermark"); }
    if (gOrigWriteWM) gOrigWriteWM(s, c, u, toast, wm, cb);
}
static void SoulHookWriteWMai(id s, SEL c, id u, BOOL toast, BOOL wm, id ai, id cb) {
    if (SoulDef(kFxSaveNoWM)) { wm = NO; SoulLog(@"save write(ai): force no watermark"); }
    if (gOrigWriteWMai) gOrigWriteWMai(s, c, u, toast, wm, ai, cb);
}
static void SoulHookSaveVidWM(id s, SEL c, id v, BOOL wm, id cb) {
    if (SoulDef(kFxSaveNoWM)) { wm = NO; SoulLog(@"save video: force no watermark"); }
    if (gOrigSaveVidWM) gOrigSaveVidWM(s, c, v, wm, cb);
}
static void SoulHookSaveVidWMtoast(id s, SEL c, id v, BOOL wm, BOOL toast, id cb) {
    if (SoulDef(kFxSaveNoWM)) { wm = NO; SoulLog(@"save video(toast): force no watermark"); }
    if (gOrigSaveVidWMtoast) gOrigSaveVidWMtoast(s, c, v, wm, toast, cb);
}
static void SoulHookSaveVidWMprog(id s, SEL c, id v, BOOL wm, id prog, BOOL toast, id cb) {
    if (SoulDef(kFxSaveNoWM)) { wm = NO; SoulLog(@"save video(prog): force no watermark"); }
    if (gOrigSaveVidWMprog) gOrigSaveVidWMprog(s, c, v, wm, prog, toast, cb);
}

static void SoulInstallWatermarkHooks(void) {
    Class cls = objc_getClass("SOSaveAlbumWithWaterMarkUtils");
    if (!cls) { SoulLog(@"watermark class not found"); return; }
    SoulInstallMethodHook(cls, NSSelectorFromString(@"saveImageToAlbumWithUrl:needWartermark:completion:"),
                          (IMP)SoulHookSaveImgWM, (IMP *)&gOrigSaveImgWM);
    SoulInstallMethodHook(cls, NSSelectorFromString(@"saveImageToAlbumWithUrl:needWartermark:aiDataModel:completion:"),
                          (IMP)SoulHookSaveImgWMai, (IMP *)&gOrigSaveImgWMai);
    SoulInstallMethodHook(cls, NSSelectorFromString(@"writeToAlbumWithUrl:handleResultToast:needWartermark:completion:"),
                          (IMP)SoulHookWriteWM, (IMP *)&gOrigWriteWM);
    SoulInstallMethodHook(cls, NSSelectorFromString(@"writeToAlbumWithUrl:handleResultToast:needWartermark:aiDataModel:completion:"),
                          (IMP)SoulHookWriteWMai, (IMP *)&gOrigWriteWMai);
    SoulInstallMethodHook(cls, NSSelectorFromString(@"saveVideoToAlbum:watermark:completion:"),
                          (IMP)SoulHookSaveVidWM, (IMP *)&gOrigSaveVidWM);
    SoulInstallMethodHook(cls, NSSelectorFromString(@"saveVideoToAlbum:watermark:toast:completion:"),
                          (IMP)SoulHookSaveVidWMtoast, (IMP *)&gOrigSaveVidWMtoast);
    SoulInstallMethodHook(cls, NSSelectorFromString(@"saveVideoToAlbum:watermark:progress:toast:completion:"),
                          (IMP)SoulHookSaveVidWMprog, (IMP *)&gOrigSaveVidWMprog);
    SoulLog(@"watermark hooks installed");
}

#pragma mark - 视频水印（SOWatermarkOperation）

static void (*gOrigWmSetShouldUse)(id, SEL, BOOL);
static void (*gOrigWmSetAddDefault)(id, SEL, BOOL);
static void (*gOrigWmStart)(id, SEL);

static void SoulHookWmSetShouldUse(id s, SEL c, BOOL v) {
    if (SoulDef(kFxSaveNoWM)) { v = NO; }
    if (gOrigWmSetShouldUse) gOrigWmSetShouldUse(s, c, v);
}
static void SoulHookWmSetAddDefault(id s, SEL c, BOOL v) {
    if (SoulDef(kFxSaveNoWM)) { v = NO; }
    if (gOrigWmSetAddDefault) gOrigWmSetAddDefault(s, c, v);
}
static void SoulHookWmStart(id s, SEL c) {
    SoulLog(@"SOWatermarkOperation start nowm=%d", (int)SoulDef(kFxSaveNoWM));
    if (SoulDef(kFxSaveNoWM)) {
        SEL a = NSSelectorFromString(@"setShouldUseWatermark:");
        SEL b = NSSelectorFromString(@"setAddDefaultWatermark:");
        if ([s respondsToSelector:a]) ((void (*)(id, SEL, BOOL))objc_msgSend)(s, a, NO);
        if ([s respondsToSelector:b]) ((void (*)(id, SEL, BOOL))objc_msgSend)(s, b, NO);
    }
    if (gOrigWmStart) gOrigWmStart(s, c);
}
static void SoulInstallVideoWatermarkHooks(void) {
    Class cls = objc_getClass("SOWatermarkOperation");
    if (!cls) { SoulLog(@"SOWatermarkOperation not found"); return; }
    SoulInstallMethodHook(cls, NSSelectorFromString(@"setShouldUseWatermark:"),
                          (IMP)SoulHookWmSetShouldUse, (IMP *)&gOrigWmSetShouldUse);
    SoulInstallMethodHook(cls, NSSelectorFromString(@"setAddDefaultWatermark:"),
                          (IMP)SoulHookWmSetAddDefault, (IMP *)&gOrigWmSetAddDefault);
    SoulInstallMethodHook(cls, NSSelectorFromString(@"start"),
                          (IMP)SoulHookWmStart, (IMP *)&gOrigWmStart);
    SoulLog(@"video watermark hooks installed");
}

#pragma mark - 关闭匹配背景音乐（SOMatchMusicManager）

static void (*gOrigBgmA)(id, SEL, id, BOOL, BOOL);
static void (*gOrigBgmB)(id, SEL, id, BOOL, BOOL, BOOL);
static void (*gOrigBgmOpen)(id, SEL);

static void SoulHookBgmA(id s, SEL c, id url, BOOL loop, BOOL skip) {
    if (SoulDef(kFxMuteMatchBgm)) { SoulLog(@"match bgm blocked A"); return; }
    if (gOrigBgmA) gOrigBgmA(s, c, url, loop, skip);
}
static void SoulHookBgmB(id s, SEL c, id url, BOOL busy, BOOL loop, BOOL skip) {
    if (SoulDef(kFxMuteMatchBgm)) { SoulLog(@"match bgm blocked B"); return; }
    if (gOrigBgmB) gOrigBgmB(s, c, url, busy, loop, skip);
}
static void SoulHookBgmOpen(id s, SEL c) {
    if (SoulDef(kFxMuteMatchBgm)) { SoulLog(@"match bgm blocked openMusic"); return; }
    if (gOrigBgmOpen) gOrigBgmOpen(s, c);
}

static void SoulInstallBgmHooks(void) {
    Class cls = objc_getClass("SOMatchMusicManager");
    if (!cls) { SoulLog(@"match music class not found"); return; }
    SoulInstallMethodHook(cls, NSSelectorFromString(@"playWithMusicURL:loop:skipCheckMute:"),
                          (IMP)SoulHookBgmA, (IMP *)&gOrigBgmA);
    SoulInstallMethodHook(cls, NSSelectorFromString(@"playWithMusicURL:checkMediaIsBusying:loop:skipCheckMute:"),
                          (IMP)SoulHookBgmB, (IMP *)&gOrigBgmB);
    SoulInstallMethodHook(cls, NSSelectorFromString(@"openMusic"),
                          (IMP)SoulHookBgmOpen, (IMP *)&gOrigBgmOpen);
    SoulLog(@"match bgm hooks installed");
}

#pragma mark - 出站请求日志（用于定位 输入状态 / 主页访问 / 权益限制 等接口）

static BOOL SoulShouldBlockRequest(NSURLRequest *req) {
    if (!SoulDef(kFxSnapUnlock)) return NO;
    NSString *u = req.URL.absoluteString ?: @"";
    if ([u containsString:@"/snapchat/read"]) return YES;
    return NO;
}

static id (*gOrigDataTaskHandler)(id, SEL, NSURLRequest *, id);
static id SoulHookDataTaskHandler(id self, SEL _cmd, NSURLRequest *req, id handler) {
    SoulLog(@"NET dataTaskWithRequest:completionHandler:");
    id task = gOrigDataTaskHandler(self, _cmd, req, handler);
    if (SoulShouldBlockRequest(req)) {
        SoulLog(@"snap read blocked (multi-view)");
        [task cancel];
    }
    return task;
}

static id (*gOrigDataTask)(id, SEL, NSURLRequest *);
static id SoulHookDataTask(id self, SEL _cmd, NSURLRequest *req) {
    SoulLog(@"NET dataTaskWithRequest:");
    id task = gOrigDataTask(self, _cmd, req);
    if (SoulShouldBlockRequest(req)) {
        SoulLog(@"snap read blocked (multi-view)");
        [task cancel];
    }
    return task;
}



static void SoulInstallNetHooks(void) {
    Class cls = objc_getClass("NSURLSession");
    if (!cls) return;
    SoulInstallMethodHook(cls, NSSelectorFromString(@"dataTaskWithRequest:completionHandler:"),
                          (IMP)SoulHookDataTaskHandler, (IMP *)&gOrigDataTaskHandler);
    SoulInstallMethodHook(cls, NSSelectorFromString(@"dataTaskWithRequest:"),
                          (IMP)SoulHookDataTask, (IMP *)&gOrigDataTask);
    SoulLog(@"net hooks installed");
}

#pragma mark - 阅后即焚 / 隐私保护 探针

static void (*gOrigSnapViewDidLoad)(id, SEL);
static id (*gOrigSnapInitSnapInfo)(id, SEL, id);
static void (*gOrigSnapViewWillDisappear)(id, SEL, BOOL);
static void (*gSuperSnapViewWillDisappear)(id, SEL, BOOL);

static UIImage *SoulFindBiggestImage(UIView *v, CGFloat *bestArea) {
    UIImage *best = nil;
    if ([v isKindOfClass:[UIImageView class]]) {
        UIImage *im = ((UIImageView *)v).image;
        if (im) {
            CGFloat a = v.bounds.size.width * v.bounds.size.height;
            if (a > *bestArea) { *bestArea = a; best = im; }
        }
    }
    for (UIView *sub in v.subviews) {
        UIImage *im = SoulFindBiggestImage(sub, bestArea);
        if (im) best = im;
    }
    return best;
}

static void SoulSnapShowNativeSheet(UIViewController *vc);
static void SoulSnapClosePreview(void);
static void SoulSnapFixHintLabel(UIView *v);

@interface SoulSnapSaveHelper : NSObject
- (void)handleLongPress:(UILongPressGestureRecognizer *)g;
@end
@implementation SoulSnapSaveHelper
- (void)handleLongPress:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    UIViewController *vc = (UIViewController *)g.view.nextResponder;
    if (![vc isKindOfClass:[UIViewController class]]) vc = SoulTopViewController();
    SoulSnapShowNativeSheet(vc);
}
- (void)handleSingleTap:(UITapGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateEnded) return;
    SoulSnapClosePreview();
}
@end

static SoulSnapSaveHelper *SoulSnapHelper(void) {
    static SoulSnapSaveHelper *h = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ h = [SoulSnapSaveHelper new]; });
    return h;
}

static void SoulSnapSaveImageToAlbum(UIImage *img) {
    if (!img) return;
    UIImageWriteToSavedPhotosAlbum(img, nil, nil, NULL);
    SoulLog(@"snap: saved image to album size=%@", NSStringFromCGSize(img.size));
}

static void SoulSnapShowNativeSheet(UIViewController *vc) {
    if (!vc) vc = SoulTopViewController();
    CGFloat area = 0;
    UIImage *img = SoulFindBiggestImage(vc.view, &area);
    if (!img) { SoulLog(@"snap sheet: no image found"); return; }
    Class itemCls = objc_getClass("SOActionSheetItem");
    Class sheetCls = objc_getClass("SOActionSheet");
    if (!itemCls || !sheetCls) { SoulSnapSaveImageToAlbum(img); return; }
    NSMutableArray *items = [NSMutableArray array];
    id item = ((id (*)(id, SEL, id, id))objc_msgSend)([itemCls alloc], NSSelectorFromString(@"initWithTitle:icon:"), @"保存图片", nil);
    if (item) [items addObject:item];
    id sheet = ((id (*)(id, SEL, id, id, id))objc_msgSend)([sheetCls alloc], NSSelectorFromString(@"initWithTitle:cancelTitle:items:"), @"", @"取消", items);
    if (!sheet) { SoulSnapSaveImageToAlbum(img); return; }
    void (^done)(NSInteger, id) = ^(NSInteger idx, id it) {
        if (idx == 0) SoulSnapSaveImageToAlbum(img);
    };
    SEL showSel = NSSelectorFromString(@"showWithCompletion:");
    if ([sheet respondsToSelector:showSel]) {
        ((void (*)(id, SEL, id))objc_msgSend)(sheet, showSel, done);
        SoulLog(@"snap: native photo sheet shown");
    } else {
        SoulSnapSaveImageToAlbum(img);
    }
}

static void SoulSnapClosePreview(void) {
    UIViewController *vc = SoulTopViewController();
    SoulLog(@"snap: close %@", NSStringFromClass([vc class]));
    if (vc.navigationController && vc.navigationController.viewControllers.count > 1) {
        [vc.navigationController popViewControllerAnimated:YES];
    } else {
        [vc dismissViewControllerAnimated:YES completion:nil];
    }
}

static void SoulSnapFixHintLabel(UIView *v) {
    if ([v isKindOfClass:[UILabel class]]) {
        UILabel *l = (UILabel *)v;
        if ([l.text containsString:@"秒后销毁"] || [l.text containsString:@"点击屏幕可查看"]) {
            l.text = @"点按关闭 · 长按保存";
            SoulLog(@"snap: hint label rewritten");
        }
    }
    for (UIView *s in v.subviews) SoulSnapFixHintLabel(s);
}

static void SoulSnapViewDidLoad(id self, SEL _cmd) {
    if (gOrigSnapViewDidLoad) gOrigSnapViewDidLoad(self, _cmd);
    SoulLog(@"SNAP viewDidLoad %@", NSStringFromClass([self class]));
    if (SoulDef(kFxSnapUnlock) || SoulDef(kFxSnapUnlock)) {
        UIViewController *vc = (UIViewController *)self;
        UILongPressGestureRecognizer *lpGr = nil;
        UITapGestureRecognizer *tapGr = nil;
        for (UIGestureRecognizer *gr in vc.view.gestureRecognizers) {
            if ([gr isKindOfClass:[UILongPressGestureRecognizer class]]) lpGr = (UILongPressGestureRecognizer *)gr;
            if ([gr isKindOfClass:[UITapGestureRecognizer class]] && ((UITapGestureRecognizer *)gr).numberOfTapsRequired == 1) tapGr = (UITapGestureRecognizer *)gr;
        }
        if (!lpGr) {
            lpGr = [[UILongPressGestureRecognizer alloc]
                    initWithTarget:SoulSnapHelper()
                    action:@selector(handleLongPress:)];
            lpGr.minimumPressDuration = 0.4;
            [vc.view addGestureRecognizer:lpGr];
            SoulLog(@"snap: long-press native-menu installed");
        }
        if (!tapGr) {
            tapGr = [[UITapGestureRecognizer alloc]
                     initWithTarget:SoulSnapHelper()
                     action:@selector(handleSingleTap:)];
            tapGr.numberOfTapsRequired = 1;
            [vc.view addGestureRecognizer:tapGr];
            SoulLog(@"snap: single-tap-close installed");
        }
        if (lpGr && tapGr) [tapGr requireGestureRecognizerToFail:lpGr];
        for (double d = 0.5; d <= 2.0; d += 0.5) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(d * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                SoulSnapFixHintLabel(vc.view);
            });
        }
    }
}
static id SoulSnapInitSnapInfo(id self, SEL _cmd, id info) {
    id r = gOrigSnapInitSnapInfo ? gOrigSnapInitSnapInfo(self, _cmd, info) : self;
    SoulLog(@"SNAP initWithSnapInfo");
    return r;
}
static void SoulSnapViewWillDisappear(id self, SEL _cmd, BOOL animated) {
    SoulLog(@"SNAP viewWillDisappear %@", NSStringFromClass([self class]));
    /* 原实现 = [super viewWillDisappear:] + 本地焚毁(sub_1060346cc)。
       开启「多次查看」时只调 super，跳过本地焚毁，图片留在本地可反复打开。 */
    if (SoulDef(kFxSnapUnlock) && [self isKindOfClass:[UIViewController class]]) {
        if (gSuperSnapViewWillDisappear) gSuperSnapViewWillDisappear(self, _cmd, animated);
        SoulLog(@"snap: skip local burn on close");
        return;
    }
    if (gOrigSnapViewWillDisappear) gOrigSnapViewWillDisappear(self, _cmd, animated);
}
static void SoulInstallSnapProbes(void) {
    Class cls = objc_getClass("_TtC15SoulPrivateChat23SOChatSnapshotPreviewVC");
    if (!cls) cls = objc_getClass("SOChatSnapshotPreviewVC");
    if (!cls) { SoulLog(@"snap probe: class not found"); return; }
    SoulInstallMethodHook(cls, NSSelectorFromString(@"viewDidLoad"),
                          (IMP)SoulSnapViewDidLoad, (IMP *)&gOrigSnapViewDidLoad);
    if (class_getInstanceMethod(cls, NSSelectorFromString(@"initWithSnapInfo:"))) {
        SoulInstallMethodHook(cls, NSSelectorFromString(@"initWithSnapInfo:"),
                              (IMP)SoulSnapInitSnapInfo, (IMP *)&gOrigSnapInitSnapInfo);
    }
    Class supCls = class_getSuperclass(cls);
    if (supCls) {
        gSuperSnapViewWillDisappear = (void (*)(id, SEL, BOOL))
            class_getMethodImplementation(supCls, NSSelectorFromString(@"viewWillDisappear:"));
    }
    SoulInstallMethodHook(cls, NSSelectorFromString(@"viewWillDisappear:"),
                          (IMP)SoulSnapViewWillDisappear, (IMP *)&gOrigSnapViewWillDisappear);
    SoulLog(@"snap probes installed");
}

#pragma mark - 阅后即焚：多次查看（禁本地焚毁）

static void (*gOrigSnapScheduleBurn)(id, SEL, id, double, id);
static BOOL (*gOrigSnapShouldBurn)(id, SEL, long);

static void SoulHookSnapScheduleBurn(id s, SEL c, id msgId, double delay, id block) {
    if (SoulDef(kFxSnapUnlock)) {
        SoulLog(@"snap burn canceled (multiview)");
        return;
    }
    if (gOrigSnapScheduleBurn) gOrigSnapScheduleBurn(s, c, msgId, delay, block);
}
static BOOL SoulHookSnapShouldBurn(id s, SEL c, long scene) {
    if (SoulDef(kFxSnapUnlock)) { return NO; }
    return gOrigSnapShouldBurn ? gOrigSnapShouldBurn(s, c, scene) : NO;
}

static void (*gOrigSnapRecallSched)(id, SEL, id, double, id, id);
static void SoulHookSnapRecallSched(id s, SEL c, id msgId, double delay, id reason, id completion) {
    if (SoulDef(kFxSnapUnlock)) {
        SoulLog(@"snap recall schedule canceled (multiview)");
        return;
    }
    if (gOrigSnapRecallSched) gOrigSnapRecallSched(s, c, msgId, delay, reason, completion);
}
static void (*gOrigSnapRecallSend)(id, SEL, id, id);
static void SoulHookSnapRecallSend(id s, SEL c, id msgId, id uid) {
    if (SoulDef(kFxSnapUnlock)) {
        SoulLog(@"snap recall IM blocked (multiview)");
        return;
    }
    if (gOrigSnapRecallSend) gOrigSnapRecallSend(s, c, msgId, uid);
}

static void SoulInstallSnapMultiHooks(void) {
    Class t = objc_getClass("SOSnapMsgBurnTimer");
    if (t) {
        SoulInstallMethodHook(t, NSSelectorFromString(@"scheduleBurnForMsgId:delay:burnBlock:"),
                              (IMP)SoulHookSnapScheduleBurn, (IMP *)&gOrigSnapScheduleBurn);
        SoulLog(@"snap burn timer hooked");
    } else {
        SoulLog(@"SOSnapMsgBurnTimer not found");
    }
    Class m = objc_getClass("SOSnapMsgStateModel");
    if (m) {
        SoulInstallMethodHook(m, NSSelectorFromString(@"shouldBeBurnedForScene:"),
                              (IMP)SoulHookSnapShouldBurn, (IMP *)&gOrigSnapShouldBurn);
        SoulLog(@"snap state model hooked");
    } else {
        SoulLog(@"SOSnapMsgStateModel not found");
    }
    Class rs = objc_getClass("SOPCSnapBurnRecallScheduler");
    if (rs) {
        SoulInstallMethodHook(rs, NSSelectorFromString(@"scheduleWithMsgId:delay:reason:completion:"),
                              (IMP)SoulHookSnapRecallSched, (IMP *)&gOrigSnapRecallSched);
        SoulLog(@"snap recall scheduler hooked");
    } else {
        SoulLog(@"SOPCSnapBurnRecallScheduler not found");
    }
    Class ps = objc_getClass("SOPCMessageSender");
    if (ps) {
        SoulInstallMethodHook(ps, NSSelectorFromString(@"sendSnapBurnRecallIMMessageWithMsgId:to:"),
                              (IMP)SoulHookSnapRecallSend, (IMP *)&gOrigSnapRecallSend);
        SoulLog(@"snap recall sender hooked");
    }
}

#pragma mark - Web 容器（定位设置页）

static NSString *SoulWebURL(id vc) {
    SEL sels[] = { NSSelectorFromString(@"webViewPageUrl"), NSSelectorFromString(@"getUrl") };
    for (int i = 0; i < 2; i++) {
        if (![vc respondsToSelector:sels[i]]) continue;
        id v = ((id (*)(id, SEL))objc_msgSend)(vc, sels[i]);
        if ([v isKindOfClass:[NSURL class]]) return ((NSURL *)v).absoluteString;
        if ([v isKindOfClass:[NSString class]]) return (NSString *)v;
    }
    return nil;
}

static void (*gOrigWebDidAppear)(id, SEL, BOOL);

static void (*gOrigTabBarDidAppear)(id, SEL, BOOL);

static void SoulHookTabBarDidAppear(id self, SEL _cmd, BOOL animated) {
    if (gOrigTabBarDidAppear) gOrigTabBarDidAppear(self, _cmd, animated);
    if ([self isKindOfClass:UITabBarController.class]) {
        SoulInstallTabLongPress((UITabBarController *)self);
    }
}

static BOOL SoulInstallTabBarEntryHooks(void) {
    UIViewController *root = SoulKeyWindow().rootViewController;
    if ([root isKindOfClass:UITabBarController.class]) {
        SoulInstallTabLongPress((UITabBarController *)root);
    } else if ([root isKindOfClass:UINavigationController.class]) {
        for (UIViewController *vc in ((UINavigationController *)root).viewControllers) {
            if ([vc isKindOfClass:UITabBarController.class]) {
                SoulInstallTabLongPress((UITabBarController *)vc);
            }
        }
    }
    if (gOrigTabBarDidAppear) return YES;
    Class cls = objc_getClass("NewTabBarController");
    if (!cls) return NO;
    SEL sel = @selector(viewDidAppear:);
    Method method = class_getInstanceMethod(cls, sel);
    if (!method || method_getNumberOfArguments(method) != 3 || method_getTypeEncoding(method)[0] != 'v') return NO;
    SoulInstallMethodHook(cls, sel, (IMP)SoulHookTabBarDidAppear, (IMP *)&gOrigTabBarDidAppear);
    return gOrigTabBarDidAppear != NULL;
}

static void SoulHookWebDidAppear(id self, SEL _cmd, BOOL animated) {
    gOrigWebDidAppear(self, _cmd, animated);
    NSString *url = SoulWebURL(self);
    SoulLog(@"web appear");
    NSString *path = url.lowercaseString;
    if (path.length && ([path containsString:@"/setting"] || [path containsString:@"setting/#"])) {
        SoulInstallEntry((UIViewController *)self);
    } else {
        SoulRemoveEntry((UIViewController *)self);
    }

}

#pragma mark - 安装

#pragma mark - Share-home-page limit (privacy protection) hooks

static BOOL (*gOrigCfgEnableShare)(id, SEL);
static void (*gOrigCfgSetEnableShare)(id, SEL, BOOL);
static BOOL (*gOrigCfgUnableOutside)(id, SEL);
static void (*gOrigCfgSetUnableOutside)(id, SEL, BOOL);
static BOOL (*gOrigPostUnableOutside)(id, SEL);
static void (*gOrigPostSetUnableOutside)(id, SEL, BOOL);
static BOOL (*gOrigViewCanShare)(id, SEL);
static void (*gOrigViewSetCanShare)(id, SEL, BOOL);

static BOOL SoulHookCfgEnableShare(id self, SEL _cmd) {
    if (SoulDef(kFxShareHome)) return YES;
    return gOrigCfgEnableShare ? gOrigCfgEnableShare(self, _cmd) : YES;
}
static void SoulHookCfgSetEnableShare(id self, SEL _cmd, BOOL v) {
    if (SoulDef(kFxShareHome)) v = YES;
    if (gOrigCfgSetEnableShare) gOrigCfgSetEnableShare(self, _cmd, v);
}
static BOOL SoulHookCfgUnableOutside(id self, SEL _cmd) {
    if (SoulDef(kFxShareHome)) return NO;
    return gOrigCfgUnableOutside ? gOrigCfgUnableOutside(self, _cmd) : NO;
}
static void SoulHookCfgSetUnableOutside(id self, SEL _cmd, BOOL v) {
    if (SoulDef(kFxShareHome)) v = NO;
    if (gOrigCfgSetUnableOutside) gOrigCfgSetUnableOutside(self, _cmd, v);
}
static BOOL SoulHookPostUnableOutside(id self, SEL _cmd) {
    if (SoulDef(kFxShareHome)) return NO;
    return gOrigPostUnableOutside ? gOrigPostUnableOutside(self, _cmd) : NO;
}
static void SoulHookPostSetUnableOutside(id self, SEL _cmd, BOOL v) {
    if (SoulDef(kFxShareHome)) v = NO;
    if (gOrigPostSetUnableOutside) gOrigPostSetUnableOutside(self, _cmd, v);
}
static BOOL SoulHookViewCanShare(id self, SEL _cmd) {
    if (SoulDef(kFxShareHome)) return YES;
    return gOrigViewCanShare ? gOrigViewCanShare(self, _cmd) : YES;
}
static void SoulHookViewSetCanShare(id self, SEL _cmd, BOOL v) {
    if (SoulDef(kFxShareHome)) v = YES;
    if (gOrigViewSetCanShare) gOrigViewSetCanShare(self, _cmd, v);
}

static void SoulInstallShareHooks(void) {
    Class cfg = objc_getClass("SOCommonShareAndToolConfig");
    if (cfg) {
        SoulInstallMethodHook(cfg, NSSelectorFromString(@"enableShare"), (IMP)SoulHookCfgEnableShare, (IMP *)&gOrigCfgEnableShare);
        SoulInstallMethodHook(cfg, NSSelectorFromString(@"setEnableShare:"), (IMP)SoulHookCfgSetEnableShare, (IMP *)&gOrigCfgSetEnableShare);
        SoulInstallMethodHook(cfg, NSSelectorFromString(@"isUnableOutsideShare"), (IMP)SoulHookCfgUnableOutside, (IMP *)&gOrigCfgUnableOutside);
        SoulInstallMethodHook(cfg, NSSelectorFromString(@"setIsUnableOutsideShare:"), (IMP)SoulHookCfgSetUnableOutside, (IMP *)&gOrigCfgSetUnableOutside);
        SoulLog(@"share config hooked");
    }
    Class view = objc_getClass("SOCommonShareAndToolView");
    if (view) {
        SoulInstallMethodHook(view, NSSelectorFromString(@"canShare"), (IMP)SoulHookViewCanShare, (IMP *)&gOrigViewCanShare);
        SoulInstallMethodHook(view, NSSelectorFromString(@"setCanShare:"), (IMP)SoulHookViewSetCanShare, (IMP *)&gOrigViewSetCanShare);
        SoulLog(@"share view hooked");
    }
    Class post = objc_getClass("SOPostToolModel");
    if (post) {
        SoulInstallMethodHook(post, NSSelectorFromString(@"isUnableOutsideShare"), (IMP)SoulHookPostUnableOutside, (IMP *)&gOrigPostUnableOutside);
        SoulInstallMethodHook(post, NSSelectorFromString(@"setIsUnableOutsideShare:"), (IMP)SoulHookPostSetUnableOutside, (IMP *)&gOrigPostSetUnableOutside);
        SoulLog(@"post tool model hooked");
    }
}

#pragma mark - Anti recall hooks

static void (*gOrigDMUpdateRecall)(id, SEL, id);
static void (*gOrigDBUpdateRecall)(id, SEL, id);

static void SoulHookDMUpdateRecall(id self, SEL _cmd, id msgs) {
    if (SoulDef(kFxAntiRecall)) {
        SoulLog(@"anti-recall: SOIMDataManager blocked count=%lu", (unsigned long)[msgs count]);
        return;
    }
    if (gOrigDMUpdateRecall) gOrigDMUpdateRecall(self, _cmd, msgs);
}

static void SoulHookDBUpdateRecall(id self, SEL _cmd, id msgs) {
    if (SoulDef(kFxAntiRecall)) {
        SoulLog(@"anti-recall: SOIMDBManager blocked count=%lu", (unsigned long)[msgs count]);
        return;
    }
    if (gOrigDBUpdateRecall) gOrigDBUpdateRecall(self, _cmd, msgs);
}

static void (*gOrigPCUpdateInChatRecall)(id, SEL, id, id);
static void (*gOrigGCRecallMsg)(id, SEL, id);
static BOOL gAntiRecallPC = NO, gAntiRecallGC = NO, gAntiRecallBadge = NO;

/* 私聊：撤回消息到达后，把聊天内模型改成「已撤回」提示的地方。
   拦掉它就等于不把原消息替换成撤回提示。 */
/* ===== 防撤回「已拦截」角标 ===== */

static NSMutableSet<NSString *> *gRecallBlockedIds = nil;
static NSLock *gRecallBlockedLock = nil;

static void SoulRecallStore(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gRecallBlockedIds = [NSMutableSet set];
        NSDictionary *rd = [NSDictionary dictionaryWithContentsOfFile:SoulFXPath(@"recall.plist")];
        id saved = rd[kRecallBlockedKey] ?: rd[kLegacyRecallBlockedKey];
        if ([saved isKindOfClass:[NSArray class]]) {
            for (id x in (NSArray *)saved)
                if ([x isKindOfClass:[NSString class]] && [(NSString *)x length])
                    [gRecallBlockedIds addObject:x];
        }
        gRecallBlockedLock = [NSLock new];
    });
}

/* 拦截记录落盘：重启后角标仍在（消息本体因拦了 DB 更新而保留） */
static void SoulRecallPersist(void) {
    if (!gRecallBlockedIds) return;
    [@{kRecallBlockedKey: [gRecallBlockedIds allObjects]} writeToFile:SoulFXPath(@"recall.plist") atomically:YES];
}

static NSString *SoulMsgIdOf(id obj) {
    if (!obj) return nil;
    if ([obj isKindOfClass:[NSString class]] || [obj isKindOfClass:[NSNumber class]])
        return [obj description];
    SEL sels[4] = { NSSelectorFromString(@"msgId"), NSSelectorFromString(@"messageId"),
                    NSSelectorFromString(@"msgID"), NSSelectorFromString(@"msgid") };
    for (int i = 0; i < 4; i++) {
        if (![obj respondsToSelector:sels[i]]) continue;
        id v = ((id (*)(id, SEL))objc_msgSend)(obj, sels[i]);
        if (v && v != [NSNull null]) return [v description];
    }
    return nil;
}

/* layout / cell / model 上层层取 message，再取 msgId */
static NSString *SoulRecallMsgId(id obj) {
    if (!obj) return nil;
    NSString *mid = SoulMsgIdOf(obj);
    if (mid.length) return mid;
    SEL sels[8] = { NSSelectorFromString(@"message"), NSSelectorFromString(@"layout"),
                    NSSelectorFromString(@"msgLayout"), NSSelectorFromString(@"messageLayout"),
                    NSSelectorFromString(@"model"), NSSelectorFromString(@"messageModel"),
                    NSSelectorFromString(@"msgModel"), NSSelectorFromString(@"msg") };
    for (int i = 0; i < 8; i++) {
        if (![obj respondsToSelector:sels[i]]) continue;
        id v = ((id (*)(id, SEL))objc_msgSend)(obj, sels[i]);
        mid = SoulMsgIdOf(v);
        if (mid.length) return mid;
        if (v && [v respondsToSelector:NSSelectorFromString(@"message")]) {
            id m = ((id (*)(id, SEL))objc_msgSend)(v, NSSelectorFromString(@"message"));
            mid = SoulMsgIdOf(m);
            if (mid.length) return mid;
        }
    }
    return nil;
}

static void SoulRecallMarkBlocked(id obj) {
    SoulRecallStore();
    NSString *mid = SoulRecallMsgId(obj);
    if (!mid.length) return;
    [gRecallBlockedLock lock];
    if (gRecallBlockedIds.count > 400) [gRecallBlockedIds removeAllObjects];
    [gRecallBlockedIds addObject:mid];
    SoulRecallPersist();
    [gRecallBlockedLock unlock];
    SoulLog(@"anti-recall: mark blocked");
}

static BOOL SoulRecallIsBlockedId(NSString *mid) {
    if (!mid.length) return NO;
    SoulRecallStore();
    [gRecallBlockedLock lock];
    BOOL r = [gRecallBlockedIds containsObject:mid];
    [gRecallBlockedLock unlock];
    return r;
}

static BOOL SoulRecallIsBlocked(id obj) {
    return SoulRecallIsBlockedId(SoulRecallMsgId(obj));
}

static BOOL SoulRecallIsBlockedForCell(UIView *cell, id layout) {
    NSString *mid = layout ? SoulRecallMsgId(layout) : nil;
    if (!mid.length && cell) mid = SoulRecallMsgId(cell);
    if (!mid.length && cell) mid = SoulBoundRecallMsgId(cell);
    return SoulRecallIsBlockedId(mid);
}

/* 从 cell 上取布局对象（用于防撤回角标识别消息 ID） */
static id SoulCellLayout(UIView *cell) {
    SEL sels[3] = { NSSelectorFromString(@"msgLayout"), NSSelectorFromString(@"layout"),
                    NSSelectorFromString(@"messageLayout") };
    for (int i = 0; i < 3; i++) {
        if (![cell respondsToSelector:sels[i]]) continue;
        id v = ((id (*)(id, SEL))objc_msgSend)(cell, sels[i]);
        if (v) return v;
    }
    return nil;
}

/* 找 cell 里的气泡视图（SOChatBubbleView），作为旧版回退锚点 */
static UIView *SoulBubbleView(UIView *cell) {
    UIView *cv = cell;
    if ([cell isKindOfClass:[UITableViewCell class]]) cv = ((UITableViewCell *)cell).contentView;
    else if ([cell isKindOfClass:[UICollectionViewCell class]]) cv = ((UICollectionViewCell *)cell).contentView;
    UIView *best = nil;
    for (UIView *sv in cv.subviews) {
        NSString *cn = NSStringFromClass([sv class]);
        if (sv.hidden || sv.alpha < 0.01 || [cn rangeOfString:@"Bubble"].location == NSNotFound) continue;
        if (sv.bounds.size.width <= 1.0 || sv.bounds.size.height <= 1.0) continue;
        if (!best || sv.bounds.size.width > best.bounds.size.width) best = sv;
    }
    return best;
}

static BOOL SoulSkipGroup(NSString *g);

// Private-chat cells share this base layout method. Render anti-recall badge first
// so the timestamp always avoids the exact badge frame without overlap.
static void (*originalTimeLayout)(id, SEL);
static void (*originalTimeReuse)(id, SEL);

static void LayoutWithTime(id cell, SEL cmd) {
    originalTimeLayout(cell, cmd);
    UIView *bubble = SoulBubbleView(cell);
    if (!SoulSkipGroup(@"recall")) {
        BOOL blocked = SoulDef(kFxAntiRecall) && SoulRecallIsBlockedForCell(cell, nil);
        SoulRenderRecallBadge(cell, bubble, blocked);
    }
    if (!SoulDef(kFxMessageTime) || SoulSkipGroup(@"time")) {
        SoulRemoveTime(cell);
        return;
    }
    SoulRenderTime(cell, bubble, SoulRecallBadgeView(cell));
}

static void ReuseWithTime(id cell, SEL cmd) {
    SoulRemoveTime(cell);
    SoulBindProfileTime(cell, nil);
    SoulRemoveRecallBadge(cell);
    SoulBindRecallMsgId(cell, nil);
    originalTimeReuse(cell, cmd);
}

// Profile cards update their constraints after the cell model has been bound.
// Ask for a fresh layout after that pass without retaining a recycled row.
static void (*originalProfileUpdate)(id, SEL, id);
static void (*originalProcessLayouts)(id, SEL, id, id);
static void (*originalTimeBarConfig)(id, SEL, id);
static double (*originalMsgCellHeight)(id, SEL);

static void ProcessTimeBarLayouts(id self, SEL cmd, id dc, id layouts) {
    originalProcessLayouts(self, cmd, dc, layouts);
    if (!SoulSkipGroup(@"time")) SoulRecordTimeBarTimestamps(layouts);
}

static void ConfigTimeBarCell(UIView *cell, SEL cmd, id model) {
    originalTimeBarConfig(cell, cmd, model);
    if (!SoulSkipGroup(@"time")) SoulApplyTimeBarCell(cell, model);
}

static double TimeBarAwareCellHeight(id self, SEL cmd) {
    double h = originalMsgCellHeight(self, cmd);
    if (!SoulShouldHideNativeTimeBar() || SoulSkipGroup(@"time")) return h;
    static Class msgCls = Nil;
    static SEL istimeSel = NULL;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        msgCls = objc_getClass("SOChatMessageModel");
        istimeSel = NSSelectorFromString(@"istime");
    });
    if (msgCls && [self isKindOfClass:msgCls] && [self respondsToSelector:istimeSel]) {
        if (((BOOL (*)(id, SEL))objc_msgSend)(self, istimeSel)) return 0.0;
    }
    return h;
}

static void UpdateProfileTime(UIView *cell, SEL cmd, id model) {
    BOOL needTime = SoulDef(kFxMessageTime) && !SoulSkipGroup(@"time");
    BOOL needRecall = SoulDef(kFxAntiRecall) && !SoulSkipGroup(@"recall");
    SoulBindProfileTime(cell, (needTime || needRecall) ? model : nil);
    SoulBindRecallMsgId(cell, needRecall ? SoulRecallMsgId(model) : nil);
    originalProfileUpdate(cell, cmd, model);
    if (!needTime && !needRecall) return;
    __weak UIView *weakCell = cell;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *current = weakCell;
        if (current.window && (SoulDef(kFxMessageTime) || SoulDef(kFxAntiRecall)))
            [current setNeedsLayout];
    });
}

static BOOL InstallPrivateChatCellHooks(void) {
    if (originalTimeLayout && originalTimeReuse && originalProfileUpdate) return YES;
    Class cls = objc_getClass("SOPrivateChatTableViewCell");
    if (!cls) return NO;
    if (!originalTimeLayout || !originalTimeReuse) {
        SEL layout = @selector(layoutSubviews), reuse = @selector(prepareForReuse);
        for (NSString *name in @[@"layoutSubviews", @"prepareForReuse"]) {
            Method method = class_getInstanceMethod(cls, NSSelectorFromString(name));
            if (!method || method_getNumberOfArguments(method) != 2 || method_getTypeEncoding(method)[0] != 'v') return NO;
        }
        if (!originalTimeLayout) SoulInstallMethodHook(cls, layout, (IMP)LayoutWithTime, (IMP *)&originalTimeLayout);
        if (!originalTimeReuse) SoulInstallMethodHook(cls, reuse, (IMP)ReuseWithTime, (IMP *)&originalTimeReuse);
    }
    if (!originalProfileUpdate) {
        Class profile = objc_getClass("SOPrivateShareUserCardCell");
        SEL update = NSSelectorFromString(@"updateSubclassingUIWithChatMessageModel:");
        Method method = profile ? class_getInstanceMethod(profile, update) : NULL;
        if (method && method_getNumberOfArguments(method) == 3 &&
            method_getTypeEncoding(method)[0] == 'v') {
            char type[8] = {0};
            method_getArgumentType(method, 2, type, sizeof(type));
            if (type[0] == '@') SoulInstallMethodHook(profile, update, (IMP)UpdateProfileTime, (IMP *)&originalProfileUpdate);
        }
    }
    return originalTimeLayout && originalTimeReuse && originalProfileUpdate;
}

static BOOL InstallTimeHooks(void) {
    BOOL baseReady = InstallPrivateChatCellHooks();
    if (!originalProcessLayouts) {
        Class displayCenter = objc_getClass("SOPCMessageDisplayCenter");
        SEL procSel = NSSelectorFromString(@"displayCenter:processBeforeDisplayMsgLayouts:");
        Method procMethod = displayCenter ? class_getInstanceMethod(displayCenter, procSel) : NULL;
        if (procMethod && method_getNumberOfArguments(procMethod) == 4 &&
            method_getTypeEncoding(procMethod)[0] == 'v') {
            SoulInstallMethodHook(displayCenter, procSel, (IMP)ProcessTimeBarLayouts, (IMP *)&originalProcessLayouts);
        }
    }
    if (!originalTimeBarConfig) {
        Class timeBar = objc_getClass("SOChatTimeTableViewCell");
        SEL barSel = NSSelectorFromString(@"configChatMessageModel:");
        Method barMethod = timeBar ? class_getInstanceMethod(timeBar, barSel) : NULL;
        if (barMethod && method_getNumberOfArguments(barMethod) == 3 &&
            method_getTypeEncoding(barMethod)[0] == 'v') {
            char type[8] = {0};
            method_getArgumentType(barMethod, 2, type, sizeof(type));
            if (type[0] == '@') SoulInstallMethodHook(timeBar, barSel, (IMP)ConfigTimeBarCell, (IMP *)&originalTimeBarConfig);
        }
    }
    if (!originalMsgCellHeight) {
        Class layoutBase = objc_getClass("SODCMsgLayout");
        SEL heightSel = NSSelectorFromString(@"cellHeight");
        Method heightMethod = layoutBase ? class_getInstanceMethod(layoutBase, heightSel) : NULL;
        if (heightMethod && method_getNumberOfArguments(heightMethod) == 2 &&
            method_getTypeEncoding(heightMethod)[0] == 'd') {
            SoulInstallMethodHook(layoutBase, heightSel, (IMP)TimeBarAwareCellHeight, (IMP *)&originalMsgCellHeight);
        }
    }
    return baseReady && originalProcessLayouts && originalTimeBarConfig && originalMsgCellHeight;
}

static void SoulApplyRecallBadge(UIView *cell, BOOL blocked) {
    if (!cell) return;
    if (SoulRenderRecallBadge(cell, SoulBubbleView(cell), blocked) && SoulDef(kFxMessageTime)) {
        [cell setNeedsLayout];
    }
}

/* 立刻扫描已追踪及当前可见 cell 刷新防撤回标签（撤回到达或开关切换时，含后台聊天页） */
static void SoulRefreshRecallBadges(void) {
    BOOL enabled = SoulDef(kFxAntiRecall);
    NSMutableSet<UIView *> *seen = [NSMutableSet set];
    for (UIView *c in SoulTrackedRecallCells()) {
        [seen addObject:c];
        id ly = SoulCellLayout(c);
        SoulApplyRecallBadge(c, enabled && SoulRecallIsBlockedForCell(c, ly));
    }
    UIWindow *win = SoulKeyWindow();
    if (!win) return;
    NSMutableArray *stack = [NSMutableArray arrayWithObject:win];
    while (stack.count) {
        UIView *v = [stack lastObject]; [stack removeLastObject];
        if ([v isKindOfClass:[UITableView class]]) {
            for (UITableViewCell *c in ((UITableView *)v).visibleCells) {
                if ([seen containsObject:c]) continue;
                id ly = SoulCellLayout(c);
                SoulApplyRecallBadge(c, enabled && SoulRecallIsBlockedForCell(c, ly));
            }
        } else if ([v isKindOfClass:[UICollectionView class]]) {
            for (UICollectionViewCell *c in ((UICollectionView *)v).visibleCells) {
                if ([seen containsObject:c]) continue;
                id ly = SoulCellLayout(c);
                SoulApplyRecallBadge(c, enabled && SoulRecallIsBlockedForCell(c, ly));
            }
        }
        for (UIView *s in v.subviews) [stack addObject:s];
    }
}

static void (*gOrigDisplayWillCell)(id, SEL, id, id, id);
static void (*gOrigDisplayOnCell)(id, SEL, id, id, id);

static void SoulHookDisplayWillCell(id self, SEL _cmd, id dc, id cell, id layout) {
    if (gOrigDisplayWillCell) gOrigDisplayWillCell(self, _cmd, dc, cell, layout);
    if (!originalTimeLayout || !originalTimeReuse || !originalProfileUpdate) InstallPrivateChatCellHooks();
    if ([cell isKindOfClass:UIView.class]) SoulBindRecallMsgId(cell, SoulRecallMsgId(layout));
    BOOL b = SoulDef(kFxAntiRecall) && SoulRecallIsBlockedForCell(cell, layout);
    if (b) SoulLog(@"anti-recall: badge shown");
    SoulApplyRecallBadge(cell, b);
    if (b && [cell isKindOfClass:UIView.class]) {
        __weak UIView *wc = cell;
        dispatch_async(dispatch_get_main_queue(), ^{
            UIView *c = wc;
            if (c.window) [c setNeedsLayout];
        });
    }
}
static void SoulHookDisplayOnCell(id self, SEL _cmd, id dc, id cell, id layout) {
    if (gOrigDisplayOnCell) gOrigDisplayOnCell(self, _cmd, dc, cell, layout);
    if ([cell isKindOfClass:UIView.class]) SoulBindRecallMsgId(cell, SoulRecallMsgId(layout));
    SoulApplyRecallBadge(cell, SoulDef(kFxAntiRecall) && SoulRecallIsBlockedForCell(cell, layout));
}

static void SoulInstallRecallBadgeHook(void) {
    InstallPrivateChatCellHooks();
    if (gAntiRecallBadge) return;
    Class c = objc_getClass("SOPCMessageDisplayCenter");
    if (!c) return;
    SoulInstallMethodHook(c, NSSelectorFromString(@"displayCenter:willDisplayCell:withLayout:"),
                          (IMP)SoulHookDisplayWillCell, (IMP *)&gOrigDisplayWillCell);
    SoulInstallMethodHook(c, NSSelectorFromString(@"displayCenter:onDisplayCell:withLayout:"),
                          (IMP)SoulHookDisplayOnCell, (IMP *)&gOrigDisplayOnCell);
    if (gOrigDisplayWillCell || gOrigDisplayOnCell) {
        gAntiRecallBadge = YES;
        SoulLog(@"anti-recall: badge hook installed (will=%d on=%d)",
                gOrigDisplayWillCell != NULL, gOrigDisplayOnCell != NULL);
    }
}

static void SoulRecallKickRefresh(id manager, id model) {
    id dc = nil;
    SEL dcSel = NSSelectorFromString(@"displayCenter");
    @try { if ([manager respondsToSelector:dcSel]) dc = ((id (*)(id, SEL))objc_msgSend)(manager, dcSel); }
    @catch (__unused NSException *e) {}
    if (dc && [dc respondsToSelector:NSSelectorFromString(@"reloadMsgLayout:")]) {
        @try { ((void (*)(id, SEL, id))objc_msgSend)(dc, NSSelectorFromString(@"reloadMsgLayout:"), model); }
        @catch (__unused NSException *e) {}
    }
    if ([NSThread isMainThread]) SoulRefreshRecallBadges();
    else dispatch_async(dispatch_get_main_queue(), ^{ SoulRefreshRecallBadges(); });
}

static void SoulHookPCUpdateInChatRecall(id self, SEL _cmd, id model, id recalMsg) {
    if (SoulDef(kFxAntiRecall)) {
        SoulLog(@"anti-recall: private-chat recall blocked");
        SoulRecallMarkBlocked(model);
        SoulRecallMarkBlocked(recalMsg);
        SoulRecallKickRefresh(self, model);
        return;
    }
    if (gOrigPCUpdateInChatRecall) gOrigPCUpdateInChatRecall(self, _cmd, model, recalMsg);
}

/* 群聊撤回 */
static void SoulHookGCRecallMsg(id self, SEL _cmd, id msg) {
    if (SoulDef(kFxAntiRecall)) {
        SoulLog(@"anti-recall: group-chat recall blocked");
        return;
    }
    if (gOrigGCRecallMsg) gOrigGCRecallMsg(self, _cmd, msg);
}

static void SoulInstallAntiRecallHooks(void) {
    if (!gOrigDMUpdateRecall) {
        Class dm = objc_getClass("SOIMDataManager");
        if (dm) {
            SoulInstallMethodHook(dm, NSSelectorFromString(@"updateC2CRecallMsgs:"), (IMP)SoulHookDMUpdateRecall, (IMP *)&gOrigDMUpdateRecall);
            SoulLog(@"anti-recall: SOIMDataManager hooked=%d", gOrigDMUpdateRecall != NULL);
        }
    }
    if (!gOrigDBUpdateRecall) {
        Class db = objc_getClass("SOIMDBManager");
        if (db) {
            SoulInstallMethodHook(db, NSSelectorFromString(@"updateC2CRecallMsgs:"), (IMP)SoulHookDBUpdateRecall, (IMP *)&gOrigDBUpdateRecall);
            SoulLog(@"anti-recall: SOIMDBManager hooked=%d", gOrigDBUpdateRecall != NULL);
        }
    }
    if (!gAntiRecallPC) {
        Class pc = objc_getClass("SOPrivateChatIMManager");
        if (pc) {
            SoulInstallMethodHook(pc, NSSelectorFromString(@"updateInChatMessageModel:withRecalMsg:"),
                                  (IMP)SoulHookPCUpdateInChatRecall, (IMP *)&gOrigPCUpdateInChatRecall);
            if (gOrigPCUpdateInChatRecall) { gAntiRecallPC = YES;
                SoulLog(@"anti-recall: SOPrivateChatIMManager updateInChatMessageModel hooked"); }
        } else {
            SoulLog(@"anti-recall: SOPrivateChatIMManager NOT FOUND");
        }
    }
    if (!gAntiRecallGC && !SoulSkipGroup(@"grouprecall")) {
        Class gc = objc_getClass("SOGCMessageManager");
        if (gc) {
            SoulInstallMethodHook(gc, NSSelectorFromString(@"handleRecallMessageWith:"),
                                  (IMP)SoulHookGCRecallMsg, (IMP *)&gOrigGCRecallMsg);
            if (gOrigGCRecallMsg) { gAntiRecallGC = YES;
                SoulLog(@"anti-recall: SOGCMessageManager handleRecallMessageWith hooked"); }
        }
    }
    SoulInstallRecallBadgeHook();
}

static void SoulInstallAntiRecallHooksRetry(int n) {
    SoulInstallAntiRecallHooks();
    if ((gOrigDMUpdateRecall && gOrigDBUpdateRecall && gAntiRecallPC && (gAntiRecallGC || SoulSkipGroup(@"grouprecall")) && gAntiRecallBadge) || n <= 0) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ SoulInstallAntiRecallHooksRetry(n - 1); });
}

#pragma mark - 禁止上报「正在输入」（sendStart/EndInputIMMessage）

static void (*gOrigSendStartInput)(id, SEL, id);
static void (*gOrigSendEndInput)(id, SEL, id);

static void SoulHookSendStartInput(id self, SEL _cmd, id to) {
    if (SoulDef(kFxBlockInput)) { SoulLog(@"block-input: sendStartInput suppressed"); return; }
    if (gOrigSendStartInput) gOrigSendStartInput(self, _cmd, to);
}
static void SoulHookSendEndInput(id self, SEL _cmd, id to) {
    if (SoulDef(kFxBlockInput)) { return; }
    if (gOrigSendEndInput) gOrigSendEndInput(self, _cmd, to);
}

static void SoulInstallInputHooks(void) {
    Class sender = objc_getClass("SOPCMessageSender");
    if (!sender) { SoulLog(@"block-input: SOPCMessageSender NOT FOUND"); return; }
    SoulInstallMethodHook(sender, NSSelectorFromString(@"sendStartInputIMMessageTo:"), (IMP)SoulHookSendStartInput, (IMP *)&gOrigSendStartInput);
    SoulInstallMethodHook(sender, NSSelectorFromString(@"sendEndInputIMMessageTo:"), (IMP)SoulHookSendEndInput, (IMP *)&gOrigSendEndInput);
    SoulLog(@"block-input: input hooks installed");
}

#pragma mark - 限制解除（礼仪分 / 送礼聊天限制）

static BOOL (*gOrigSocMsgNeedLimit)(id, SEL, id);
static BOOL (*gOrigSocForbidCall)(id, SEL, id);
static BOOL (*gOrigSocSent24h)(id, SEL, id);
static BOOL (*gOrigSocCanNotSend)(id, SEL);
static BOOL (*gOrigSocForbidPic)(id, SEL);
static BOOL (*gOrigSocForbidCallProp)(id, SEL);
static BOOL (*gOrigSocCreateLimit)(id, SEL);
static BOOL SoulGiftLimitFree(void) {
    return SoulDef(kFxGiftFree);
}

static BOOL (*gOrigPayCanSendV2)(id, SEL, id);
static BOOL (*gOrigPayCanSendV3)(id, SEL, id);
static BOOL (*gOrigPayIsLimitV2)(id, SEL);
static BOOL (*gOrigPayIsLimitV3)(id, SEL);

static BOOL SoulHookSocMsgNeedLimit(id self, SEL _cmd, id msg) {
    if (SoulDef(kFxEtiquetteFree)) { SoulLog(@"etiquette: checkMsgIsNeedLimit -> NO"); return NO; }
    return gOrigSocMsgNeedLimit ? gOrigSocMsgNeedLimit(self, _cmd, msg) : NO;
}
static BOOL SoulHookSocForbidCall(id self, SEL _cmd, id view) {
    if (SoulDef(kFxEtiquetteFree)) return NO;
    return gOrigSocForbidCall ? gOrigSocForbidCall(self, _cmd, view) : NO;
}
static BOOL SoulHookSocSent24h(id self, SEL _cmd, id sid) {
    if (SoulDef(kFxEtiquetteFree)) return YES;
    return gOrigSocSent24h ? gOrigSocSent24h(self, _cmd, sid) : YES;
}
static BOOL SoulHookSocCanNotSend(id self, SEL _cmd) {
    if (SoulDef(kFxEtiquetteFree)) return NO;
    return gOrigSocCanNotSend ? gOrigSocCanNotSend(self, _cmd) : NO;
}
static BOOL SoulHookSocForbidPic(id self, SEL _cmd) {
    if (SoulDef(kFxEtiquetteFree)) return NO;
    return gOrigSocForbidPic ? gOrigSocForbidPic(self, _cmd) : NO;
}
static BOOL SoulHookSocForbidCallProp(id self, SEL _cmd) {
    if (SoulDef(kFxEtiquetteFree)) return NO;
    return gOrigSocForbidCallProp ? gOrigSocForbidCallProp(self, _cmd) : NO;
}
static BOOL SoulHookSocCreateLimit(id self, SEL _cmd) {
    if (SoulDef(kFxEtiquetteFree)) return NO;
    return gOrigSocCreateLimit ? gOrigSocCreateLimit(self, _cmd) : NO;
}
static BOOL SoulHookPayCanSendV2(id self, SEL _cmd, id a) {
    if (SoulGiftLimitFree()) { SoulLog(@"gift: canSend V2 -> YES"); return YES; }
    return gOrigPayCanSendV2 ? gOrigPayCanSendV2(self, _cmd, a) : YES;
}
static BOOL SoulHookPayCanSendV3(id self, SEL _cmd, id a) {
    if (SoulGiftLimitFree()) { SoulLog(@"gift: canSend V3 -> YES"); return YES; }
    return gOrigPayCanSendV3 ? gOrigPayCanSendV3(self, _cmd, a) : YES;
}
static BOOL SoulHookPayIsLimitV2(id self, SEL _cmd) {
    if (SoulGiftLimitFree()) return NO;
    return gOrigPayIsLimitV2 ? gOrigPayIsLimitV2(self, _cmd) : NO;
}
static BOOL SoulHookPayIsLimitV3(id self, SEL _cmd) {
    if (SoulGiftLimitFree()) return NO;
    return gOrigPayIsLimitV3 ? gOrigPayIsLimitV3(self, _cmd) : NO;
}

static BOOL gLimitSocDone = NO, gLimitGmDone = NO, gLimitPayDone = NO;

static void SoulInstallLimitHooks(void) {
    if (!gLimitSocDone) {
        Class soc = objc_getClass("SOPCSocialScoreLimitHandler");
        if (soc) {
            SoulInstallMethodHook(soc, NSSelectorFromString(@"checkMsgIsNeedLimit:"), (IMP)SoulHookSocMsgNeedLimit, (IMP *)&gOrigSocMsgNeedLimit);
            SoulInstallMethodHook(soc, NSSelectorFromString(@"checkIsforbidCallOn:"), (IMP)SoulHookSocForbidCall, (IMP *)&gOrigSocForbidCall);
            SoulInstallMethodHook(soc, NSSelectorFromString(@"checkUserHasSucceesSendMsgIn24Hours:"), (IMP)SoulHookSocSent24h, (IMP *)&gOrigSocSent24h);
            gLimitSocDone = YES;
            SoulLog(@"limit: social score handler hooked");
        }
    }
    if (!gLimitGmDone) {
        Class gm = objc_getClass("SOPCSocialGraceScoreModel");
        if (gm) {
            SoulInstallMethodHook(gm, NSSelectorFromString(@"canNotSendBeforeReply"), (IMP)SoulHookSocCanNotSend, (IMP *)&gOrigSocCanNotSend);
            SoulInstallMethodHook(gm, NSSelectorFromString(@"forbidPic"), (IMP)SoulHookSocForbidPic, (IMP *)&gOrigSocForbidPic);
            SoulInstallMethodHook(gm, NSSelectorFromString(@"forbidCall"), (IMP)SoulHookSocForbidCallProp, (IMP *)&gOrigSocForbidCallProp);
            SoulInstallMethodHook(gm, NSSelectorFromString(@"createSessionLimit"), (IMP)SoulHookSocCreateLimit, (IMP *)&gOrigSocCreateLimit);
            gLimitGmDone = YES;
            SoulLog(@"limit: social grace model hooked");
        }
    }
    if (!gLimitPayDone) {
        Class pay = objc_getClass("_TtC15SoulPrivateChat23SOPCLimitPaymentManager");
        if (pay) {
            SoulInstallMethodHook(pay, NSSelectorFromString(@"canSendMessage_limitPayment_V2:"), (IMP)SoulHookPayCanSendV2, (IMP *)&gOrigPayCanSendV2);
            SoulInstallMethodHook(pay, NSSelectorFromString(@"canSendMessage_limitPayment_V3:"), (IMP)SoulHookPayCanSendV3, (IMP *)&gOrigPayCanSendV3);
            SoulInstallMethodHook(pay, NSSelectorFromString(@"isLimitPaymentV2"), (IMP)SoulHookPayIsLimitV2, (IMP *)&gOrigPayIsLimitV2);
            SoulInstallMethodHook(pay, NSSelectorFromString(@"isLimitPaymentV3"), (IMP)SoulHookPayIsLimitV3, (IMP *)&gOrigPayIsLimitV3);
            gLimitPayDone = YES;
            SoulLog(@"limit: payment manager hooked");
        }
    }
}

static void SoulInstallLimitHooksRetry(int n) {
    if (gLimitSocDone && gLimitGmDone && gLimitPayDone) return;
    SoulInstallLimitHooks();
    if (gLimitSocDone && gLimitGmDone && gLimitPayDone) return;
    if (n <= 0) {
        SoulLog(@"limit: retries exhausted soc=%d gm=%d pay=%d", (int)gLimitSocDone, (int)gLimitGmDone, (int)gLimitPayDone);
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ SoulInstallLimitHooksRetry(n - 1); });
}

#pragma mark - 超2分钟也能撤回自己消息

/* 长按菜单里「撤回」只在 消息时间 距今 <= 120s 时才加入。
   addMenuItemsWithMsg:cell:recognizer: 里用 [msg timestamp]/1000 与 now 比较。
   做法：在构造菜单期间，把「自己发的」那条消息的 timestamp 临时伪装成当前时间。 */
static BOOL gOwnRecallFake = NO;
static id gOwnRecallFakeMsg = nil;
static Class gTimestampOwner = Nil;

static long long (*gOrigMsgTimestamp)(id, SEL);
static long long SoulHookMsgTimestamp(id self, SEL _cmd) {
    if (NSThread.isMainThread && gOwnRecallFake && self == gOwnRecallFakeMsg) {
        return (long long)([[NSDate date] timeIntervalSince1970] * 1000.0);
    }
    return gOrigMsgTimestamp ? gOrigMsgTimestamp(self, _cmd) : 0;
}

static void (*gOrigMenuAddItems)(id, SEL, id, id, id);
static void SoulHookMenuAddItems(id self, SEL _cmd, id msg, id cell, id recognizer) {
    if (!NSThread.isMainThread || !SoulDef(kFxOwnRecall) || gOwnRecallFake ||
        (gTimestampOwner && object_getClass(msg) != gTimestampOwner)) {
        if (gOrigMenuAddItems) gOrigMenuAddItems(self, _cmd, msg, cell, recognizer);
        return;
    }
    BOOL mine = NO;
    if (msg) {
        SEL fm = NSSelectorFromString(@"fromMine");
        @try { if ([msg respondsToSelector:fm]) mine = ((BOOL (*)(id, SEL))objc_msgSend)(msg, fm); }
        @catch (__unused NSException *e) {}
    }
    if (mine) {
        // Only one original IMP slot exists. Never overwrite it for another class.
        if (!gTimestampOwner) {
            Class mc = object_getClass(msg);
            SEL ts = NSSelectorFromString(@"timestamp");
            Method method = class_getInstanceMethod(mc, ts);
            char type[8] = {0};
            if (method) method_getReturnType(method, type, sizeof(type));
            if (type[0] == 'q' && method_getNumberOfArguments(method) == 2 &&
                method_getImplementation(method) != (IMP)SoulHookMsgTimestamp) {
                SoulInstallMethodHook(mc, ts, (IMP)SoulHookMsgTimestamp, (IMP *)&gOrigMsgTimestamp);
                if (gOrigMsgTimestamp) gTimestampOwner = mc;
            }
        }
        if (gTimestampOwner) {
            gOwnRecallFakeMsg = msg;
            gOwnRecallFake = YES;
            @try {
                if (gOrigMenuAddItems) gOrigMenuAddItems(self, _cmd, msg, cell, recognizer);
            } @finally {
                gOwnRecallFake = NO;
                gOwnRecallFakeMsg = nil;
            }
            return;
        }
    }
    if (gOrigMenuAddItems) gOrigMenuAddItems(self, _cmd, msg, cell, recognizer);
}

static BOOL gOwnRecallMenuDone = NO;
static void SoulInstallOwnRecallHooks(void) {
    if (gOwnRecallMenuDone) return;
    Class mh = objc_getClass("SOPCMenuHandler");
    if (!mh) return;
    SoulInstallMethodHook(mh, NSSelectorFromString(@"addMenuItemsWithMsg:cell:recognizer:"),
                          (IMP)SoulHookMenuAddItems, (IMP *)&gOrigMenuAddItems);
    if (gOrigMenuAddItems) {
        gOwnRecallMenuDone = YES;
        SoulLog(@"own-recall: menu hook installed");
    }
}
static void SoulInstallOwnRecallHooksRetry(int n) {
    SoulInstallOwnRecallHooks();
    if (gOwnRecallMenuDone || n <= 0) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ SoulInstallOwnRecallHooksRetry(n - 1); });
}

#pragma mark - 奇遇铃「送礼才能私聊」拦截：二进制补丁

#define kLoveBellInsnVaddr 0x100dce15cULL
#define kLoveBellOrigInsn  0x34000b48u
#define kLoveBellNewInsn   0x1400005au

static BOOL gLoveBellPatched = NO;
static uint32_t *gLoveBellInsn = NULL;

static void *SoulMainImageBase(void) {
    Dl_info di;
    Class c = objc_getClass("SOOtherHomePageFuncManager");
    if (c) {
        IMP imp = class_getMethodImplementation(c, NSSelectorFromString(@"initWithVC:"));
        if (imp && dladdr((void *)imp, &di) && di.dli_fbase) return di.dli_fbase;
    }
    return NULL;
}

static uint32_t *SoulLoveBellInsnAddr(void) {
    if (gLoveBellInsn) return gLoveBellInsn;
    void *base = SoulMainImageBase();
    if (!base) return NULL;
    gLoveBellInsn = (uint32_t *)((uint8_t *)base + (kLoveBellInsnVaddr - 0x100000000ULL));
    return gLoveBellInsn;
}

static BOOL SoulMakePageWritable(uint32_t *insn) {
    uintptr_t page = (uintptr_t)insn & ~(uintptr_t)(vm_page_size - 1);
    kern_return_t kr = vm_protect(mach_task_self(), (vm_address_t)page, vm_page_size, FALSE,
                                  VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
    if (kr != KERN_SUCCESS) { SoulLog(@"lovebell-patch: vm_protect RW failed kr=%d", (int)kr); return NO; }
    return YES;
}

static void SoulMakePageExecutable(uint32_t *insn) {
    uintptr_t page = (uintptr_t)insn & ~(uintptr_t)(vm_page_size - 1);
    kern_return_t kr = vm_protect(mach_task_self(), (vm_address_t)page, vm_page_size, FALSE,
                                  VM_PROT_READ | VM_PROT_EXECUTE);
    if (kr != KERN_SUCCESS) SoulLog(@"lovebell-patch: vm_protect RX failed kr=%d", (int)kr);
}

static void SoulApplyLoveBellPatch(void) {
    if (gLoveBellPatched) return;
    uint32_t *insn = SoulLoveBellInsnAddr();
    if (!insn) { SoulLog(@"lovebell-patch: main image base not found"); return; }
    if (!SoulMakePageWritable(insn)) return;
    uint32_t orig = *insn;
    if (orig != kLoveBellOrigInsn) {
        SoulLog(@"lovebell-patch: unexpected insn 0x%08x (want 0x%08x), skip", orig, kLoveBellOrigInsn);
        SoulMakePageExecutable(insn);
        return;
    }
    uint32_t nv = kLoveBellNewInsn;
    memcpy(insn, &nv, 4);
    sys_icache_invalidate(insn, 4);
    SoulMakePageExecutable(insn);
    gLoveBellPatched = YES;
    SoulLog(@"lovebell-patch: applied at %p", insn);
}

static void SoulRevertLoveBellPatch(void) {
    if (!gLoveBellPatched || !gLoveBellInsn) return;
    if (!SoulMakePageWritable(gLoveBellInsn)) return;
    uint32_t ov = kLoveBellOrigInsn;
    memcpy(gLoveBellInsn, &ov, 4);
    sys_icache_invalidate(gLoveBellInsn, 4);
    SoulMakePageExecutable(gLoveBellInsn);
    gLoveBellPatched = NO;
    SoulLog(@"lovebell-patch: reverted");
}

static NSString *SoulSkipText(void) {
    NSString *s = [NSString stringWithContentsOfFile:SoulFXPath(@"skip.txt") encoding:NSUTF8StringEncoding error:NULL];
    if (!s.length) {
        NSString *legacy = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/soul_skip.txt"];
        s = [NSString stringWithContentsOfFile:legacy encoding:NSUTF8StringEncoding error:NULL];
    }
    return s;
}
static BOOL SoulSkipGroup(NSString *g) {
    NSString *s = SoulSkipText();
    if (!s.length) return NO;
    NSArray *toks = [s componentsSeparatedByCharactersInSet:
                     [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    for (NSString *tok in toks) if (tok.length && [tok isEqualToString:g]) return YES;
    return NO;
}

static void SoulSyncLoveBellPatch(void) {
    if (SoulDef(kFxGiftFree)) SoulApplyLoveBellPatch();
    else SoulRevertLoveBellPatch();
}

#pragma mark - 禁止上报状态（输入 / 查看主页）(kFxBlockInput)

static void (*gOrigSysHomepageSee)(id, SEL, BOOL);
static void SoulHookSysHomepageSee(id self, SEL _cmd, BOOL see) {
    if (SoulDef(kFxBlockInput)) {
        SoulLog(@"block-view: homepage-see send suppressed see=%d", (int)see);
        return;
    }
    if (gOrigSysHomepageSee) gOrigSysHomepageSee(self, _cmd, see);
}
static BOOL gBlockViewDone = NO;
static void SoulInstallBlockViewHooks(void) {
    if (gBlockViewDone) return;
    Class vc = objc_getClass("SOPrivateChatViewController");
    if (vc) {
        SoulInstallMethodHook(vc, NSSelectorFromString(@"sysToOtherCheckStrangerHomepageStateIsSee:"),
                             (IMP)SoulHookSysHomepageSee, (IMP *)&gOrigSysHomepageSee);
        gBlockViewDone = YES;
        SoulLog(@"block-view: homepage-see sender hooked");
    }
}
static void SoulInstallBlockViewHooksRetry(int n) {
    if (gBlockViewDone) return;
    SoulInstallBlockViewHooks();
    if (gBlockViewDone) return;
    if (n <= 0) { SoulLog(@"block-view: retries exhausted"); return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ SoulInstallBlockViewHooksRetry(n - 1); });
}

#pragma mark - 新增批次（2026-10-08）：选择上限 / 开屏广告 / 关注列表 / 群撤回 / 已读 / 挚友 / 清通知 / 语音

// 通用重试安装：block 返回 YES 表示已装好；否则 0.5s 后重试，最多 n 次。
static void SoulRetryInstall(BOOL (^block)(void), int n) {
    if (block()) return;
    if (n <= 0) { SoulLog(@"install: retries exhausted"); return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ SoulRetryInstall(block, n - 1); });
}

// —— B. 图片/视频选择数量上限解除 ——
static NSInteger (*gOrigAideMaxCount)(id, SEL);
static NSInteger SoulHookAideMaxCount(id self, SEL _cmd) {
    if (SoulDef(kFxPickerFree)) return 99;
    return gOrigAideMaxCount ? gOrigAideMaxCount(self, _cmd) : 9;
}

static NSInteger (*gOrigAlbumImgMax)(id, SEL);
static NSInteger SoulHookAlbumImgMax(id self, SEL _cmd) {
    if (SoulDef(kFxPickerFree)) return 99;
    return gOrigAlbumImgMax ? gOrigAlbumImgMax(self, _cmd) : 9;
}
static BOOL gPickerDone = NO;
static BOOL SoulInstallPickerHooks(void) {
    if (gPickerDone) return YES;
    Class aide = objc_getClass("SOAlbumPhotoJudgeSelectAide");
    if (aide) {
        SoulInstallMethodHook(aide, NSSelectorFromString(@"maxCount"), (IMP)SoulHookAideMaxCount, (IMP *)&gOrigAideMaxCount);
        SoulLog(@"picker: aide hooked");
    }
    Class alb = objc_getClass("_TtC10SOPhotoKit25SOPhotoAlbumConfiguration");
    if (alb) {
        SoulInstallMethodHook(alb, NSSelectorFromString(@"imageCountMaximum"), (IMP)SoulHookAlbumImgMax, (IMP *)&gOrigAlbumImgMax);
        SoulLog(@"picker: album config hooked");
    }
    if (aide || alb) { gPickerDone = YES; return YES; }
    return NO;
}

// —— C. 跳过开屏/启动广告 ——
static void (*gOrigShowSplash)(id, SEL, id, NSInteger, id);
static void SoulHookShowSplash(id self, SEL _cmd, id ad, NSInteger scene, id reqId) {
    if (SoulDef(kFxNoSplashAd)) { SoulLog(@"no-splash: showSpalshAd suppressed"); return; }
    if (gOrigShowSplash) gOrigShowSplash(self, _cmd, ad, scene, reqId);
}
static void (*gOrigShowLaunch)(id, SEL, NSInteger);
static void SoulHookShowLaunch(id self, SEL _cmd, NSInteger sceneAction) {
    if (SoulDef(kFxNoSplashAd)) { SoulLog(@"no-splash: showLaunchView suppressed"); return; }
    if (gOrigShowLaunch) gOrigShowLaunch(self, _cmd, sceneAction);
}
static BOOL gSplashDone = NO;
static BOOL SoulInstallSplashHooks(void) {
    if (gSplashDone) return YES;
    Class mgr = objc_getClass("SoulSplashAdManager");
    if (mgr) {
        SoulInstallMethodHook(mgr, NSSelectorFromString(@"showSpalshAd:scene:reqId:"), (IMP)SoulHookShowSplash, (IMP *)&gOrigShowSplash);
        SoulInstallMethodHook(mgr, NSSelectorFromString(@"showLaunchViewWithSceneAction:"), (IMP)SoulHookShowLaunch, (IMP *)&gOrigShowLaunch);
        gSplashDone = YES;
        SoulLog(@"no-splash: manager hooked");
        return YES;
    }
    return NO;
}

// —— F. 禁止上报「已读」回执 ——
static BOOL (*gOrigCanSendIMRead)(id, SEL, id);
static BOOL SoulHookCanSendIMRead(id self, SEL _cmd, id arg) {
    if (SoulDef(kFxBlockRead)) { SoulLog(@"block-read: canSendIMRead -> NO"); return NO; }
    return gOrigCanSendIMRead ? gOrigCanSendIMRead(self, _cmd, arg) : YES;
}
static void (*gOrigSendSingleRead)(id, SEL, id, id);
static void SoulHookSendSingleRead(id self, SEL _cmd, id a, id b) {
    if (SoulDef(kFxBlockRead)) { SoulLog(@"block-read: single read suppressed"); return; }
    if (gOrigSendSingleRead) gOrigSendSingleRead(self, _cmd, a, b);
}
static void (*gOrigSendBgRead)(id, SEL, id, id);
static void SoulHookSendBgRead(id self, SEL _cmd, id a, id b) {
    if (SoulDef(kFxBlockRead)) { SoulLog(@"block-read: bg read suppressed"); return; }
    if (gOrigSendBgRead) gOrigSendBgRead(self, _cmd, a, b);
}
static BOOL gBlockReadDone = NO;
static BOOL SoulInstallBlockReadHooks(void) {
    if (gBlockReadDone) return YES;
    BOOL any = NO;
    Class mgr = objc_getClass("SOPrivateChatIMManager");
    if (mgr) {
        SoulInstallMethodHook(mgr, NSSelectorFromString(@"canSendIMRead:"), (IMP)SoulHookCanSendIMRead, (IMP *)&gOrigCanSendIMRead);
        SoulLog(@"block-read: manager hooked");
        any = YES;
    }
    Class snd = objc_getClass("SOPCMessageSender");
    if (snd) {
        SoulInstallMethodHook(snd, NSSelectorFromString(@"sendSingleReadIMMessage:to:"), (IMP)SoulHookSendSingleRead, (IMP *)&gOrigSendSingleRead);
        SoulInstallMethodHook(snd, NSSelectorFromString(@"sendBackGroundRead:to:"), (IMP)SoulHookSendBgRead, (IMP *)&gOrigSendBgRead);
        SoulLog(@"block-read: sender hooked");
        any = YES;
    }
    if (any) { gBlockReadDone = YES; return YES; }
    return NO;
}

// —— F2. 收到消息自动已读（best-effort，KVC 取 sessionId）——
static void (*gOrigDidReceiveMsgs)(id, SEL, id);
static void SoulHookDidReceiveMsgs(id self, SEL _cmd, id msgs) {
    if (gOrigDidReceiveMsgs) gOrigDidReceiveMsgs(self, _cmd, msgs);
    if (!SoulDef(kFxAutoRead)) return;
    @try {
        if (![msgs isKindOfClass:[NSArray class]]) return;
        NSMutableSet *sids = [NSMutableSet set];
        for (id m in (NSArray *)msgs) {
            id sid = nil;
            @try { sid = [m valueForKey:@"sessionId"]; } @catch (__unused NSException *e) {}
            if (!sid) { @try { sid = [m valueForKey:@"conversationId"]; } @catch (__unused NSException *e) {} }
            if (sid) [sids addObject:sid];
        }
        if (!sids.count) return;
        Class mgrCls = objc_getClass("SOPrivateChatIMManager");
        id mgr = nil;
        SEL sh = NSSelectorFromString(@"shareInstance");
        SEL sh2 = NSSelectorFromString(@"sharedInstance");
        if (mgrCls && [mgrCls respondsToSelector:sh]) mgr = ((id (*)(id, SEL))objc_msgSend)(mgrCls, sh);
        else if (mgrCls && [mgrCls respondsToSelector:sh2]) mgr = ((id (*)(id, SEL))objc_msgSend)(mgrCls, sh2);
        SEL rd = NSSelectorFromString(@"readAllMessagesWithSessionId:");
        if (mgr && [mgr respondsToSelector:rd]) {
            for (id sid in sids) ((void (*)(id, SEL, id))objc_msgSend)(mgr, rd, sid);
            SoulLog(@"auto-read: marked %lu session(s)", (unsigned long)sids.count);
        }
    } @catch (__unused NSException *e) {}
}
static BOOL gAutoReadDone = NO;
static BOOL SoulInstallAutoReadHooks(void) {
    if (gAutoReadDone) return YES;
    Class ad = objc_getClass("SOIMMsgAdapter");
    if (ad) {
        SoulInstallMethodHook(ad, NSSelectorFromString(@"didReceiveMessages:"), (IMP)SoulHookDidReceiveMsgs, (IMP *)&gOrigDidReceiveMsgs);
        gAutoReadDone = YES;
        SoulLog(@"auto-read: adapter hooked");
        return YES;
    }
    return NO;
}

// —— G. 禁止弹「挚友」邀请 ——
static void (*gOrigShowCloseFriendAlert)(id, SEL, id);
static void SoulHookShowCloseFriendAlert(id self, SEL _cmd, id arg) {
    if (SoulDef(kFxNoCloseFriend)) { SoulLog(@"no-closefriend: alert suppressed"); return; }
    if (gOrigShowCloseFriendAlert) gOrigShowCloseFriendAlert(self, _cmd, arg);
}
static BOOL gCloseFriendDone = NO;
static BOOL SoulInstallCloseFriendHooks(void) {
    if (gCloseFriendDone) return YES;
    Class vc = objc_getClass("AudioMatchChatViewController");
    if (vc) {
        SoulInstallMethodHook(vc, NSSelectorFromString(@"showAddCloseFriendAlertViewWith:"), (IMP)SoulHookShowCloseFriendAlert, (IMP *)&gOrigShowCloseFriendAlert);
        gCloseFriendDone = YES;
        SoulLog(@"no-closefriend: hooked");
        return YES;
    }
    return NO;
}

// —— E. 语音消息：跳过「解锁语音装扮」门槛（best-effort）——
static void (*gOrigUnlockVoiceWear)(id, SEL, id);
static void SoulHookUnlockVoiceWear(id self, SEL _cmd, id sender) {
    if (SoulDef(kFxVoiceUnlock)) {
        SoulLog(@"voice-unlock: auto-unlock");
        SEL h = NSSelectorFromString(@"hideUnlockVoiceContainerWithAnimation:");
        if ([self respondsToSelector:h]) ((void (*)(id, SEL, BOOL))objc_msgSend)(self, h, YES);
        return;
    }
    if (gOrigUnlockVoiceWear) gOrigUnlockVoiceWear(self, _cmd, sender);
}
static BOOL gVoiceDone = NO;
static BOOL SoulInstallVoiceHooks(void) {
    if (gVoiceDone) return YES;
    Class cell = objc_getClass("SOCPVoiceMessageCell");
    if (cell) {
        SoulInstallMethodHook(cell, NSSelectorFromString(@"unlockVoiceWearBtnClick:"), (IMP)SoulHookUnlockVoiceWear, (IMP *)&gOrigUnlockVoiceWear);
        gVoiceDone = YES;
        SoulLog(@"voice-unlock: hooked");
        return YES;
    }
    return NO;
}

// —— I. 去除青少年 / 未成年模式弹窗 ——
static void SoulRunBoolBlock(id block, BOOL value) {
    if (!block) return;
    @try { ((void (^)(BOOL))block)(value); }
    @catch (NSException *e) { SoulLog(@"teen: completion threw %@", e.name); }
}

static void (*gOrigTeenYoungAlert)(id, SEL);
static void SoulHookTeenYoungAlert(id self, SEL _cmd) {
    if (SoulDef(kFxNoTeenPopup)) { SoulLog(@"teen: showYoungAlert suppressed"); return; }
    if (gOrigTeenYoungAlert) gOrigTeenYoungAlert(self, _cmd);
}

static void (*gOrigTeenYoungAlertDone)(id, SEL, id);
static void SoulHookTeenYoungAlertDone(id self, SEL _cmd, id done) {
    if (SoulDef(kFxNoTeenPopup)) {
        SoulLog(@"teen: showYoungAlertWithCompletion: suppressed");
        SoulRunBoolBlock(done, NO);
        return;
    }
    if (gOrigTeenYoungAlertDone) gOrigTeenYoungAlertDone(self, _cmd, done);
}

static void (*gOrigTeenYoungPopDone)(id, SEL, id);
static void SoulHookTeenYoungPopDone(id self, SEL _cmd, id done) {
    if (SoulDef(kFxNoTeenPopup)) {
        SoulLog(@"teen: showYoungPopViewWithCompletion: suppressed");
        SoulRunBoolBlock(done, NO);
        return;
    }
    if (gOrigTeenYoungPopDone) gOrigTeenYoungPopDone(self, _cmd, done);
}

static void (*gOrigTeenYoungPopDoneQ)(id, SEL, id, BOOL);
static void SoulHookTeenYoungPopDoneQ(id self, SEL _cmd, id done, BOOL useGlobalQ) {
    if (SoulDef(kFxNoTeenPopup)) {
        SoulLog(@"teen: showYoungPopViewWithCompletion:useGlobalQ: suppressed");
        SoulRunBoolBlock(done, NO);
        return;
    }
    if (gOrigTeenYoungPopDoneQ) gOrigTeenYoungPopDoneQ(self, _cmd, done, useGlobalQ);
}

static void (*gOrigTeenGuideDone)(id, SEL, id);
static void SoulHookTeenGuideDone(id self, SEL _cmd, id done) {
    if (SoulDef(kFxNoTeenPopup)) {
        SoulLog(@"teen: newTeenagerNotionGuide suppressed");
        SoulRunBoolBlock(done, NO);
        return;
    }
    if (gOrigTeenGuideDone) gOrigTeenGuideDone(self, _cmd, done);
}

static BOOL (*gOrigTeenChatAlert)(id, SEL);
static BOOL SoulHookTeenChatAlert(id self, SEL _cmd) {
    if (SoulDef(kFxNoTeenPopup)) {
        SoulLog(@"teen: private-chat teen alert suppressed");
        return NO;
    }
    return gOrigTeenChatAlert ? gOrigTeenChatAlert(self, _cmd) : NO;
}

static BOOL gTeenDone = NO;
static BOOL SoulInstallTeenHooks(void) {
    if (gTeenDone) return YES;
    Class square = objc_getClass("SOMainSquareViewController");
    if (square) {
        SoulInstallMethodHook(square, NSSelectorFromString(@"showYoungAlert"),
                              (IMP)SoulHookTeenYoungAlert, (IMP *)&gOrigTeenYoungAlert);
        SoulInstallMethodHook(square, NSSelectorFromString(@"showYoungAlertWithCompletion:"),
                              (IMP)SoulHookTeenYoungAlertDone, (IMP *)&gOrigTeenYoungAlertDone);
        SoulInstallMethodHook(square, NSSelectorFromString(@"showYoungPopViewWithCompletion:"),
                              (IMP)SoulHookTeenYoungPopDone, (IMP *)&gOrigTeenYoungPopDone);
        SoulInstallMethodHook(square, NSSelectorFromString(@"showYoungPopViewWithCompletion:useGlobalQ:"),
                              (IMP)SoulHookTeenYoungPopDoneQ, (IMP *)&gOrigTeenYoungPopDoneQ);
        SoulInstallMethodHook(square, NSSelectorFromString(@"showNewTeenagerNotionGuideWithCompletion:"),
                              (IMP)SoulHookTeenGuideDone, (IMP *)&gOrigTeenGuideDone);
    }
    Class chat = objc_getClass("SOPrivateChatViewController");
    if (chat) {
        SoulInstallMethodHook(chat, NSSelectorFromString(@"showTeenagerModeAlert"),
                              (IMP)SoulHookTeenChatAlert, (IMP *)&gOrigTeenChatAlert);
    }
    if (square || chat) {
        gTeenDone = YES;
        SoulLog(@"teen: hooks installed");
        return YES;
    }
    return NO;
}

// —— N. 去除广告（推荐流 / 广场 / 群聊 / 评论 / 搜索 / 横幅 / 悬浮广告） ——
static BOOL (*gOrigSquareAdEnabled)(id, SEL);
static BOOL SoulHookSquareAdEnabled(id self, SEL _cmd) {
    if (SoulDef(kFxNoAds)) return NO;
    return gOrigSquareAdEnabled ? gOrigSquareAdEnabled(self, _cmd) : NO;
}

static BOOL (*gOrigRecAdEnabled)(id, SEL);
static BOOL SoulHookRecAdEnabled(id self, SEL _cmd) {
    if (SoulDef(kFxNoAds)) return NO;
    return gOrigRecAdEnabled ? gOrigRecAdEnabled(self, _cmd) : NO;
}

static BOOL (*gOrigGCAdAutoDisplay)(id, SEL);
static BOOL SoulHookGCAdAutoDisplay(id self, SEL _cmd) {
    if (SoulDef(kFxNoAds)) return NO;
    return gOrigGCAdAutoDisplay ? gOrigGCAdAutoDisplay(self, _cmd) : NO;
}

static void (*gOrigCommentAdRequest)(id, SEL, id);
static void SoulHookCommentAdRequest(id self, SEL _cmd, id done) {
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
static void SoulHookSearchAdRequest(id self, SEL _cmd, id request, id success, id failure) {
    if (SoulDef(kFxNoAds)) { SoulLog(@"ads: search request skipped"); return; }
    if (gOrigSearchAdRequest) gOrigSearchAdRequest(self, _cmd, request, success, failure);
}

static void (*gOrigBannerDidMove)(id, SEL);
static void SoulHookBannerDidMove(id self, SEL _cmd) {
    if (gOrigBannerDidMove) gOrigBannerDidMove(self, _cmd);
    if (SoulDef(kFxNoAds)) ((UIView *)self).hidden = YES;
}

static BOOL (*gOrigSuspendShowAd)(id, SEL);
static BOOL SoulHookSuspendShowAd(id self, SEL _cmd) {
    if (SoulDef(kFxNoAds)) { SoulLog(@"ads: suspend ad view suppressed"); return NO; }
    return gOrigSuspendShowAd ? gOrigSuspendShowAd(self, _cmd) : NO;
}

static void (*gOrigSuspendShowView)(id, SEL);
static void SoulHookSuspendShowView(id self, SEL _cmd) {
    if (SoulDef(kFxNoAds)) { SoulLog(@"ads: suspend view suppressed"); return; }
    if (gOrigSuspendShowView) gOrigSuspendShowView(self, _cmd);
}

static void (*gOrigSuspendFirstFloat)(id, SEL, id);
static void SoulHookSuspendFirstFloat(id self, SEL _cmd, id ad) {
    if (SoulDef(kFxNoAds)) { SoulLog(@"ads: first float ad suppressed"); return; }
    if (gOrigSuspendFirstFloat) gOrigSuspendFirstFloat(self, _cmd, ad);
}

static BOOL gAdsDone = NO;
static BOOL SoulInstallAdHooks(void) {
    if (gAdsDone) return YES;
    BOOL any = NO;
    Class square = objc_getClass("SoulAdSquareViewModel");
    if (square) {
        SoulInstallMethodHook(square, NSSelectorFromString(@"requestAdEnabed"),
                              (IMP)SoulHookSquareAdEnabled, (IMP *)&gOrigSquareAdEnabled);
        any = YES;
    }
    Class rec = objc_getClass("SORecommandSubViewModel");
    if (rec) {
        SoulInstallMethodHook(rec, NSSelectorFromString(@"requestAdEnabed"),
                              (IMP)SoulHookRecAdEnabled, (IMP *)&gOrigRecAdEnabled);
        any = YES;
    }
    Class gc = objc_getClass("SOGCViewController");
    if (gc) {
        SoulInstallMethodHook(gc, NSSelectorFromString(@"nativeAdEnableAutoDisplay"),
                              (IMP)SoulHookGCAdAutoDisplay, (IMP *)&gOrigGCAdAutoDisplay);
        any = YES;
    }
    Class comments = objc_getClass("SOPostCommentsViewModel");
    if (comments) {
        SoulInstallMethodHook(comments, NSSelectorFromString(@"requestAdData:"),
                              (IMP)SoulHookCommentAdRequest, (IMP *)&gOrigCommentAdRequest);
        any = YES;
    }
    Class search = objc_getClass("SOSearchVC");
    if (search) {
        SoulInstallMethodHook(search, NSSelectorFromString(@"requestAd:success:failure:"),
                              (IMP)SoulHookSearchAdRequest, (IMP *)&gOrigSearchAdRequest);
        any = YES;
    }
    Class banner = objc_getClass("SoulBannerAdBaseView");
    if (banner) {
        SoulInstallMethodHook(banner, NSSelectorFromString(@"didMoveToWindow"),
                              (IMP)SoulHookBannerDidMove, (IMP *)&gOrigBannerDidMove);
        any = YES;
    }
    Class suspend = objc_getClass("SOSuspendAdManager");
    if (suspend) {
        SoulInstallMethodHook(suspend, NSSelectorFromString(@"showAdView"),
                              (IMP)SoulHookSuspendShowAd, (IMP *)&gOrigSuspendShowAd);
        SoulInstallMethodHook(suspend, NSSelectorFromString(@"showSuspendView"),
                              (IMP)SoulHookSuspendShowView, (IMP *)&gOrigSuspendShowView);
        SoulInstallMethodHook(suspend, NSSelectorFromString(@"tryShowFirsFloatViewWithNativeAd:"),
                              (IMP)SoulHookSuspendFirstFloat, (IMP *)&gOrigSuspendFirstFloat);
        any = YES;
    }
    if (any) {
        gAdsDone = YES;
        SoulLog(@"ads: hooks installed");
    }
    return any;
}

// —— P. 语音消息自动转文字（复用 cell 自带转写入口） ——
static NSMutableSet<NSString *> *gVoiceAutoPending = nil;
static dispatch_once_t gVoiceAutoOnce;

static id SoulValueForKey(id obj, NSString *key) {
    if (!obj) return nil;
    @try { return [obj valueForKey:key]; }
    @catch (__unused NSException *e) { return nil; }
}

static NSString *SoulVoiceMessageID(id model) {
    id value = SoulValueForKey(model, @"msgId");
    if (!value || value == NSNull.null || ![value description].length)
        value = SoulValueForKey(SoulValueForKey(model, @"message"), @"msgId");
    return value == NSNull.null ? nil : [value description];
}

static BOOL SoulVoiceHasText(id model) {
    id voice = SoulValueForKey(model, @"voiceIMModel");
    id word = SoulValueForKey(voice, @"word");
    if ([word isKindOfClass:NSString.class] && [word length]) return YES;
    id text = SoulValueForKey(model, @"audioText");
    if ([text isKindOfClass:NSString.class] && [text length]) return YES;
    id nested = SoulValueForKey(SoulValueForKey(model, @"message"), @"audioText");
    return [nested isKindOfClass:NSString.class] && [nested length] > 0;
}

static void SoulVoiceAutoRemove(NSString *mid) {
    if (!mid.length) return;
    @synchronized (gVoiceAutoPending) { [gVoiceAutoPending removeObject:mid]; }
}

static void SoulVoiceAutoRetry(id cell, id layout, NSString *mid, NSInteger attempt) {
    NSTimeInterval delay = attempt == 0 ? 0.12 : 0.25;
    __weak id weakCell = cell;
    __weak id weakLayout = layout;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        UIView *c = weakCell;
        id l = weakLayout;
        if (!c || !l || !SoulDef(kFxAutoVoiceText)) { SoulVoiceAutoRemove(mid); return; }
        if (!c.window) {
            if (attempt < 8) SoulVoiceAutoRetry(c, l, mid, attempt + 1);
            else SoulVoiceAutoRemove(mid);
            return;
        }
        // 异步等待期间 cell 可能已经被复用。仅处理当前仍绑定的消息。
        id current = SoulValueForKey(c, @"model");
        NSString *currentID = SoulVoiceMessageID(current);
        if (current != l || ![currentID isEqualToString:mid] || SoulVoiceHasText(current) ||
            !SoulValueForKey(c, @"convertAudioBtnBlock")) {
            SoulVoiceAutoRemove(mid);
            return;
        }
        SEL action = NSSelectorFromString(@"convertAudioBtnAction:");
        if (![c respondsToSelector:action]) {
            SoulVoiceAutoRemove(mid);
            SoulLog(@"voice-text: no action cell=%@", NSStringFromClass([c class]));
            return;
        }
        @try {
            ((void (*)(id, SEL, id))objc_msgSend)(c, action, nil);
            SoulLog(@"voice-text: requested");
        } @catch (NSException *e) {
            SoulLog(@"voice-text: action threw %@", e.name);
            SoulVoiceAutoRemove(mid);
            return;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            SoulVoiceAutoRemove(mid);
        });
    });
}

static void SoulMaybeAutoVoiceText(id cell, id layout) {
    if (!SoulDef(kFxAutoVoiceText)) return;
    Class audioCell = objc_getClass("SOChatAudioMessageTableViewCell");
    if (!audioCell || ![cell isKindOfClass:audioCell]) return;
    if (!layout || SoulVoiceHasText(layout)) return;
    NSString *mid = SoulVoiceMessageID(layout);
    if (!mid.length) return;
    dispatch_once(&gVoiceAutoOnce, ^{ gVoiceAutoPending = [NSMutableSet set]; });
    @synchronized (gVoiceAutoPending) {
        if ([gVoiceAutoPending containsObject:mid]) return;
        if (gVoiceAutoPending.count >= 300) return;
        [gVoiceAutoPending addObject:mid];
    }
    SoulVoiceAutoRetry(cell, layout, mid, 0);
}

static void (*gOrigAudioUpdateUI)(id, SEL, id);
static void SoulHookAudioUpdateUI(id self, SEL _cmd, id model) {
    if (gOrigAudioUpdateUI) gOrigAudioUpdateUI(self, _cmd, model);
    SoulMaybeAutoVoiceText(self, model);
}

static BOOL gAutoVoiceDone = NO;
static BOOL SoulInstallAutoVoiceHooks(void) {
    if (gAutoVoiceDone) return YES;
    Class cell = objc_getClass("SOChatAudioMessageTableViewCell");
    if (cell) {
        SoulInstallMethodHook(cell, NSSelectorFromString(@"updateSubclassingUIWithChatMessageModel:"),
                              (IMP)SoulHookAudioUpdateUI, (IMP *)&gOrigAudioUpdateUI);
        if (!gOrigAudioUpdateUI) return NO;
        gAutoVoiceDone = YES;
        SoulLog(@"voice-text: audio-cell hook installed");
        return YES;
    }
    return NO;
}

__attribute__((constructor))
static void SoulTweakInit(void) {
    if (!SoulSkipGroup(@"dice")) {
        Class sender = objc_getClass("SOPCMessageSender");
        if (sender) {
            SoulInstallMethodHook(sender, NSSelectorFromString(@"sendRollDiceIMMessage:to:"),
                                  (IMP)SoulHookSendDice, (IMP *)&gOrigSendRollDice);
            SoulInstallMethodHook(sender, NSSelectorFromString(@"sendFingerIMMessage:to:"),
                                  (IMP)SoulHookSendFinger, (IMP *)&gOrigSendFinger);
            SoulInstallInputHooks();
        }
    }
    if (!SoulSkipGroup(@"web")) {
        Class webvc = objc_getClass("SOWebViewController");
        if (webvc) {
            SoulInstallMethodHook(webvc, NSSelectorFromString(@"viewDidAppear:"),
                                  (IMP)SoulHookWebDidAppear, (IMP *)&gOrigWebDidAppear);
        }
        SoulRetryInstall(^BOOL{ return SoulInstallTabBarEntryHooks(); }, 20);
    }
    if (!SoulSkipGroup(@"snap")) { SoulInstallSnapHooksRetry(12); SoulInstallSnapProbes(); SoulInstallSnapMultiHooks(); }
    if (!SoulSkipGroup(@"wm")) { SoulInstallWatermarkHooks(); SoulInstallVideoWatermarkHooks(); }
    if (!SoulSkipGroup(@"bgm")) SoulInstallBgmHooks();
    if (!SoulSkipGroup(@"net")) SoulInstallNetHooks();
    if (!SoulSkipGroup(@"share")) SoulInstallShareHooks();
    if (!SoulSkipGroup(@"blockview")) SoulInstallBlockViewHooksRetry(24);
    if (!SoulSkipGroup(@"time")) SoulRetryInstall(^BOOL{ return InstallTimeHooks(); }, 20);
    if (!SoulSkipGroup(@"recall")) SoulInstallAntiRecallHooksRetry(20);
    if (!SoulSkipGroup(@"limit")) SoulInstallLimitHooksRetry(24);
    if (!SoulSkipGroup(@"ownrecall")) SoulInstallOwnRecallHooksRetry(24);
    if (!SoulSkipGroup(@"picker")) SoulRetryInstall(^BOOL{ return SoulInstallPickerHooks(); }, 12);
    if (!SoulSkipGroup(@"splash")) SoulRetryInstall(^BOOL{ return SoulInstallSplashHooks(); }, 12);
    if (!SoulSkipGroup(@"blockread")) SoulRetryInstall(^BOOL{ return SoulInstallBlockReadHooks(); }, 12);
    if (!SoulSkipGroup(@"autoread")) SoulRetryInstall(^BOOL{ return SoulInstallAutoReadHooks(); }, 12);
    if (!SoulSkipGroup(@"closefriend")) SoulRetryInstall(^BOOL{ return SoulInstallCloseFriendHooks(); }, 12);
    if (!SoulSkipGroup(@"voice")) SoulRetryInstall(^BOOL{ return SoulInstallVoiceHooks(); }, 12);
    if (!SoulSkipGroup(@"autovoice")) SoulRetryInstall(^BOOL{ return SoulInstallAutoVoiceHooks(); }, 24);
    if (!SoulSkipGroup(@"teen")) SoulRetryInstall(^BOOL{ return SoulInstallTeenHooks(); }, 24);
    if (!SoulSkipGroup(@"ads")) SoulRetryInstall(^BOOL{ return SoulInstallAdHooks(); }, 24);
    SoulInstallClearNotif();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ SoulSyncLoveBellPatch(); });
    SoulLog(@"skip=%d", (int)(SoulSkipText().length > 0));
    SoulLog(@"loaded v18. dice=%d snapUnlock=%d teenOff=%d adsOff=%d autoVoice=%d",
            (int)SoulDiceOn(), (int)SoulDef(kFxSnapUnlock),
            (int)SoulDef(kFxNoTeenPopup), (int)SoulDef(kFxNoAds),
            (int)SoulDef(kFxAutoVoiceText));
}
