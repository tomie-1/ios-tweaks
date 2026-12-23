#import "SnapUnlock.h"
#import "../Core/Config.h"
#import "../Core/Logger.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

static const NSInteger kSoulSnapSaveBtnTag = 0x534E4150;
static const void *kSoulSnapDownloadTaskKey = &kSoulSnapDownloadTaskKey;
static const void *kSoulSnapCountdownLoggedKey = &kSoulSnapCountdownLoggedKey;

#pragma mark - Hook Helper & Safe Runtime Accessors

static void SnapInstallMethodHook(Class cls, SEL sel, IMP newImp, IMP *orig) {
    if (!cls) return;
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    if (method_getImplementation(m) == newImp) return;
    if (orig) *orig = method_getImplementation(m);
    if (!class_addMethod(cls, sel, newImp, method_getTypeEncoding(m))) {
        method_setImplementation(m, newImp);
    }
}

static id SnapGetObjIvar(id obj, const char *ivarName) {
    if (!obj || !ivarName) return nil;
    Ivar iv = class_getInstanceVariable([obj class], ivarName);
    if (!iv) return nil;
    return object_getIvar(obj, iv);
}

static id SnapCallObj0(id obj, const char *selName) {
    if (!obj || !selName) return nil;
    SEL sel = NSSelectorFromString([NSString stringWithUTF8String:selName]);
    if (![obj respondsToSelector:sel]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(obj, sel);
}

static void SnapCallVoid0(id obj, const char *selName) {
    if (!obj || !selName) return;
    SEL sel = NSSelectorFromString([NSString stringWithUTF8String:selName]);
    if (![obj respondsToSelector:sel]) return;
    ((void (*)(id, SEL))objc_msgSend)(obj, sel);
}

static NSInteger SnapMediaType(UIViewController *vc) {
    id info = SnapGetObjIvar(vc, "snapInfo");
    if (!info) return 0;
    SEL sel = NSSelectorFromString(@"type");
    if (![info respondsToSelector:sel]) return 0;
    return ((NSInteger (*)(id, SEL))objc_msgSend)(info, sel);
}

static BOOL SnapIsVideoVC(UIViewController *vc) {
    if (SnapMediaType(vc) == 2) return YES;
    id player = SnapGetObjIvar(vc, "$__lazy_storage_$_videoPlayer");
    if (player && SnapCallObj0(player, "currentVideoItem") != nil) return YES;
    return NO;
}

static UIImage *SnapFindFallbackImage(UIView *v, Class maskCls, CGFloat *bestArea) {
    if (!v || v.hidden || v.alpha <= 0.01) return nil;
    if (maskCls && [v isKindOfClass:maskCls]) return nil;
    UIImage *best = nil;
    if ([v isKindOfClass:[UIImageView class]]) {
        UIImage *im = ((UIImageView *)v).image;
        if (im) {
            CGFloat area = v.bounds.size.width * v.bounds.size.height;
            if (area > *bestArea) {
                *bestArea = area;
                best = im;
            }
        }
    }
    for (UIView *sub in v.subviews) {
        UIImage *im = SnapFindFallbackImage(sub, maskCls, bestArea);
        if (im) best = im;
    }
    return best;
}

static UIImage *SnapExtractPhoto(UIViewController *vc) {
    id iv = SnapGetObjIvar(vc, "$__lazy_storage_$_picPreView");
    if ([iv isKindOfClass:[UIImageView class]]) {
        UIImage *img = ((UIImageView *)iv).image;
        if (img) return img;
    }
    CGFloat bestArea = 0;
    Class maskCls = objc_getClass("_TtC15SoulPrivateChat18SOSnapShotMaskView");
    return SnapFindFallbackImage(vc.view, maskCls, &bestArea);
}

static NSURL *SnapURLFromValue(id raw) {
    if ([raw isKindOfClass:[NSURL class]]) return (NSURL *)raw;
    if ([raw isKindOfClass:[NSString class]]) {
        NSString *s = (NSString *)raw;
        if (s.length == 0) return nil;
        if ([s hasPrefix:@"/"]) return [NSURL fileURLWithPath:s];
        return [NSURL URLWithString:s];
    }
    return nil;
}

static NSURL *SnapExtractVideoURL(UIViewController *vc, NSURL **localCacheOut) {
    if (localCacheOut) *localCacheOut = nil;
    id player = SnapGetObjIvar(vc, "$__lazy_storage_$_videoPlayer");
    if (!player) return nil;
    id item = SnapCallObj0(player, "currentVideoItem");
    if (!item) return nil;

    NSURL *mediaURL = SnapURLFromValue(SnapCallObj0(item, "url"));
    if (!mediaURL) mediaURL = SnapURLFromValue(SnapCallObj0(item, "itemUrl"));
    if (!mediaURL) return nil;

    if (mediaURL.isFileURL) {
        if (localCacheOut) *localCacheOut = mediaURL;
        return mediaURL;
    }

    SEL cacheSel = NSSelectorFromString(@"checkAndGetLocalVideoUrlFromServerUrl:");
    if ([player respondsToSelector:cacheSel]) {
        id cached = ((id (*)(id, SEL, id))objc_msgSend)(player, cacheSel, mediaURL.absoluteString);
        NSURL *cachedURL = SnapURLFromValue(cached);
        if (cachedURL && cachedURL.isFileURL &&
            [[NSFileManager defaultManager] isReadableFileAtPath:cachedURL.path]) {
            if (localCacheOut) *localCacheOut = cachedURL;
        }
    }
    return mediaURL;
}

static void SnapInvalidateCountdownTimer(id countdownView) {
    if (!countdownView) return;
    id timer = SnapGetObjIvar(countdownView, "countdownTimer");
    if ([timer isKindOfClass:[NSTimer class]]) {
        [(NSTimer *)timer invalidate];
    }
}

static void SnapCancelDownloadForVC(UIViewController *vc) {
    if (!vc) return;
    NSURLSessionDownloadTask *task = objc_getAssociatedObject(vc, kSoulSnapDownloadTaskKey);
    if (task) {
        [task cancel];
        objc_setAssociatedObject(vc, kSoulSnapDownloadTaskKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

#pragma mark - Save Button & Album Callback

static NSMutableSet *SnapPendingCallbacks(void) {
    static NSMutableSet *set = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ set = [NSMutableSet set]; });
    return set;
}

static void SnapApplyButtonStyle(UIButton *btn, NSString *title, NSString *symbolName, UIColor *accent, BOOL enabled) {
    if (!btn) return;
    btn.enabled = enabled;
    btn.alpha = enabled ? 1.0 : 0.78;
    UIColor *fg = accent ?: [UIColor colorWithWhite:1.0 alpha:0.95];
    [btn setTitle:title forState:UIControlStateNormal];
    [btn setTitleColor:fg forState:UIControlStateNormal];
    if (@available(iOS 13.0, *)) {
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:12.5 weight:UIImageSymbolWeightSemibold];
        UIImage *img = symbolName ? [[UIImage systemImageNamed:symbolName withConfiguration:cfg] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate] : nil;
        [btn setImage:img forState:UIControlStateNormal];
        btn.tintColor = fg;
    }
}

static void SnapResetButtonToIdle(UIButton *btn, BOOL isVideo) {
    SnapApplyButtonStyle(btn, isVideo ? @"保存视频" : @"保存原图", @"arrow.down.to.line", nil, YES);
}

static void SnapFlashButtonStatus(UIButton *btn, NSString *title, NSString *symbolName, UIColor *accent, BOOL isVideo) {
    if (!btn) return;
    SnapApplyButtonStyle(btn, title, symbolName, accent, NO);
    __weak UIButton *weakBtn = btn;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.4 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        UIButton *b = weakBtn;
        if (b && b.window) SnapResetButtonToIdle(b, isVideo);
    });
}

