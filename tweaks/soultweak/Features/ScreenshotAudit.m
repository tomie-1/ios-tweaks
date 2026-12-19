#import "ScreenshotAudit.h"
#import "../Core/Config.h"
#import "../Core/Logger.h"
#import <objc/runtime.h>

static void (*gOrigHandleScreenshot)(id, SEL);
static void (*gOrigPresentPendingAudit)(id, SEL);

static void HookHandleScreenshot(id self, SEL _cmd) {
    if (SoulDef(kSoulBlockScreenshotAudit)) {
        SoulLog(@"screenshot-audit: handleScreenshot suppressed");
        return;
    }
    if (gOrigHandleScreenshot) gOrigHandleScreenshot(self, _cmd);
}

static void HookPresentPendingAudit(id self, SEL _cmd) {
    if (SoulDef(kSoulBlockScreenshotAudit)) {
        SoulLog(@"screenshot-audit: presentPendingAudit suppressed");
        return;
    }
    if (gOrigPresentPendingAudit) gOrigPresentPendingAudit(self, _cmd);
}

static void InstallAuditMethod(Class cls, SEL sel, IMP newImp, IMP *orig) {
    Method m = class_getInstanceMethod(cls, sel);
    if (!m || method_getImplementation(m) == newImp) return;
    if (orig) *orig = method_getImplementation(m);
    if (!class_addMethod(cls, sel, newImp, method_getTypeEncoding(m))) {
        method_setImplementation(m, newImp);
    }
}

static BOOL gScreenshotAuditDone = NO;
BOOL SoulInstallScreenshotAuditHooks(void) {
    if (gScreenshotAuditDone) return YES;
    Class cls = objc_getClass("_TtC15SoulPrivateChat26SOPCScreenshotAuditManager");
    if (!cls) return NO;
    InstallAuditMethod(cls, NSSelectorFromString(@"handleScreenshot"),
                       (IMP)HookHandleScreenshot, (IMP *)&gOrigHandleScreenshot);
    InstallAuditMethod(cls, NSSelectorFromString(@"presentPendingAuditIfPossible"),
                       (IMP)HookPresentPendingAudit, (IMP *)&gOrigPresentPendingAudit);
    if (!gOrigHandleScreenshot && !gOrigPresentPendingAudit) return NO;
    gScreenshotAuditDone = YES;
    SoulLog(@"screenshot-audit: hooks installed");
    return YES;
}
