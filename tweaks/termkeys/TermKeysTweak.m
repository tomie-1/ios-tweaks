//
//  TermKeysTweak.m — 给终端类 App 增补 Shift、Ctrl、NL 和 F1–F12。
//
//  系统键盘没有 Shift/Ctrl 和 F 键，键盘扩展也无法向宿主传递硬件修饰键状态。
//  所以插件自己画一条键栏，按键不走文本插入，而是调用终端自己的按键入口
//  （取不到入口时退回 xterm 序列）。插件由 TrollFools 或 MobileSubstrate
//  注入宿主进程。
//
//  键栏是浮层：两行，贴在键盘上方，不并入宿主的 inputAccessoryView。
//  附件栏一旦变高，键盘总高度随之变化，而 iOS 15 的键盘避让会把整窗内容
//  上顶，终端首行被推到状态栏下面。浮层不改键盘高度；终端需要让出的空间由
//  根视图的 additionalSafeAreaInsets 声明，只在键盘事件里设一次，不在任何
//  布局回调里改 frame。
//
//  宿主自带的附件栏保持原样，只在其上挂一个手势，让 Shift/Ctrl 也能修饰它
//  自己的按键（见「让修饰键也能修饰 App 自带栏的按键」）。
//
//  运行时开关（`defaults write <bundle-id> <key> ...`）：
//    TermKeys.diag -bool NO   关掉 Documents/termkeys-diag.log 诊断日志
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <dlfcn.h>
#include <math.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const CGFloat TKRowHeight = 40.0;
static const CGFloat TKRowGap = 4.0;
static const CGFloat TKBarPadding = 4.0;
// 两行固定：上面 F1–F12，下面 Shift/Ctrl/NL/方向键。高度不随状态变化。
static const CGFloat TKBarHeight = TKRowHeight * 2 + TKRowGap + TKBarPadding * 2;
static const CGFloat TKButtonSize = 34.0;
// 间距取 5：下排同时放了两个 56pt 修饰键（Shift、Ctrl）。按 7pt 间距算，
// 整排宽度会超过 320pt 窄屏的可视宽度，5pt 让下排在 320pt 上也能完整排下。
static const CGFloat TKButtonSpacing = 5.0;

#pragma mark - 诊断日志

static NSString *const TKDiagKey = @"TermKeys.diag";

// 诊断默认关闭：日志只服务于排查，日常运行不该在宿主容器的 Documents 里
// 留文件。需要时用
//   defaults write <bundle-id> TermKeys.diag -bool YES
// 打开，排查完再关掉并删除日志。
static BOOL TKDiagEnabled(void) {
    NSNumber *value = [NSUserDefaults.standardUserDefaults objectForKey:TKDiagKey];
    return value ? value.boolValue : NO;
}

static NSString *TKDiagPath(void) {
    NSString *documents =
        NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    return documents ? [documents stringByAppendingPathComponent:@"termkeys-diag.log"] : nil;
}

static void TKDiag(NSString *format, ...) {
    if (!TKDiagEnabled()) {
        return;
    }
    NSString *path = TKDiagPath();
    if (!path) {
        return;
    }
    NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil];
    if (attributes.fileSize > 256 * 1024) {
        [NSFileManager.defaultManager removeItemAtPath:path error:nil];
    }
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSString *line = [NSString stringWithFormat:@"%.3f %@\n",
                      NSProcessInfo.processInfo.systemUptime, message];
    NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:path];
    if (!handle) {
        [line writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
        return;
    }
    @try {
        [handle seekToEndOfFile];
        [handle writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
        [handle closeFile];
    } @catch (__unused NSException *exception) {
    }
}

#pragma mark - 宿主窗口与当前输入

static UIResponder *TKFindFirstResponder(UIView *view) {
    if (view.isFirstResponder) {
        return view;
    }
    for (UIView *subview in view.subviews) {
        UIResponder *found = TKFindFirstResponder(subview);
        if (found) {
            return found;
        }
    }
    return nil;
}

static BOOL TKIsKeyboardWindow(UIWindow *window) {
    NSString *name = NSStringFromClass(window.class);
    return [name containsString:@"Keyboard"] || [name containsString:@"TextEffects"];
}

static UIWindow *TKHostWindow(void) {
    UIWindow *firstVisible = nil;
    for (UIWindow *window in UIApplication.sharedApplication.windows) {
        if (TKIsKeyboardWindow(window)) {
            continue;
        }
        if (window.isKeyWindow && window.rootViewController) {
            return window;
        }
        if (!firstVisible && !window.hidden && window.rootViewController) {
            firstVisible = window;
        }
    }
    return firstVisible;
}

static UIResponder *TKCurrentInput(void) {
    for (UIWindow *window in UIApplication.sharedApplication.windows) {
        UIResponder *responder = TKFindFirstResponder(window);
        if ([responder respondsToSelector:@selector(insertText:)]) {
            return responder;
        }
    }
    return nil;
}

static UIControl *TKFindControl(UIView *view, NSString *accessibilityLabel) {
    if ([view isKindOfClass:UIControl.class] &&
        [view.accessibilityLabel isEqualToString:accessibilityLabel]) {
        return (UIControl *)view;
    }
    for (UIView *subview in view.subviews) {
        UIControl *found = TKFindControl(subview, accessibilityLabel);
        if (found) {
            return found;
        }
    }
    return nil;
}

#pragma mark - Ghostty 原生按键入口
//
// `UITerminalView.sendKey(_:modifiers:)` 的 `key` 参数是 Swift 枚举
// `TerminalKey`，不是 HID 用法码，所以要传该枚举的 case 序号。下面的值
// 对应 libghostty-spm `TerminalKey.swift` 的声明顺序；上游增删 case 时
// 这些数字会失准，症状是按键变成别的键、F 键被拆成 ESC。
//
// 这是 Swift 方法，调用约定与 C 不同：self 在 x20，key 在 w0，modifiers
// 在 w1。直接按 C 参数调用会走错寄存器，所以下面用一段裸汇编转发。

enum {
    TKKeyJ = 28,
    TKKeyTab = 63,
    TKKeyDown = 74,
    TKKeyLeft = 75,
    TKKeyRight = 76,
    TKKeyUp = 77,
    TKKeyEscape = 119,
    TKKeyF1 = 120, // F 键连续排列，F12 = 131
};
// 原生 sendKey 的修饰键位。xterm 序列的修饰参数编码不同（见
// TKXtermModifierParameter），两套值不要混用。

enum {
    TKModifierShift = 1u << 0,
    TKModifierCtrl = 1u << 1,
};

typedef bool (*TKSwiftSendKeyFn)(void);

__attribute__((naked))
static bool TKCallSwiftSendKey(id view, uint8_t key, uint32_t modifiers, TKSwiftSendKeyFn function) {
    __asm__ volatile(
        "stp x29, x30, [sp, #-16]!\n"
        "stp x19, x20, [sp, #-16]!\n"
        "mov x19, x3\n"
        "mov x20, x0\n"
        "mov w0, w1\n"
        "mov w1, w2\n"
        "blr x19\n"
        "ldp x19, x20, [sp], #16\n"
        "ldp x29, x30, [sp], #16\n"
        "ret\n"
    );
}

static TKSwiftSendKeyFn TKSwiftSendKeyFunction(void) {
    static TKSwiftSendKeyFn function;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        const char *name =
            "$s15GhosttyTerminal14UITerminalViewC7sendKey_9modifiersSbAA0bF0O_AA0B14InputModifiersVtF";
        function = (TKSwiftSendKeyFn)dlsym(RTLD_DEFAULT, name);
        if (!function) {
            char underscored[256];
            snprintf(underscored, sizeof(underscored), "_%s", name);
            function = (TKSwiftSendKeyFn)dlsym(RTLD_DEFAULT, underscored);
        }
    });
    return function;
}