@interface SoulSnapSaveCallback : NSObject
@property (nonatomic, weak) UIButton *button;
@property (nonatomic, assign) BOOL isVideo;
@property (nonatomic, copy) NSString *tempFilePath;
@end

@implementation SoulSnapSaveCallback

- (void)finishWithError:(NSError *)error {
    if (self.tempFilePath.length > 0) {
        [[NSFileManager defaultManager] removeItemAtPath:self.tempFilePath error:nil];
        self.tempFilePath = nil;
    }
    UIButton *btn = self.button;
    BOOL isVideo = self.isVideo;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (error) {
            NSString *msg = (error.code == -3311 || error.code == 3311) ? @"无相册权限" : @"保存失败";
            SoulLog(@"snap: album save failed isVideo=%d code=%ld", (int)isVideo, (long)error.code);
            SnapFlashButtonStatus(btn, msg, @"exclamationmark.circle", [UIColor colorWithRed:1.0 green:0.55 blue:0.45 alpha:1.0], isVideo);
        } else {
            SoulLog(@"snap: album save succeeded isVideo=%d", (int)isVideo);
            SnapFlashButtonStatus(btn, @"已保存", @"checkmark", [UIColor colorWithRed:0.22 green:0.86 blue:0.74 alpha:1.0], isVideo);
        }
        [SnapPendingCallbacks() removeObject:self];
    });
}

