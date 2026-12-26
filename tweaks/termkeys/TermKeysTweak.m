//
//  TermKeysTweak.m — 给终端类 App 增补 Shift、Ctrl、NL、Home、End 和 F1–F12。
//
//  系统键盘没有 Shift/Ctrl 和 F 键，键盘扩展也无法向宿主传递硬件修饰键状态。
//  所以插件自己画一条键栏，按键不走文本插入，而是调用终端自己的按键入口
//  （取不到入口时退回 xterm 序列）。插件由 TrollFools 或 MobileSubstrate
//  注入宿主进程。
//
//  三行共用 inputAccessoryView，由系统统一报告占用高度。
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
// 两行固定：上面 F1–F12，下面 Shift/Ctrl/NL/Home/End/方向键。高度不随状态变化。
static const CGFloat TKBarHeight = TKRowHeight * 2 + TKRowGap + TKBarPadding * 2;
static const CGFloat TKButtonSize = 36.0;
static const CGFloat TKButtonSpacing = 8.0;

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
    TKKeyEnter = 57,
    TKKeyTab = 63,
    TKKeyEnd = 68,
    TKKeyHome = 70,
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
        case '\r': *key = TKKeyEnter; return YES;
        default: return NO;
    }
}

typedef void (*TKInsertTextFn)(id, SEL, NSString *);
static TKInsertTextFn TKOriginalInsertText;