static Class TKTerminalClass(void) {
    static Class terminalClass;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        terminalClass = NSClassFromString(@"GhosttyTerminal.UITerminalView");
    });
    return terminalClass;
}

static BOOL TKIsTerminalView(UIResponder *responder) {
    // iGhostVT 的焦点类是 LockableTerminalView（UITerminalView 的子类），
    // 按继承关系匹配，才能走原生按键分支。
    Class terminalClass = TKTerminalClass();
    return responder && terminalClass && [responder isKindOfClass:terminalClass];
}

static BOOL TKSendNativeKeyToResponder(UIResponder *input, uint8_t key, uint32_t modifiers) {
    if (!TKIsTerminalView(input)) {
        return NO;
    }
    TKSwiftSendKeyFn function = TKSwiftSendKeyFunction();
    if (!function) {
        return NO;
    }
    return TKCallSwiftSendKey(input, key, modifiers, function) ? YES : NO;
}

static BOOL TKTryNativeKey(uint8_t key, uint32_t modifiers) {
    return TKSendNativeKeyToResponder(TKCurrentInput(), key, modifiers);
}

static BOOL TKInsertingSyntheticText;

static void TKInsertText(NSString *text) {
    if (text.length == 0) {
        return;
    }
    UIResponder *input = TKCurrentInput();
    SEL insert = @selector(insertText:);
    if (input && [input respondsToSelector:insert]) {
        TKInsertingSyntheticText = YES;
        ((void (*)(id, SEL, NSString *))objc_msgSend)(input, insert, text);
        TKInsertingSyntheticText = NO;
    }
}

// 定义在「修饰键粘滞状态」一节，这里先用前置声明。
static unsigned TKXtermModifierParameter(uint32_t modifiers);

static NSString *TKFunctionKey(NSInteger number, uint32_t modifiers) {
    static NSString *const fkeys[] = {
        @"", @"\x1bOP", @"\x1bOQ", @"\x1bOR", @"\x1bOS",
        @"\x1b[15~", @"\x1b[17~", @"\x1b[18~", @"\x1b[19~",
        @"\x1b[20~", @"\x1b[21~", @"\x1b[23~", @"\x1b[24~",
    };
    // F5–F12 的 CSI 终止数字，按下标对应 F 键序号。
    static const unsigned fkeyCodes[] = {
        0, 0, 0, 0, 0, 15, 17, 18, 19, 20, 21, 23, 24,
    };

    if (number < 1 || number > 12) {
        return @"";
    }
    unsigned parameter = TKXtermModifierParameter(modifiers);
    if (number <= 4) {
        if (parameter == 1) {
            return fkeys[number];
        }
        unichar final = (unichar)('P' + number - 1);
        return [NSString stringWithFormat:@"\x1b[1;%u%C", parameter, final];
    }
    if (parameter == 1) {
        return fkeys[number];
    }
    return [NSString stringWithFormat:@"\x1b[%u;%u~", fkeyCodes[number], parameter];
}

#pragma mark - 修饰键粘滞状态
//
// Shift 和 Ctrl 共用同一套状态机：单击一次生效，0.3 秒内再点一次锁定，
// 再点解除（与自带栏的 Ctrl/Alt/Cmd 同一节奏）。两个修饰键各自独立，
// 可以同时生效，按键发送时按位叠加。

typedef NS_ENUM(NSInteger, TKModifierKind) {
    TKModifierKindShift,
    TKModifierKindCtrl,
};

typedef NS_ENUM(NSInteger, TKModifierState) {
    TKModifierStateInactive,
    TKModifierStateArmed,
    TKModifierStateLocked,
};

@interface TKModifierController : NSObject
@property(nonatomic, assign) TKModifierKind kind;
@property(nonatomic, assign) TKModifierState state;
@property(nonatomic, strong) NSDate *lastTapDate;
@property(nonatomic, copy) void (^onChange)(void);
+ (instancetype)sharedForKind:(TKModifierKind)kind;
- (void)toggle;
- (BOOL)consume;
- (BOOL)isActive;
- (BOOL)isLocked;
@end

@implementation TKModifierController

+ (instancetype)sharedForKind:(TKModifierKind)kind {
    if (kind < TKModifierKindShift || kind > TKModifierKindCtrl) {
        return nil;
    }
    static TKModifierController *controllers[TKModifierKindCtrl + 1];
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        TKModifierController *shift = [[TKModifierController alloc] init];
        shift.kind = TKModifierKindShift;
        controllers[TKModifierKindShift] = shift;
        TKModifierController *ctrl = [[TKModifierController alloc] init];
        ctrl.kind = TKModifierKindCtrl;
        controllers[TKModifierKindCtrl] = ctrl;
    });
    return controllers[kind];
}

- (void)toggle {
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    if (self.state == TKModifierStateInactive) {
        self.state = TKModifierStateArmed;
    } else if (self.state == TKModifierStateArmed && self.lastTapDate &&
               now - self.lastTapDate.timeIntervalSince1970 < 0.3) {
        self.state = TKModifierStateLocked;
    } else {
        self.state = TKModifierStateInactive;
    }
    self.lastTapDate = [NSDate date];
    if (self.onChange) {
        self.onChange();
    }
}