- (void)image:(UIImage *)image didFinishSavingWithError:(NSError *)error contextInfo:(void *)ctx {
    [self finishWithError:error];
}

- (void)video:(NSString *)videoPath didFinishSavingWithError:(NSError *)error contextInfo:(void *)ctx {
    [self finishWithError:error];
}

@end

static NSString *SnapNormalizedVideoExtension(NSURL *url) {
    NSString *ext = url.pathExtension.lowercaseString;
    if ([ext isEqualToString:@"mp4"] || [ext isEqualToString:@"mov"] || [ext isEqualToString:@"m4v"]) {
        return ext;
    }
    return @"mp4";
}

static NSString *SnapPrepareTempVideoCopy(NSString *sourcePath, NSString *ext) {
    if (sourcePath.length == 0) return nil;
    NSString *name = [NSString stringWithFormat:@"soultweak_snap_%@.%@", NSUUID.UUID.UUIDString, ext ?: @"mp4"];
    NSString *dst = [NSTemporaryDirectory() stringByAppendingPathComponent:name];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm removeItemAtPath:dst error:nil];
    NSError *err = nil;
    if (![fm copyItemAtPath:sourcePath toPath:dst error:&err]) {
        return nil;
    }
    return dst;
}

static void SnapSaveLocalVideoAtPath(NSString *tempPath, UIButton *btn) {
    if (tempPath.length == 0 || !UIVideoAtPathIsCompatibleWithSavedPhotosAlbum(tempPath)) {
        if (tempPath.length > 0) [[NSFileManager defaultManager] removeItemAtPath:tempPath error:nil];
        SoulLog(@"snap: video file incompatible with album");
        SnapFlashButtonStatus(btn, @"保存失败", @"exclamationmark.circle", [UIColor colorWithRed:1.0 green:0.55 blue:0.45 alpha:1.0], YES);
        return;
    }
    SoulSnapSaveCallback *cb = [SoulSnapSaveCallback new];
    cb.button = btn;
    cb.isVideo = YES;
    cb.tempFilePath = tempPath;
    [SnapPendingCallbacks() addObject:cb];
    UISaveVideoAtPathToSavedPhotosAlbum(tempPath, cb, @selector(video:didFinishSavingWithError:contextInfo:), NULL);
}

@interface SoulSnapSaveAction : NSObject
@property (nonatomic, weak) UIViewController *vc;
@end

@implementation SoulSnapSaveAction

