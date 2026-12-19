//
//  SystemNoticeLayoutFix.m
//  修复 SOUL 6.17.0 新版消息列表系统通知行（SoulSystemNoticeCell）副标题错位问题。
//
//  根因：_TtC12SoulChatList20SoulSystemNoticeCell::calculateLayout 使用
//  maxHeight = DBL_MAX 调用 calculateAttributedTextSize / calculateTextSize，
//  并对返回的 height 仅做 max(20.0, height) 而无单行上限。
//  当通知文案包含换行符（如运营推送「【...】\n...」）或富文本折行时，
//  测得高度会膨胀为多行高度（~40pt），而 contentLabel 默认 numberOfLines = 1
//  会在过高的 frame 内垂直居中绘制单行文字，导致副标题下沉约 10pt、低于右侧红点并紧贴底部分割线。
//

#import "SystemNoticeLayoutFix.h"
#import "../Core/Logger.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#include <math.h>

static CGSize (*gOrigNoticeCalcAttrSize)(id, SEL, NSAttributedString *, CGFloat, CGFloat);
static CGSize (*gOrigNoticeCalcTextSize)(id, SEL, NSString *, UIFont *, CGFloat, CGFloat);
static BOOL gSysNoticeFixInstalled = NO;

static void SoulInstallSysNoticeHook(Class cls, SEL sel, IMP newImp, IMP *orig) {
    if (!cls || !sel || !newImp) return;
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    if (method_getImplementation(m) == newImp) return;
    if (orig) *orig = method_getImplementation(m);
    if (!class_addMethod(cls, sel, newImp, method_getTypeEncoding(m))) {
        method_setImplementation(m, newImp);
    }
}

static CGFloat SoulSingleLineHeightCap(UIFont *font) {
    CGFloat cap = (font && font.lineHeight > 0.0) ? ceil(font.lineHeight) : 20.0;
    if (cap < 20.0) cap = 20.0;
    return cap;
}

static CGSize SoulHookNoticeCalcAttrSize(id self, SEL _cmd, NSAttributedString *attr,
                                         CGFloat maxWidth, CGFloat maxHeight) {
    CGSize sz = gOrigNoticeCalcAttrSize
        ? gOrigNoticeCalcAttrSize(self, _cmd, attr, maxWidth, maxHeight)
        : CGSizeZero;
    if (maxHeight > 100.0 && sz.height > 0.0) {
        UIFont *font = nil;
        if ([attr isKindOfClass:[NSAttributedString class]] && attr.length > 0) {
            font = [attr attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL];
        }
        CGFloat cap = SoulSingleLineHeightCap(font);
        if (sz.height > cap) {
            SoulLog(@"sysnotice: clamp attr height %.1f -> %.1f (w=%.1f)", sz.height, cap, sz.width);
            sz.height = cap;
        }
    }
    return sz;
}

static CGSize SoulHookNoticeCalcTextSize(id self, SEL _cmd, NSString *text, UIFont *font,
                                         CGFloat maxWidth, CGFloat maxHeight) {
    CGSize sz = gOrigNoticeCalcTextSize
        ? gOrigNoticeCalcTextSize(self, _cmd, text, font, maxWidth, maxHeight)
        : CGSizeZero;
    if (maxHeight > 100.0 && sz.height > 0.0) {
        CGFloat cap = SoulSingleLineHeightCap(font);
        if (sz.height > cap) {
            SoulLog(@"sysnotice: clamp text height %.1f -> %.1f (w=%.1f)", sz.height, cap, sz.width);
            sz.height = cap;
        }
    }
    return sz;
}

static BOOL SoulTryInstallSystemNoticeFix(void) {
    if (gSysNoticeFixInstalled) return YES;
    Class cls = objc_getClass("_TtC12SoulChatList20SoulSystemNoticeCell");
    if (!cls) return NO;

    SEL attrSel = NSSelectorFromString(@"calculateAttributedTextSizeWithAttributedText:maxWidth:maxHeight:");
    SEL textSel = NSSelectorFromString(@"calculateTextSizeWithText:font:maxWidth:maxHeight:");
    SoulInstallSysNoticeHook(cls, attrSel, (IMP)SoulHookNoticeCalcAttrSize, (IMP *)&gOrigNoticeCalcAttrSize);
    SoulInstallSysNoticeHook(cls, textSel, (IMP)SoulHookNoticeCalcTextSize, (IMP *)&gOrigNoticeCalcTextSize);

    if (gOrigNoticeCalcAttrSize || gOrigNoticeCalcTextSize) {
        gSysNoticeFixInstalled = YES;
        SoulLog(@"sysnotice: layout fix installed (attr=%d text=%d)",
                (int)(gOrigNoticeCalcAttrSize != NULL),
                (int)(gOrigNoticeCalcTextSize != NULL));
        return YES;
    }
    return NO;
}

static void SoulInstallSystemNoticeFixRetry(int left) {
    if (SoulTryInstallSystemNoticeFix() || left <= 0) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        SoulInstallSystemNoticeFixRetry(left - 1);
    });
}

void SoulInstallSystemNoticeLayoutFixHooks(void) {
    SoulInstallSystemNoticeFixRetry(20);
}