- (BOOL)consume {
    if (self.state == TKModifierStateLocked) {
        return YES;
    }
    if (self.state == TKModifierStateArmed) {
        self.state = TKModifierStateInactive;
        if (self.onChange) {
            self.onChange();
        }
        return YES;
    }
    return NO;
}

- (BOOL)isActive {
    return self.state != TKModifierStateInactive;
}

- (BOOL)isLocked {
    return self.state == TKModifierStateLocked;
}

@end

// 取出当前生效的修饰键并消费。锁定状态不清除，单次生效的清除并刷新键面。
static uint32_t TKConsumeModifiers(void) {
    uint32_t modifiers = 0;
    if ([[TKModifierController sharedForKind:TKModifierKindShift] consume]) {
        modifiers |= TKModifierShift;
    }
    if ([[TKModifierController sharedForKind:TKModifierKindCtrl] consume]) {
        modifiers |= TKModifierCtrl;
    }
    return modifiers;
}

// 把系统键盘送来的单个 ASCII 字符映射回 US 布局的物理键。
// Ctrl 必须经过 Ghostty 的按键编码器才能得到真正的控制字符；把文本直接
// insertText 进去只会得到普通字母。这里的序号就是 TerminalKey 的声明顺序。
static BOOL TKTerminalKeyForTypedCharacter(unichar ch,
                                            uint8_t *key,
                                            uint32_t *extraModifiers) {
    *extraModifiers = 0;
    if (ch >= 'a' && ch <= 'z') {
        *key = (uint8_t)(19 + (ch - 'a'));
        return YES;
    }
    if (ch >= 'A' && ch <= 'Z') {
        *key = (uint8_t)(19 + (ch - 'A'));
        *extraModifiers = TKModifierShift;
        return YES;
    }
    if (ch >= '0' && ch <= '9') {
        *key = (uint8_t)(5 + (ch - '0'));
        return YES;
    }
    switch (ch) {
        case '`': *key = 0; return YES;
        case '~': *key = 0; *extraModifiers = TKModifierShift; return YES;
        case '\\': *key = 1; return YES;
        case '|': *key = 1; *extraModifiers = TKModifierShift; return YES;
        case '[': *key = 2; return YES;
        case '{': *key = 2; *extraModifiers = TKModifierShift; return YES;
        case ']': *key = 3; return YES;
        case '}': *key = 3; *extraModifiers = TKModifierShift; return YES;
        case ',': *key = 4; return YES;
        case '<': *key = 4; *extraModifiers = TKModifierShift; return YES;
        case ')': *key = 5; *extraModifiers = TKModifierShift; return YES;
        case '!': *key = 6; *extraModifiers = TKModifierShift; return YES;
        case '@': *key = 7; *extraModifiers = TKModifierShift; return YES;
        case '#': *key = 8; *extraModifiers = TKModifierShift; return YES;
        case '$': *key = 9; *extraModifiers = TKModifierShift; return YES;
        case '%': *key = 10; *extraModifiers = TKModifierShift; return YES;
        case '^': *key = 11; *extraModifiers = TKModifierShift; return YES;
        case '&': *key = 12; *extraModifiers = TKModifierShift; return YES;
        case '*': *key = 13; *extraModifiers = TKModifierShift; return YES;
        case '(': *key = 14; *extraModifiers = TKModifierShift; return YES;
        case '=': *key = 15; return YES;
        case '+': *key = 15; *extraModifiers = TKModifierShift; return YES;
        case '-': *key = 45; return YES;
        case '_': *key = 45; *extraModifiers = TKModifierShift; return YES;
        case '.': *key = 46; return YES;
        case '>': *key = 46; *extraModifiers = TKModifierShift; return YES;
        case '\'': *key = 47; return YES;
        case '"': *key = 47; *extraModifiers = TKModifierShift; return YES;
        case ';': *key = 48; return YES;
        case ':': *key = 48; *extraModifiers = TKModifierShift; return YES;
        case '/': *key = 49; return YES;
        case '?': *key = 49; *extraModifiers = TKModifierShift; return YES;
        case ' ': *key = 62; return YES;
        case '\t': *key = 63; return YES;
        case '\n':
        case '\r': *key = 57; return YES;
        default: return NO;
    }
}

typedef void (*TKInsertTextFn)(id, SEL, NSString *);
static TKInsertTextFn TKOriginalInsertText;

static void TKInsertTextReplacement(id self, SEL command, NSString *text) {
    // 只接管 Ctrl 生效时的单个字符输入；粘贴、联想文本和输入法预编辑
    // 保持原路径。Shift 单独使用时仍由系统键盘自己处理。
    if (!TKInsertingSyntheticText && text.length == 1 &&
        [[TKModifierController sharedForKind:TKModifierKindCtrl] isActive]) {
        uint8_t key = 0;
        uint32_t extraModifiers = 0;
        if (TKTerminalKeyForTypedCharacter([text characterAtIndex:0], &key, &extraModifiers)) {
            uint32_t modifiers = TKConsumeModifiers() | extraModifiers;
            if (TKSendNativeKeyToResponder((UIResponder *)self, key, modifiers)) {
                TKDiag(@"typed key=%u mods=%u", key, modifiers);
                return;
            }
        }
    }
    if (TKOriginalInsertText) {
        TKOriginalInsertText(self, command, text);
    }
}

static BOOL TKAnyModifierActive(void) {
    return [[TKModifierController sharedForKind:TKModifierKindShift] isActive] ||
           [[TKModifierController sharedForKind:TKModifierKindCtrl] isActive];
}

// xterm 修饰参数：1 + Shift×1 + Alt×2 + Ctrl×4。这里只用到 Shift 和 Ctrl。
static unsigned TKXtermModifierParameter(uint32_t modifiers) {
    unsigned parameter = 1;
    if (modifiers & TKModifierShift) {
        parameter += 1;
    }
    if (modifiers & TKModifierCtrl) {
        parameter += 4;
    }
    return parameter;
}

#pragma mark - 按键发送

static void TKSendArrow(unichar final) {
    uint32_t modifiers = TKConsumeModifiers();
    uint8_t nativeKey = 0;
    switch (final) {
        case 'A': nativeKey = TKKeyUp; break;
        case 'B': nativeKey = TKKeyDown; break;
        case 'C': nativeKey = TKKeyRight; break;
        case 'D': nativeKey = TKKeyLeft; break;
        default: break;
    }
    if (nativeKey && TKTryNativeKey(nativeKey, modifiers)) {
        return;
    }
    unsigned parameter = TKXtermModifierParameter(modifiers);
    if (parameter > 1) {
        TKInsertText([NSString stringWithFormat:@"\x1b[1;%u%C", parameter, final]);
    } else {
        TKInsertText([NSString stringWithFormat:@"\x1b[%C", final]);
    }
}