- (void)saveTapped:(UIButton *)sender {
    UIViewController *vc = self.vc;
    if (!vc || !sender.enabled) return;

    BOOL isVideo = SnapIsVideoVC(vc);
    if (!isVideo) {
        UIImage *img = SnapExtractPhoto(vc);
        if (!img) {
            SoulLog(@"snap: photo not loaded yet");
            SnapFlashButtonStatus(sender, @"请先点击查看", @"eye", nil, NO);
            return;
        }
        SnapApplyButtonStyle(sender, @"保存中…", nil, nil, NO);
        SoulSnapSaveCallback *cb = [SoulSnapSaveCallback new];
        cb.button = sender;
        cb.isVideo = NO;
        [SnapPendingCallbacks() addObject:cb];
        UIImageWriteToSavedPhotosAlbum(img, cb, @selector(image:didFinishSavingWithError:contextInfo:), NULL);
        return;
    }

    NSURL *localCache = nil;
    NSURL *videoURL = SnapExtractVideoURL(vc, &localCache);
    if (!videoURL) {
        SoulLog(@"snap: video item not ready yet");
        SnapFlashButtonStatus(sender, @"请先点击播放", @"play.fill", nil, YES);
        return;
    }

    SnapApplyButtonStyle(sender, @"保存中…", nil, nil, NO);
    NSString *ext = SnapNormalizedVideoExtension(videoURL);

    if (localCache && localCache.isFileURL) {
        NSString *srcPath = localCache.path;
        __weak UIButton *weakBtn = sender;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSString *tempPath = SnapPrepareTempVideoCopy(srcPath, ext);
            dispatch_async(dispatch_get_main_queue(), ^{
                UIButton *b = weakBtn;
                if (!b || !b.window) {
                    if (tempPath.length > 0) [[NSFileManager defaultManager] removeItemAtPath:tempPath error:nil];
                    return;
                }
                if (tempPath) {
                    SnapSaveLocalVideoAtPath(tempPath, b);
                } else {
                    SoulLog(@"snap: local video copy failed");
                    SnapFlashButtonStatus(b, @"保存失败", @"exclamationmark.circle", [UIColor colorWithRed:1.0 green:0.55 blue:0.45 alpha:1.0], YES);
                }
            });
        });
        return;
    }

    SnapCancelDownloadForVC(vc);
    __weak UIViewController *weakVC = vc;
    __weak UIButton *weakBtn = sender;
    NSURLSessionDownloadTask *task = [[NSURLSession sharedSession] downloadTaskWithURL:videoURL
                                                                     completionHandler:^(NSURL *location, NSURLResponse *response, NSError *error) {
        NSString *tempPath = nil;
        if (!error && location.isFileURL) {
            tempPath = SnapPrepareTempVideoCopy(location.path, ext);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            UIViewController *strongVC = weakVC;
            if (strongVC) {
                objc_setAssociatedObject(strongVC, kSoulSnapDownloadTaskKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            UIButton *b = weakBtn;
            if (!b || !b.window) {
                if (tempPath.length > 0) [[NSFileManager defaultManager] removeItemAtPath:tempPath error:nil];
                return;
            }
            if (error || !tempPath) {
                SoulLog(@"snap: video download failed code=%ld", (long)error.code);
                SnapFlashButtonStatus(b, @"保存失败", @"exclamationmark.circle", [UIColor colorWithRed:1.0 green:0.55 blue:0.45 alpha:1.0], YES);
                return;
            }
            SnapSaveLocalVideoAtPath(tempPath, b);
        });
    }];
    objc_setAssociatedObject(vc, kSoulSnapDownloadTaskKey, task, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [task resume];
}

@end

static void SnapAttachSaveButton(UIViewController *vc) {
    if (!vc || !vc.view) return;
    if ([vc.view viewWithTag:kSoulSnapSaveBtnTag]) return;

    BOOL isVideo = (SnapMediaType(vc) == 2);
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.tag = kSoulSnapSaveBtnTag;
    btn.translatesAutoresizingMaskIntoConstraints = NO;
    btn.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.56];
    btn.layer.cornerRadius = 19.0;
    btn.layer.borderWidth = 0.5;
    btn.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;
    btn.layer.zPosition = 999.0;
    btn.titleLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightMedium];
    btn.contentEdgeInsets = UIEdgeInsetsMake(0, 14, 0, 15);
    btn.imageEdgeInsets = UIEdgeInsetsMake(0, -4, 0, 4);
    SnapResetButtonToIdle(btn, isVideo);

    SoulSnapSaveAction *act = [SoulSnapSaveAction new];
    act.vc = vc;
    objc_setAssociatedObject(btn, @selector(saveTapped:), act, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [btn addTarget:act action:@selector(saveTapped:) forControlEvents:UIControlEventTouchUpInside];

    [vc.view addSubview:btn];
    UILayoutGuide *safe = vc.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [btn.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-18.0],
        [btn.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-26.0],
        [btn.heightAnchor constraintEqualToConstant:38.0],
    ]];
    SoulLog(@"snap: save pill attached isVideo=%d", (int)isVideo);
}