static void TKInsertTextReplacement(id self, SEL command, NSString *text) {
    // Shift 单独生效时只接管回车，普通字符仍由输入法处理。
    if (!TKInsertingSyntheticText && text.length == 1) {
        unichar ch = [text characterAtIndex:0];
        BOOL shiftEnter = (ch == '\n' || ch == '\r') &&
            [[TKModifierController sharedForKind:TKModifierKindShift] isActive];
        if (shiftEnter || [[TKModifierController sharedForKind:TKModifierKindCtrl] isActive]) {
            uint8_t key = 0;
            uint32_t extraModifiers = 0;
            if (TKTerminalKeyForTypedCharacter(ch, &key, &extraModifiers)) {
                uint32_t modifiers = TKConsumeModifiers() | extraModifiers;
                BOOL sent = TKSendNativeKeyToResponder((UIResponder *)self, key, modifiers);
                TKDiag(@"typed key=%u mods=%u sent=%d", key, modifiers, sent);
                // 组合键发送失败时，不回落到可能直接提交消息的普通回车。
                if (sent || shiftEnter) return;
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

static void TKSendNavigationKey(unichar final) {
    uint32_t modifiers = TKConsumeModifiers();
    uint8_t nativeKey = 0;
    switch (final) {
        case 'A': nativeKey = TKKeyUp; break;
        case 'B': nativeKey = TKKeyDown; break;
        case 'C': nativeKey = TKKeyRight; break;
        case 'D': nativeKey = TKKeyLeft; break;
        case 'H': nativeKey = TKKeyHome; break;
        case 'F': nativeKey = TKKeyEnd; break;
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
    UIControl *control = TKFindControl([TKCurrentInput() inputAccessoryView], @"Control");
    if (control && control.isEnabled) {
        [control sendActionsForControlEvents:UIControlEventTouchUpInside];
        TKInsertText(@"j");
        return;
    }
    TKInsertText(@"\x1b[200~\n\x1b[201~");
}

#pragma mark - 按键外观

static const CGFloat TKGlyphSize = 14.0;

// Ctrl、Home、End 共用同一宽度，Shift 多一个字符，单独放宽。
static const CGFloat TKTextKeyWidth = 44.0;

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
    TKKeyButton *button = TKMakeButton(title, width, TKModifierFont());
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

#pragma mark - 键栏

@interface TKBarView : UIView
@end

@implementation TKBarView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) {
        return nil;
    }

    self.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        return [UIColor colorWithWhite:traits.userInterfaceStyle == UIUserInterfaceStyleDark ? 0.12 : 0.96
                                 alpha:1.0];
    }];

    // 窄屏放不下时允许横滑，避免压缩按键。
    UIScrollView *topScroll = [[UIScrollView alloc] initWithFrame:CGRectZero];
    topScroll.translatesAutoresizingMaskIntoConstraints = NO;
    topScroll.showsHorizontalScrollIndicator = NO;
    topScroll.alwaysBounceHorizontal = YES;
    topScroll.bounces = YES;
    topScroll.scrollEnabled = YES;
    topScroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeNone;
    [self addSubview:topScroll];

    UIStackView *topStack = [[UIStackView alloc] init];
    topStack.translatesAutoresizingMaskIntoConstraints = NO;
    topStack.axis = UILayoutConstraintAxisHorizontal;
    topStack.alignment = UIStackViewAlignmentCenter;
    // 428pt 竖屏容纳九个键，宽屏均分剩余间距，窄屏仍可横滑。
    topStack.distribution = UIStackViewDistributionEqualSpacing;
    topStack.spacing = 4.0;
    [topScroll addSubview:topStack];

    // 上面这行：只有 F1–F12。放不下一屏，可以真正横向滚动。
    UIScrollView *functionScroll = [[UIScrollView alloc] initWithFrame:CGRectZero];
    functionScroll.translatesAutoresizingMaskIntoConstraints = NO;
    functionScroll.showsHorizontalScrollIndicator = NO;
    functionScroll.alwaysBounceHorizontal = YES;
    functionScroll.bounces = YES;
    functionScroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeNone;
    functionScroll.clipsToBounds = YES;
    [self addSubview:functionScroll];

    UIStackView *functionStack = [[UIStackView alloc] init];
    functionStack.translatesAutoresizingMaskIntoConstraints = NO;
    functionStack.axis = UILayoutConstraintAxisHorizontal;
    functionStack.alignment = UIStackViewAlignmentCenter;
    functionStack.spacing = TKButtonSpacing;
    [functionScroll addSubview:functionStack];

    NSLayoutConstraint *fitWidth =
        [topStack.widthAnchor constraintEqualToAnchor:topScroll.frameLayoutGuide.widthAnchor
                                             constant:-16.0];
    fitWidth.priority = UILayoutPriorityDefaultHigh;
    [NSLayoutConstraint activateConstraints:@[
        fitWidth,
        // F 行在上，主行在下，两行等高、行距固定。
        [functionScroll.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [functionScroll.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [functionScroll.topAnchor constraintEqualToAnchor:self.topAnchor
                                                 constant:TKBarPadding],
        [functionScroll.heightAnchor constraintEqualToConstant:TKRowHeight],

        [topScroll.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [topScroll.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [topScroll.topAnchor constraintEqualToAnchor:functionScroll.bottomAnchor
                                            constant:TKRowGap],
        [topScroll.heightAnchor constraintEqualToConstant:TKRowHeight],
        [topScroll.bottomAnchor constraintEqualToAnchor:self.bottomAnchor
                                               constant:-TKBarPadding],

        // 两侧都锚到滚动内容，窄屏时方向键随整行移动。
        [topStack.leadingAnchor constraintEqualToAnchor:topScroll.contentLayoutGuide.leadingAnchor
                                               constant:8.0],
        [topStack.trailingAnchor constraintEqualToAnchor:topScroll.contentLayoutGuide.trailingAnchor
                                                constant:-8.0],
        [topStack.topAnchor constraintEqualToAnchor:topScroll.contentLayoutGuide.topAnchor],
        [topStack.bottomAnchor constraintEqualToAnchor:topScroll.contentLayoutGuide.bottomAnchor],
        [topStack.heightAnchor constraintEqualToAnchor:topScroll.frameLayoutGuide.heightAnchor],

        [functionStack.leadingAnchor constraintEqualToAnchor:functionScroll.contentLayoutGuide.leadingAnchor
                                                    constant:8.0],
        [functionStack.trailingAnchor
            constraintEqualToAnchor:functionScroll.contentLayoutGuide.trailingAnchor
                           constant:-8.0],
        [functionScroll.contentLayoutGuide.heightAnchor constraintEqualToConstant:TKRowHeight],
        [functionStack.centerYAnchor
            constraintEqualToAnchor:functionScroll.contentLayoutGuide.centerYAnchor],
        [functionStack.heightAnchor constraintEqualToConstant:TKButtonSize],
    ]];

    [topStack addArrangedSubview:TKMakeModifierButton(TKModifierKindShift, @"Shift", 56.0)];
    [topStack addArrangedSubview:TKMakeModifierButton(TKModifierKindCtrl, @"Ctrl", TKTextKeyWidth)];

    TKKeyButton *newline = TKMakeButton(@"NL", TKButtonSize, TKKeyFont());
    newline.accessibilityLabel = @"NL";
    newline.onTap = ^{
        TKSendNewline();
    };
    [topStack addArrangedSubview:newline];

    TKKeyButton *home = TKMakeButton(@"Home", TKTextKeyWidth, TKKeyFont());
    home.onTap = ^{ TKSendNavigationKey('H'); };
    [topStack addArrangedSubview:home];

    TKKeyButton *end = TKMakeButton(@"End", TKTextKeyWidth, TKKeyFont());
    end.onTap = ^{ TKSendNavigationKey('F'); };
    [topStack addArrangedSubview:end];

    static NSString *const arrowSymbols[] = {@"arrowtriangle.left.fill", @"arrowtriangle.up.fill",
                                             @"arrowtriangle.down.fill", @"arrowtriangle.right.fill"};
    static NSString *const arrowTitles[] = {@"←", @"↑", @"↓", @"→"};
    static const unichar arrowFinals[] = {'D', 'A', 'B', 'C'};
    for (NSInteger index = 0; index < 4; index++) {
        unichar final = arrowFinals[index];
        TKKeyButton *arrow = TKMakeButton(@"", TKButtonSize, TKArrowFont());
        arrow.tintColor = UIColor.labelColor;
        UIImage *symbol = TKSymbolImage(arrowSymbols[index]);
        if (symbol) {
            [arrow setImage:symbol forState:UIControlStateNormal];
        } else {
            [arrow setTitle:arrowTitles[index] forState:UIControlStateNormal];
        }
        arrow.accessibilityLabel = arrowTitles[index];
        arrow.onTap = ^{
            TKSendNavigationKey(final);
        };
        arrow.onRepeat = arrow.onTap;
        [arrow tk_enableRepeat];
        [topStack addArrangedSubview:arrow];
    }

    for (NSInteger number = 1; number <= 12; number++) {
        TKKeyButton *button =
            TKMakeButton([NSString stringWithFormat:@"F%ld", (long)number], TKButtonSize, TKKeyFont());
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

@interface TKAccessoryView : UIView
@property(nonatomic, strong) UIView *nativeBar;
@property(nonatomic, strong) TKBarView *bar;
@property(nonatomic) CGFloat nativeHeight;
@end

@implementation TKAccessoryView
- (CGSize)intrinsicContentSize {
    return CGSizeMake(UIViewNoIntrinsicMetric, TKBarHeight + self.nativeHeight);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = CGRectGetWidth(self.bounds);
    self.bar.frame = CGRectMake(0, 0, width, TKBarHeight);
    self.nativeBar.frame = CGRectMake(0, TKBarHeight, width, MAX(0, CGRectGetHeight(self.bounds) - TKBarHeight));
}
@end

static char TKAccessoryKey;
static UIView *TKInputAccessoryViewReplacement(id self, SEL command) {
    UIView *original = TKOriginalInputAccessoryGetter(self, command);
    if (!original || [original isKindOfClass:TKAccessoryView.class]) return original;

    TKAccessoryView *accessory = objc_getAssociatedObject(self, &TKAccessoryKey);
    if (!accessory) {
        accessory = [[TKAccessoryView alloc] initWithFrame:CGRectZero];
        accessory.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        accessory.bar = [[TKBarView alloc] initWithFrame:CGRectZero];
        [accessory addSubview:accessory.bar];
        objc_setAssociatedObject(self, &TKAccessoryKey, accessory, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (accessory.nativeBar != original) {
        [accessory.nativeBar removeFromSuperview];
        TKInstallModifierPassthrough(original);
        accessory.nativeBar = original;
        CGFloat height = original.intrinsicContentSize.height;
        if (height <= 0) height = CGRectGetHeight(original.bounds);
        accessory.nativeHeight = height > 0 ? height : 52.0;
        original.translatesAutoresizingMaskIntoConstraints = YES;
        [accessory addSubview:original];
        [accessory invalidateIntrinsicContentSize];
        accessory.frame = CGRectMake(0, 0, UIScreen.mainScreen.bounds.size.width,
                                     accessory.intrinsicContentSize.height);
        [accessory setNeedsLayout];
    }
    return accessory;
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
    if (!class_addMethod(terminalClass, @selector(inputAccessoryView), (IMP)TKInputAccessoryViewReplacement,
                         method_getTypeEncoding(accessoryMethod))) {
        method_setImplementation(accessoryMethod, (IMP)TKInputAccessoryViewReplacement);
    }
    Method insertMethod = class_getInstanceMethod(terminalClass, @selector(insertText:));
    if (insertMethod) {
        TKOriginalInsertText = (TKInsertTextFn)method_getImplementation(insertMethod);
        if (!class_addMethod(terminalClass, @selector(insertText:), (IMP)TKInsertTextReplacement,
                             method_getTypeEncoding(insertMethod))) {
            method_setImplementation(insertMethod, (IMP)TKInsertTextReplacement);
        }
    } else {
        TKDiag(@"hook: insertText missing");
    }
    TKDiag(@"hook installed on %@ insertText=%d", NSStringFromClass(terminalClass), insertMethod != NULL);
    return YES;
}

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
        TKInstallIGhostHooks();
    });
}