static void TKSendFunctionKey(NSInteger number) {
    uint32_t modifiers = TKConsumeModifiers();
    uint8_t nativeKey = (uint8_t)(TKKeyF1 + number - 1);
    if (TKTryNativeKey(nativeKey, modifiers)) {
        return;
    }
    TKInsertText(TKFunctionKey(number, modifiers));
}

// NL：终端层的换行。裸 LF 会被软件键盘路由成回车直接提交，所以走 Ctrl+J；
// 拿不到原生入口时借用 App 自带键栏的 Ctrl 键，最后才用括号粘贴兜底。
static void TKSendNewline(void) {
    if (TKTryNativeKey(TKKeyJ, TKModifierCtrl)) {
        return;
    }
    UIWindow *window = TKHostWindow();
    UIControl *control = window ? TKFindControl((UIView *)window, @"Control") : nil;
    if (control && control.isEnabled) {
        [control sendActionsForControlEvents:UIControlEventTouchUpInside];
        TKInsertText(@"j");
        return;
    }
    TKInsertText(@"\x1b[200~\n\x1b[201~");
}

#pragma mark - 按键外观

// 键栏的尺寸规则：按钮一律等宽等高，图标一律落在同样大小的正方形里。
// 这两条必须成对成立——按钮宽度不一致，整排圆圈起点就错位；只统一字号
// 而不统一墨迹尺寸，粗的符号看着比细的大一圈。
static const CGFloat TKKeyWidth = 40.0;
static const CGFloat TKGlyphSize = 15.0;

// Shift、Ctrl 用文字键面，五个字符在 TKKeyWidth 里排不下，单独放宽。
static const CGFloat TKModifierKeyWidth = 56.0;

// SF Symbol 各自带有不同的边界框：`arrow.up` 窄而高，`arrow.left` 宽而扁。
// 按同一字号渲染出来墨迹差别明显，所以这里先取图、再按长边
// 等比缩放，让每个图标的外接尺寸都等于 TKGlyphSize。短边保持原比例，
// 箭头不会被拉变形。
static UIImage *TKSymbolImage(NSString *name) {
    UIImageConfiguration *configuration = [UIImageSymbolConfiguration
        configurationWithPointSize:TKGlyphSize * 1.4
                            weight:UIImageSymbolWeightSemibold];
    UIImage *image = [UIImage systemImageNamed:name withConfiguration:configuration];
    if (!image) {
        return nil;
    }
    CGSize source = image.size;
    if (source.width <= 0 || source.height <= 0) {
        return image;
    }
    CGFloat scale = TKGlyphSize / MAX(source.width, source.height);
    CGSize target = CGSizeMake(source.width * scale, source.height * scale);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.opaque = NO;
    format.scale = 0;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:target format:format];
    UIImage *scaled = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [image drawInRect:CGRectMake(0, 0, target.width, target.height)];
    }];
    return [scaled imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

static UIFont *TKKeyFont(void) {
    return [UIFont monospacedSystemFontOfSize:12.0 weight:UIFontWeightSemibold];
}

static UIFont *TKArrowFont(void) {
    return [UIFont monospacedSystemFontOfSize:15.0 weight:UIFontWeightSemibold];
}

// 修饰键键面比别的键多几个字符，靠加宽键位容纳，字号与其它文字键保持一致。
static UIFont *TKModifierFont(void) {
    return [UIFont monospacedSystemFontOfSize:12.0 weight:UIFontWeightSemibold];
}

@interface TKKeyButton : UIButton
@property(nonatomic, copy) void (^onTap)(void);
@property(nonatomic, copy) void (^onRepeat)(void);
@property(nonatomic, strong) NSTimer *repeatTimer;
@end

@implementation TKKeyButton

- (instancetype)initWithTitle:(NSString *)title width:(CGFloat)width font:(UIFont *)font {
    self = [super initWithFrame:CGRectZero];
    if (!self) {
        return nil;
    }
    self.translatesAutoresizingMaskIntoConstraints = NO;
    [self setTitle:title forState:UIControlStateNormal];
    self.titleLabel.font = font;
    [self setTitleColor:UIColor.labelColor forState:UIControlStateNormal];
    self.backgroundColor = UIColor.tertiarySystemFillColor;
    self.layer.cornerRadius = TKButtonSize * 0.5;
    self.layer.masksToBounds = YES;
    self.accessibilityLabel = title;
    [self.widthAnchor constraintEqualToConstant:width].active = YES;
    [self.heightAnchor constraintEqualToConstant:TKButtonSize].active = YES;
    [self addTarget:self action:@selector(tk_handleTap) forControlEvents:UIControlEventTouchUpInside];
    return self;
}

- (void)tk_handleTap {
    if (self.onTap) {
        self.onTap();
    }
}

- (void)tk_enableRepeat {
    UILongPressGestureRecognizer *longPress =
        [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(tk_handleLongPress:)];
    longPress.minimumPressDuration = 0.35;
    longPress.cancelsTouchesInView = YES;
    [self addGestureRecognizer:longPress];
}

- (void)tk_handleLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateBegan) {
        [self tk_stopRepeat];
        if (self.onRepeat) {
            self.onRepeat();
        }
        __weak typeof(self) weakSelf = self;
        self.repeatTimer = [NSTimer timerWithTimeInterval:0.075 repeats:YES block:^(__unused NSTimer *timer) {
            if (weakSelf.onRepeat) {
                weakSelf.onRepeat();
            }
        }];
        [NSRunLoop.mainRunLoop addTimer:self.repeatTimer forMode:NSRunLoopCommonModes];
    } else if (gesture.state != UIGestureRecognizerStatePossible) {
        [self tk_stopRepeat];
    }
}

- (void)tk_stopRepeat {
    [self.repeatTimer invalidate];
    self.repeatTimer = nil;
}

- (void)dealloc {
    [_repeatTimer invalidate];
}

@end

static TKKeyButton *TKMakeButton(NSString *title, CGFloat width, UIFont *font) {
    return [[TKKeyButton alloc] initWithTitle:title width:width font:font];
}