#pragma mark - Preview VC Hooks (SOChatSnapshotPreviewVC)

static void (*gOrigSnapDidTakeScreenshot)(id, SEL);
static void (*gOrigSnapScreenCaptureChanged)(id, SEL);
static void (*gOrigSnapWillResignActive)(id, SEL);
static void (*gOrigSnapViewDidLoad)(id, SEL);
static void (*gOrigSnapViewWillDisappear)(id, SEL, BOOL);
static void (*gSuperSnapViewWillDisappear)(id, SEL, BOOL);
static void (*gOrigSnapVideoCompleted)(id, SEL, id);

static void SoulSnapDidTakeScreenshot(id self, SEL _cmd) {
    if (SoulDef(kSoulSnapUnlock)) {
        SoulLog(@"snap: didTakeScreenshot swallowed");
        return;
    }
    if (gOrigSnapDidTakeScreenshot) gOrigSnapDidTakeScreenshot(self, _cmd);
}

static void SoulSnapScreenCaptureChanged(id self, SEL _cmd) {
    if (SoulDef(kSoulSnapUnlock)) {
        SoulLog(@"snap: screenCaptureStatusChanged swallowed");
        return;
    }
    if (gOrigSnapScreenCaptureChanged) gOrigSnapScreenCaptureChanged(self, _cmd);
}

static void SoulSnapWillResignActive(id self, SEL _cmd) {
    if (SoulDef(kSoulSnapUnlock)) {
        SoulLog(@"snap: willResignActive swallowed");
        return;
    }
    if (gOrigSnapWillResignActive) gOrigSnapWillResignActive(self, _cmd);
}

static void SoulSnapViewDidLoad(id self, SEL _cmd) {
    if (gOrigSnapViewDidLoad) gOrigSnapViewDidLoad(self, _cmd);
    if (!SoulDef(kSoulSnapUnlock)) return;
    if ([self isKindOfClass:[UIViewController class]]) {
        SnapAttachSaveButton((UIViewController *)self);
    }
}

static void SoulSnapViewWillDisappear(id self, SEL _cmd, BOOL animated) {
    if (SoulDef(kSoulSnapUnlock) && [self isKindOfClass:[UIViewController class]]) {
        UIViewController *vc = (UIViewController *)self;
        if (gSuperSnapViewWillDisappear) {
            gSuperSnapViewWillDisappear(self, _cmd, animated);
        }
        SnapCancelDownloadForVC(vc);
        id player = SnapGetObjIvar(vc, "$__lazy_storage_$_videoPlayer");
        if (player) SnapCallVoid0(player, "stop");
        id cdView = SnapGetObjIvar(vc, "$__lazy_storage_$_countDownView");
        if (cdView) SnapInvalidateCountdownTimer(cdView);
        SoulLog(@"snap: skip burn on close and cleanup player/timer");
        return;
    }
    if (gOrigSnapViewWillDisappear) gOrigSnapViewWillDisappear(self, _cmd, animated);
}

static void SoulSnapVideoCompleted(id self, SEL _cmd, id player) {
    if (SoulDef(kSoulSnapUnlock)) {
        id targetPlayer = player ?: SnapGetObjIvar(self, "$__lazy_storage_$_videoPlayer");
        if (targetPlayer) SnapCallVoid0(targetPlayer, "replay");
        SoulLog(@"snap: video completed -> replay");
        return;
    }
    if (gOrigSnapVideoCompleted) gOrigSnapVideoCompleted(self, _cmd, player);
}