// 键面用文字而不是 ⇧/^ 图标：iOS 的 shift 符号和 Caps Lock 几乎一样，
// 键栏上又没有大写键可对照，很容易被读成「大写锁定」。直接写 Shift、Ctrl 没有歧义。
//
// "Shift"/"Ctrl" 在 40pt 圆钮里排不下（等宽 12pt 时约需 36pt 文本宽，
// 圆钮内可用不到 30pt），所以这个键比别的宽一档，而不是缩字号——缩到
// 放得下会比相邻按键明显小一圈。
static TKKeyButton *TKMakeModifierButton(TKModifierKind kind,
                                         NSString *title,
                                         CGFloat width) {
    TKKeyButton *button = TKMakeButton(title, MAX(width, TKModifierKeyWidth), TKModifierFont());
    button.accessibilityLabel = title;
    button.accessibilityHint = @"单击一次生效，双击锁定";

    // 锁定徽标：锁定时出现在右上角的小白点。尺寸随图标走——图标只有
    // 15pt 时，过大的点会盖住键面。
    UIView *dot = [[UIView alloc] initWithFrame:CGRectZero];
    dot.translatesAutoresizingMaskIntoConstraints = NO;
    dot.userInteractionEnabled = NO;
    dot.backgroundColor = UIColor.whiteColor;
    dot.layer.cornerRadius = 2.0;
    dot.hidden = YES;
    [button addSubview:dot];
    [NSLayoutConstraint activateConstraints:@[
        [dot.widthAnchor constraintEqualToConstant:4.0],
        [dot.heightAnchor constraintEqualToConstant:4.0],
        [dot.trailingAnchor constraintEqualToAnchor:button.trailingAnchor constant:-7.0],
        [dot.topAnchor constraintEqualToAnchor:button.topAnchor constant:7.0],
    ]];

    TKModifierController *controller = [TKModifierController sharedForKind:kind];
    __weak TKKeyButton *weakButton = button;
    __weak UIView *weakDot = dot;
    button.onTap = ^{
        [controller toggle];
    };
    void (^refresh)(void) = ^{
        TKKeyButton *target = weakButton;
        UIView *badge = weakDot;
        if (!target) {
            return;
        }
        // 三态要一眼分得开：灰底深字 → 浅蓝底蓝字 → 实心蓝底白字 + 白点。
        // tintColor 只对图片生效，文字键面必须改标题色。
        TKModifierState state = controller.state;
        BOOL active = state != TKModifierStateInactive;
        BOOL locked = state == TKModifierStateLocked;
        target.backgroundColor =
            locked ? UIColor.systemBlueColor
                   : (active ? [UIColor.systemBlueColor colorWithAlphaComponent:0.18]
                             : UIColor.tertiarySystemFillColor);
        [target setTitleColor:(locked ? UIColor.whiteColor
                              : (active ? UIColor.systemBlueColor : UIColor.labelColor))
                     forState:UIControlStateNormal];
        badge.hidden = !locked;
    };
    refresh();
    // 单例持有回调；用弱引用让它随按键一起释放。
    controller.onChange = refresh;
    return button;
}

static TKKeyButton *TKMakeShiftButton(CGFloat width) {
    return TKMakeModifierButton(TKModifierKindShift, @"Shift", width);
}

static TKKeyButton *TKMakeCtrlButton(CGFloat width) {
    return TKMakeModifierButton(TKModifierKindCtrl, @"Ctrl", width);
}

#pragma mark - 键栏

@interface TKBarView : UIView
@end

@implementation TKBarView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) {
        return nil;
    }

    self.backgroundColor = UIColor.clearColor;
    self.layer.cornerRadius = 14.0;
    self.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    self.layer.shadowColor = UIColor.blackColor.CGColor;
    self.layer.shadowOpacity = 0.18;
    self.layer.shadowRadius = 8.0;
    self.layer.shadowOffset = CGSizeMake(0, -2);

    UIVisualEffectView *backdrop = [[UIVisualEffectView alloc]
        initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterial]];
    backdrop.translatesAutoresizingMaskIntoConstraints = NO;
    backdrop.layer.cornerRadius = 14.0;
    backdrop.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    backdrop.clipsToBounds = YES;
    [self addSubview:backdrop];

    // 下面这行：Shift、Ctrl、NL 靠左，方向键靠右。布局固定，但照样允许横向拖动
    // ——内容宽度等于可视宽度，所以拖到头会回弹，不会有内容滚出屏幕。这是
    // 手感，不是滚动。
    UIScrollView *topScroll = [[UIScrollView alloc] initWithFrame:CGRectZero];
    topScroll.translatesAutoresizingMaskIntoConstraints = NO;
    topScroll.showsHorizontalScrollIndicator = NO;
    topScroll.alwaysBounceHorizontal = YES;
    topScroll.bounces = YES;
    topScroll.scrollEnabled = YES;
    topScroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeNone;
    [backdrop.contentView addSubview:topScroll];

    UIStackView *topStack = [[UIStackView alloc] init];
    topStack.translatesAutoresizingMaskIntoConstraints = NO;
    topStack.axis = UILayoutConstraintAxisHorizontal;
    topStack.alignment = UIStackViewAlignmentCenter;
    topStack.spacing = TKButtonSpacing;
    [topScroll addSubview:topStack];

    // 上面这行：只有 F1–F12。放不下一屏，可以真正横向滚动。
    UIScrollView *functionScroll = [[UIScrollView alloc] initWithFrame:CGRectZero];
    functionScroll.translatesAutoresizingMaskIntoConstraints = NO;
    functionScroll.showsHorizontalScrollIndicator = NO;
    functionScroll.alwaysBounceHorizontal = YES;
    functionScroll.bounces = YES;
    functionScroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeNone;
    functionScroll.clipsToBounds = YES;
    [backdrop.contentView addSubview:functionScroll];

    UIStackView *functionStack = [[UIStackView alloc] init];
    functionStack.translatesAutoresizingMaskIntoConstraints = NO;
    functionStack.axis = UILayoutConstraintAxisHorizontal;
    functionStack.alignment = UIStackViewAlignmentCenter;
    functionStack.spacing = TKButtonSpacing;
    [functionScroll addSubview:functionStack];

    [NSLayoutConstraint activateConstraints:@[
        [backdrop.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [backdrop.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [backdrop.topAnchor constraintEqualToAnchor:self.topAnchor],
        [backdrop.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],

        // F 行在上，主行在下，两行等高手行距固定。
        [functionScroll.leadingAnchor constraintEqualToAnchor:backdrop.contentView.leadingAnchor],
        [functionScroll.trailingAnchor constraintEqualToAnchor:backdrop.contentView.trailingAnchor],
        [functionScroll.topAnchor constraintEqualToAnchor:backdrop.contentView.topAnchor
                                                 constant:TKBarPadding],
        [functionScroll.heightAnchor constraintEqualToConstant:TKRowHeight],

        [topScroll.leadingAnchor constraintEqualToAnchor:backdrop.contentView.leadingAnchor],
        [topScroll.trailingAnchor constraintEqualToAnchor:backdrop.contentView.trailingAnchor],
        [topScroll.topAnchor constraintEqualToAnchor:functionScroll.bottomAnchor
                                            constant:TKRowGap],
        [topScroll.heightAnchor constraintEqualToConstant:TKRowHeight],
        [topScroll.bottomAnchor constraintEqualToAnchor:backdrop.contentView.bottomAnchor
                                               constant:-TKBarPadding],

        // 栈的整体必须作为内容一起移动：两边都锚内容区，宽度显式等于
        // 可视宽度。若把右边锚到 frame 上，右侧方向键会被固定在屏幕上，
        // 拖动时只有左边几个键跟着动。
        [topStack.leadingAnchor constraintEqualToAnchor:topScroll.contentLayoutGuide.leadingAnchor
                                               constant:8.0],
        [topStack.trailingAnchor constraintEqualToAnchor:topScroll.contentLayoutGuide.trailingAnchor
                                                constant:-8.0],
        [topStack.widthAnchor constraintEqualToAnchor:topScroll.frameLayoutGuide.widthAnchor
                                             constant:-16.0],
        [topStack.topAnchor constraintEqualToAnchor:topScroll.contentLayoutGuide.topAnchor],
        [topStack.bottomAnchor constraintEqualToAnchor:topScroll.contentLayoutGuide.bottomAnchor],
        [topStack.heightAnchor constraintEqualToAnchor:topScroll.frameLayoutGuide.heightAnchor],

        [functionStack.leadingAnchor constraintEqualToAnchor:functionScroll.contentLayoutGuide.leadingAnchor
                                                    constant:8.0],
        [functionStack.trailingAnchor
            constraintEqualToAnchor:functionScroll.contentLayoutGuide.trailingAnchor
                           constant:-8.0],
        // 内容区高度固定在按键高度：滚动视图要知道内容多高才能横向滚动。
        [functionScroll.contentLayoutGuide.heightAnchor constraintEqualToConstant:TKButtonSize],
        [functionStack.centerYAnchor
            constraintEqualToAnchor:functionScroll.contentLayoutGuide.centerYAnchor],
        [functionStack.heightAnchor constraintEqualToConstant:TKButtonSize],
    ]];

    [topStack addArrangedSubview:TKMakeShiftButton(TKKeyWidth)];
    [topStack addArrangedSubview:TKMakeCtrlButton(TKKeyWidth)];

    TKKeyButton *newline = TKMakeButton(@"NL", TKKeyWidth, TKKeyFont());
    newline.accessibilityLabel = @"NL";
    newline.onTap = ^{
        TKSendNewline();
    };
    [topStack addArrangedSubview:newline];

    UIView *leftSpacer = [[UIView alloc] initWithFrame:CGRectZero];
    [leftSpacer setContentHuggingPriority:UILayoutPriorityDefaultLow
                                 forAxis:UILayoutConstraintAxisHorizontal];
    [leftSpacer setContentCompressionResistancePriority:UILayoutPriorityDefaultLow
                                               forAxis:UILayoutConstraintAxisHorizontal];
    [topStack addArrangedSubview:leftSpacer];

    UIView *rightSpacer = [[UIView alloc] initWithFrame:CGRectZero];
    [rightSpacer setContentHuggingPriority:UILayoutPriorityDefaultLow
                                  forAxis:UILayoutConstraintAxisHorizontal];
    [rightSpacer setContentCompressionResistancePriority:UILayoutPriorityDefaultLow
                                                forAxis:UILayoutConstraintAxisHorizontal];
    [topStack addArrangedSubview:rightSpacer];

    static NSString *const arrowSymbols[] = {@"arrow.left", @"arrow.up", @"arrow.down", @"arrow.right"};
    static NSString *const arrowTitles[] = {@"←", @"↑", @"↓", @"→"};
    static const unichar arrowFinals[] = {'D', 'A', 'B', 'C'};
    for (NSInteger index = 0; index < 4; index++) {
        unichar final = arrowFinals[index];
        TKKeyButton *arrow = TKMakeButton(@"", TKKeyWidth, TKArrowFont());
        UIImage *symbol = TKSymbolImage(arrowSymbols[index]);
        if (symbol) {
            [arrow setImage:symbol forState:UIControlStateNormal];
        } else {
            [arrow setTitle:arrowTitles[index] forState:UIControlStateNormal];
        }
        arrow.accessibilityLabel = arrowTitles[index];
        arrow.onTap = ^{
            TKSendArrow(final);
        };
        arrow.onRepeat = arrow.onTap;
        [arrow tk_enableRepeat];
        [topStack addArrangedSubview:arrow];
    }

    for (NSInteger number = 1; number <= 12; number++) {
        TKKeyButton *button =
            TKMakeButton([NSString stringWithFormat:@"F%ld", (long)number], TKKeyWidth, TKKeyFont());
        button.onTap = ^{
            TKSendFunctionKey(number);
        };
        [functionStack addArrangedSubview:button];
    }

    return self;
}

@end

#pragma mark - 让修饰键也能修饰 App 自带栏的按键
//
// 宿主自带的附件栏有自己的粘滞修饰键，但只支持 Ctrl/Alt/Cmd——libghostty
// 的 `Modifier` 枚举里没有 Shift。栏上的 Tab/Esc/方向键读的是那套状态机，
// 与插件的 Shift/Ctrl 互不相干，所以 Shift 亮着时按 Tab 只会发出普通 Tab，
// 插件的 Ctrl 也不会被带上。
//
// 唯一能介入的位置是触摸：Shift 或 Ctrl 亮着、落点又正好是这几个键时，由
// 插件改发带修饰键的原生按键，并让原生按钮收不到这次点按。
//
// 三个约束决定了实现方式：
//   · 不能一按下就认领触摸，否则横向滑动也被吞掉——要等手抬起、确认是
//     点按，才认。
//   · 手指一旦移动超过阈值，立即判为滑动并失败，把这串触摸还给滚动视图。
//   · 按钮的 touchUpInside 默认先于手势触发，所以打开
//     delaysTouchesEnded，让按钮的动作晚一步，才有机会被 cancelsTouchesInView
//     取消。

static char TKModifierTapKey;

typedef NS_ENUM(NSUInteger, TKBarTarget) {
    TKBarTargetNone,
    TKBarTargetTab,
    TKBarTargetEscape,
    TKBarTargetLeft,
    TKBarTargetRight,
    TKBarTargetUp,
    TKBarTargetDown,
};

// 自带栏的标签来自 TerminalInputAccessoryItem.title。
static TKBarTarget TKBarTargetForLabel(NSString *label) {
    static NSDictionary<NSString *, NSNumber *> *table;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        table = @{
            @"Tab": @(TKBarTargetTab),
            @"Escape": @(TKBarTargetEscape),
            @"Left Arrow": @(TKBarTargetLeft),
            @"Right Arrow": @(TKBarTargetRight),
            @"Up Arrow": @(TKBarTargetUp),
            @"Down Arrow": @(TKBarTargetDown),
        };
    });
    NSNumber *value = label ? table[label] : nil;
    return value ? (TKBarTarget)value.unsignedIntegerValue : TKBarTargetNone;
}