#pragma mark - Countdown View Hook (SOSnapshotCountdownView)

static void (*gOrigSnapUpdateCountdown)(id, SEL);

static void SoulSnapUpdateCountdown(id self, SEL _cmd) {
    if (SoulDef(kSoulSnapUnlock)) {
        SnapInvalidateCountdownTimer(self);
        if ([self isKindOfClass:[UIView class]]) {
            ((UIView *)self).hidden = YES;
        }
        if (!objc_getAssociatedObject(self, kSoulSnapCountdownLoggedKey)) {
            objc_setAssociatedObject(self, kSoulSnapCountdownLoggedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            SoulLog(@"snap: countdown paused (multi-view)");
        }
        return;
    }
    if (objc_getAssociatedObject(self, kSoulSnapCountdownLoggedKey)) {
        if ([self isKindOfClass:[UIView class]]) {
            ((UIView *)self).hidden = NO;
        }
        objc_setAssociatedObject(self, kSoulSnapCountdownLoggedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (gOrigSnapUpdateCountdown) gOrigSnapUpdateCountdown(self, _cmd);
}

#pragma mark - Snap Burn Mode Hooks (Chat Burn-After-Reading Mode)

static void (*gOrigSnapScheduleBurn)(id, SEL, id, double, id);
static BOOL (*gOrigSnapShouldBurn)(id, SEL, long);
static void (*gOrigSnapRecallSched)(id, SEL, id, double, id, id);
static void (*gOrigSnapRecallSend)(id, SEL, id, id);

static void SoulHookSnapScheduleBurn(id s, SEL c, id msgId, double delay, id block) {
    if (SoulDef(kSoulSnapUnlock)) {
        SoulLog(@"snap: burn timer canceled");
        return;
    }
    if (gOrigSnapScheduleBurn) gOrigSnapScheduleBurn(s, c, msgId, delay, block);
}

static BOOL SoulHookSnapShouldBurn(id s, SEL c, long scene) {
    if (SoulDef(kSoulSnapUnlock)) return NO;
    return gOrigSnapShouldBurn ? gOrigSnapShouldBurn(s, c, scene) : NO;
}

static void SoulHookSnapRecallSched(id s, SEL c, id msgId, double delay, id reason, id completion) {
    if (SoulDef(kSoulSnapUnlock)) {
        SoulLog(@"snap: burn recall scheduler canceled");
        return;
    }
    if (gOrigSnapRecallSched) gOrigSnapRecallSched(s, c, msgId, delay, reason, completion);
}

static void SoulHookSnapRecallSend(id s, SEL c, id msgId, id uid) {
    if (SoulDef(kSoulSnapUnlock)) {
        SoulLog(@"snap: burn recall IM blocked");
        return;
    }
    if (gOrigSnapRecallSend) gOrigSnapRecallSend(s, c, msgId, uid);
}

#pragma mark - Registration

static BOOL gSnapPreviewHooked = NO;
static BOOL gSnapCountdownHooked = NO;
static BOOL gSnapModeHooked = NO;

static BOOL SoulTryInstallSnapHooks(void) {
    if (!gSnapPreviewHooked) {
        Class cls = objc_getClass("_TtC15SoulPrivateChat23SOChatSnapshotPreviewVC");
        if (!cls) cls = objc_getClass("SOChatSnapshotPreviewVC");
        if (cls) {
            gSnapPreviewHooked = YES;
            SnapInstallMethodHook(cls, NSSelectorFromString(@"didTakeScreenshot"),
                                  (IMP)SoulSnapDidTakeScreenshot, (IMP *)&gOrigSnapDidTakeScreenshot);
            SnapInstallMethodHook(cls, NSSelectorFromString(@"screenCaptureStatusChanged"),
                                  (IMP)SoulSnapScreenCaptureChanged, (IMP *)&gOrigSnapScreenCaptureChanged);
            SnapInstallMethodHook(cls, NSSelectorFromString(@"willResignActive"),
                                  (IMP)SoulSnapWillResignActive, (IMP *)&gOrigSnapWillResignActive);
            SnapInstallMethodHook(cls, NSSelectorFromString(@"viewDidLoad"),
                                  (IMP)SoulSnapViewDidLoad, (IMP *)&gOrigSnapViewDidLoad);
            Class supCls = class_getSuperclass(cls);
            if (supCls) {
                gSuperSnapViewWillDisappear = (void (*)(id, SEL, BOOL))
                    class_getMethodImplementation(supCls, NSSelectorFromString(@"viewWillDisappear:"));
            }
            SnapInstallMethodHook(cls, NSSelectorFromString(@"viewWillDisappear:"),
                                  (IMP)SoulSnapViewWillDisappear, (IMP *)&gOrigSnapViewWillDisappear);
            SnapInstallMethodHook(cls, NSSelectorFromString(@"videoPlayerCurrentDidPlayCompleted:"),
                                  (IMP)SoulSnapVideoCompleted, (IMP *)&gOrigSnapVideoCompleted);
            SoulLog(@"snap: preview hooks installed on %@", NSStringFromClass(cls));
        }
    }

    if (!gSnapCountdownHooked) {
        Class cdCls = objc_getClass("_TtC15SoulPrivateChat23SOSnapshotCountdownView");
        if (!cdCls) cdCls = objc_getClass("SOSnapshotCountdownView");
        if (cdCls) {
            gSnapCountdownHooked = YES;
            SnapInstallMethodHook(cdCls, NSSelectorFromString(@"updateCountdown"),
                                  (IMP)SoulSnapUpdateCountdown, (IMP *)&gOrigSnapUpdateCountdown);
            SoulLog(@"snap: countdown hook installed");
        }
    }

    if (!gSnapModeHooked) {
        Class t = objc_getClass("SOSnapMsgBurnTimer");
        Class m = objc_getClass("SOSnapMsgStateModel");
        Class rs = objc_getClass("SOPCSnapBurnRecallScheduler");
        Class ps = objc_getClass("SOPCMessageSender");
        if (t) {
            SnapInstallMethodHook(t, NSSelectorFromString(@"scheduleBurnForMsgId:delay:burnBlock:"),
                                  (IMP)SoulHookSnapScheduleBurn, (IMP *)&gOrigSnapScheduleBurn);
        }
        if (m) {
            SnapInstallMethodHook(m, NSSelectorFromString(@"shouldBeBurnedForScene:"),
                                  (IMP)SoulHookSnapShouldBurn, (IMP *)&gOrigSnapShouldBurn);
        }
        if (rs) {
            SnapInstallMethodHook(rs, NSSelectorFromString(@"scheduleWithMsgId:delay:reason:completion:"),
                                  (IMP)SoulHookSnapRecallSched, (IMP *)&gOrigSnapRecallSched);
        }
        if (ps) {
            SnapInstallMethodHook(ps, NSSelectorFromString(@"sendSnapBurnRecallIMMessageWithMsgId:to:"),
                                  (IMP)SoulHookSnapRecallSend, (IMP *)&gOrigSnapRecallSend);
        }
        if (t && m && rs && ps) {
            gSnapModeHooked = YES;
            SoulLog(@"snap: burn-mode hooks installed");
        }
    }

    return gSnapPreviewHooked && gSnapCountdownHooked && gSnapModeHooked;
}

static void SoulInstallSnapRetry(int remaining) {
    if (SoulTryInstallSnapHooks()) return;
    if (remaining <= 0) {
        SoulLog(@"snap: partial install preview=%d countdown=%d mode=%d",
                (int)gSnapPreviewHooked, (int)gSnapCountdownHooked, (int)gSnapModeHooked);
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ SoulInstallSnapRetry(remaining - 1); });
}

void SoulInstallSnapUnlockHooks(void) {
    SoulInstallSnapRetry(20);
}