static BOOL TKSendTargetWithModifiers(TKBarTarget target, uint32_t modifiers) {
    uint8_t key = 0;
    switch (target) {
        case TKBarTargetTab: key = TKKeyTab; break;
        case TKBarTargetEscape: key = TKKeyEscape; break;
        case TKBarTargetLeft: key = TKKeyLeft; break;
        case TKBarTargetRight: key = TKKeyRight; break;
        case TKBarTargetUp: key = TKKeyUp; break;
        case TKBarTargetDown: key = TKKeyDown; break;
        case TKBarTargetNone: return NO;
    }
    return TKTryNativeKey(key, modifiers);
}

@interface TKBarTapRecognizer : UIGestureRecognizer
@property(nonatomic, assign) TKBarTarget target;
@property(nonatomic, assign) CGPoint startPoint;
@property(nonatomic, assign) BOOL tracking;
@end

@implementation TKBarTapRecognizer

- (TKBarTarget)targetAt:(UITouch *)touch event:(UIEvent *)event {
    UIView *hit = [self.view hitTest:[touch locationInView:self.view] withEvent:event];
    while (hit && hit != self.view) {
        if ([hit isKindOfClass:UIControl.class]) {
            return TKBarTargetForLabel(hit.accessibilityLabel);
        }
        hit = hit.superview;
    }
    return TKBarTargetNone;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    // 只在 Shift/Ctrl 亮着、且落点是可修饰的键时才开始跟踪；其余一律放手，
    // 滚动和别的按键都不受影响。
    UITouch *touch = touches.anyObject;
    TKBarTarget target = TKBarTargetNone;
    if (touch && TKAnyModifierActive()) {
        target = [self targetAt:touch event:event];
    }
    if (target == TKBarTargetNone) {
        self.tracking = NO;
        self.state = UIGestureRecognizerStateFailed;
        return;
    }
    self.tracking = YES;
    self.target = target;
    self.startPoint = touch ? [touch locationInView:self.view] : CGPointZero;
    self.state = UIGestureRecognizerStatePossible;
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!self.tracking) {
        return;
    }
    UITouch *touch = touches.anyObject;
    CGPoint point = touch ? [touch locationInView:self.view] : CGPointZero;
    // 移动了就当成滑动，把这串触摸还给 UIScrollView。
    if (hypot(point.x - self.startPoint.x, point.y - self.startPoint.y) > 10.0) {
        self.tracking = NO;
        self.target = TKBarTargetNone;
        self.state = UIGestureRecognizerStateFailed;
    }
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    TKBarTarget target = self.target;
    BOOL armed = self.tracking && TKAnyModifierActive();
    self.tracking = NO;
    self.target = TKBarTargetNone;
    if (!armed || target == TKBarTargetNone) {
        self.state = UIGestureRecognizerStateFailed;
        return;
    }
    // 认下这一下点按：cancelsTouchesInView 会把按钮的 touchUpInside 撤掉。
    self.state = UIGestureRecognizerStateEnded;
    uint32_t modifiers = TKConsumeModifiers();
    BOOL sent = TKSendTargetWithModifiers(target, modifiers);
    TKDiag(@"bar target=%lu mods=%u sent=%d", (unsigned long)target, modifiers, sent);
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    self.tracking = NO;
    self.target = TKBarTargetNone;
    self.state = UIGestureRecognizerStateFailed;
}

@end

static void TKInstallModifierPassthrough(UIView *accessory) {
    if (!accessory || objc_getAssociatedObject(accessory, &TKModifierTapKey)) {
        return;
    }
    TKBarTapRecognizer *recognizer = [[TKBarTapRecognizer alloc] init];
    recognizer.cancelsTouchesInView = YES;
    recognizer.delaysTouchesEnded = YES;
    recognizer.delaysTouchesBegan = NO;
    [accessory addGestureRecognizer:recognizer];
    objc_setAssociatedObject(accessory, &TKModifierTapKey, recognizer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

typedef UIView *(*TKInputAccessoryGetter)(id, SEL);
static TKInputAccessoryGetter TKOriginalInputAccessoryGetter;

static UIView *TKInputAccessoryViewPassthrough(id self, SEL command) {
    UIView *original = TKOriginalInputAccessoryGetter
        ? TKOriginalInputAccessoryGetter(self, command)
        : nil;
    // 原样返回，只顺手挂上修饰键手势。不改返回值是刻意的：栏的高度、布局
    // 与官方版完全一致，键盘总高度才不会被插件改变。
    TKInstallModifierPassthrough(original);
    return original;
}

static BOOL TKInstallIGhostHooks(void) {
    Class terminalClass = TKTerminalClass();
    if (!terminalClass) {
        TKDiag(@"hook: terminal class missing");
        return NO;
    }
    Method accessoryMethod = class_getInstanceMethod(terminalClass, @selector(inputAccessoryView));
    if (!accessoryMethod) {
        TKDiag(@"hook: inputAccessoryView missing");
        return NO;
    }
    TKOriginalInputAccessoryGetter = (TKInputAccessoryGetter)method_getImplementation(accessoryMethod);
    method_setImplementation(accessoryMethod, (IMP)TKInputAccessoryViewPassthrough);
    Method insertMethod = class_getInstanceMethod(terminalClass, @selector(insertText:));
    if (insertMethod) {
        TKOriginalInsertText = (TKInsertTextFn)method_getImplementation(insertMethod);
        method_setImplementation(insertMethod, (IMP)TKInsertTextReplacement);
    } else {
        TKDiag(@"hook: insertText missing");
    }
    TKDiag(@"hook installed on %@ insertText=%d", NSStringFromClass(terminalClass), insertMethod != NULL);
    return YES;
}

#pragma mark - 键栏控制

@interface TKKeyboardBarController : NSObject
@property(nonatomic, strong) TKBarView *bar;
@property(nonatomic, weak) UIWindow *hostWindow;
/// 上一次写入安全区的根控制器。换根时基线要重新取，否则新根永远拿不到
/// 键栏高度。
@property(nonatomic, weak) UIViewController *reservedController;
/// 该根控制器原有的底部安全区，写入时作为基准加在键栏高度之前。
@property(nonatomic, assign) CGFloat baselineBottomInset;
/// 当前已经写进去的高度，用于避免重复写入。
@property(nonatomic, assign) CGFloat reservedHeight;
@end

@implementation TKKeyboardBarController

+ (instancetype)shared {
    static TKKeyboardBarController *controller;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        controller = [[TKKeyboardBarController alloc] init];
    });
    return controller;
}

- (instancetype)init {
    self = [super init];
    if (!self) {
        return nil;
    }
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[UIKeyboardWillChangeFrameNotification, UIKeyboardDidChangeFrameNotification]) {
        [center addObserver:self selector:@selector(keyboardWillChangeFrame:) name:name object:nil];
    }
    [center addObserver:self selector:@selector(keyboardWillHide:) name:UIKeyboardWillHideNotification object:nil];
    return self;
}

// 判断键盘是否真的在屏幕上。UIKit 收起键盘时不会缩小 frame，只是把整块挪
// 到屏幕下方，所以单看高度会误判成「还在」。这里量的是它与窗口的实际
// 交集：收起时为 0；硬件键盘只弹附件栏时不到 100pt，也不算软件键盘。
- (BOOL)keyboardIsOnScreenInWindow:(UIWindow *)window frame:(CGRect)frame {
    if (CGRectIsEmpty(frame)) {
        return NO;
    }
    CGRect inWindow = [window convertRect:frame fromWindow:nil];
    return CGRectIntersection(inWindow, window.bounds).size.height > 100.0;
}

// 让终端为键栏腾出底部空间。用根视图的 additionalSafeAreaInsets 而不是改
// 任何视图的 frame：后者会在布局过程中再次触发布局，形成死循环。同一值只
// 写一次，键盘反复回调也不会抖动。
//
// 写入的高度 = 该根控制器原有的底部安全区 + 键栏高度。把原有值算进去，
// 宿主自己声明的底部安全区才不会被挤掉。换根控制器时重新读基线。
- (void)updateReservationForWindow:(UIWindow *)window visible:(BOOL)visible {
    UIViewController *root = window.rootViewController;
    if (!root) {
        return;
    }
    CGFloat wanted = visible ? TKBarHeight : 0;
    BOOL newRoot = self.reservedController != root;
    if (!newRoot && fabs(self.reservedHeight - wanted) < 0.5) {
        return;
    }
    if (newRoot) {
        // 新根的当前底部安全区就是基线。
        self.reservedController = root;
        self.baselineBottomInset = root.additionalSafeAreaInsets.bottom;
    }
    self.reservedHeight = wanted;
    UIEdgeInsets insets = root.additionalSafeAreaInsets;
    insets.bottom = self.baselineBottomInset + wanted;
    root.additionalSafeAreaInsets = insets;
    TKDiag(@"reserve %.1f (base %.1f)", wanted, self.baselineBottomInset);
}

- (void)keyboardWillChangeFrame:(NSNotification *)notification {
    CGRect endFrame = [notification.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    NSTimeInterval duration =
        [notification.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    UIViewAnimationCurve curve =
        (UIViewAnimationCurve)[notification.userInfo[UIKeyboardAnimationCurveUserInfoKey] integerValue];

    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *window = TKHostWindow();
        if (!window) {
            return;
        }
        if (CGRectIsEmpty(endFrame)) {
            // 收起键盘时也可能报空 frame。这里按「键盘不在」处理，否则键栏
            // 会留在屏幕上、安全区也不归位。
            self.bar.hidden = YES;
            [self updateReservationForWindow:window visible:NO];
            return;
        }
        if (!self.bar || self.hostWindow != window) {
            [self.bar removeFromSuperview];
            self.bar = [[TKBarView alloc] initWithFrame:CGRectZero];
            [window addSubview:self.bar];
            self.hostWindow = window;
        }

        // 键盘 frame 已包含宿主自带的附件栏，所以键栏直接叠在它上沿。
        CGRect keyboardInWindow = [window convertRect:endFrame fromWindow:nil];
        CGFloat keyboardTop = CGRectGetMinY(keyboardInWindow);
        BOOL visible = [self keyboardIsOnScreenInWindow:window frame:endFrame];
        self.bar.hidden = !visible;
        [UIView animateWithDuration:(duration > 0 ? duration : 0.22)
                              delay:0
                            options:(UIViewAnimationOptions)(curve << 16)
                         animations:^{
                             self.bar.frame = CGRectMake(0, keyboardTop - TKBarHeight,
                                                         CGRectGetWidth(window.bounds), TKBarHeight);
                         }
                         completion:nil];
        [window bringSubviewToFront:self.bar];

        [self updateReservationForWindow:window visible:visible];
    });
}

- (void)keyboardWillHide:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.bar.hidden = YES;
        UIWindow *window = TKHostWindow();
        if (window) {
            [self updateReservationForWindow:window visible:NO];
        }
    });
}

@end

#pragma mark - 入口

__attribute__((constructor))
static void TermKeysInit(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString *bundleID = NSBundle.mainBundle.bundleIdentifier;
        if (![bundleID isEqualToString:@"wiki.qaq.iGhostVT"]) {
            TKDiag(@"skip %@: not iGhostVT", bundleID);
            return;
        }
        TKDiag(@"init %@ terminal=%@ sendKey=%p", bundleID, NSStringFromClass(TKTerminalClass()),
               (void *)TKSwiftSendKeyFunction());
        // iGhostVT 自带附件栏：保留它，只挂修饰键手势。键栏仍由下面的
        // 统一逻辑负责浮在键盘上。
        TKInstallIGhostHooks();
        (void)[TKKeyboardBarController shared];
    });
}
