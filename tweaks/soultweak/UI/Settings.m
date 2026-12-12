#import "../Core/Logger.h"
#import "Settings.h"

#pragma mark - 窗口 / 顶层控制器

UIWindow *SoulKeyWindow(void) {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        if (scene.activationState != UISceneActivationStateForegroundActive) continue;
        for (UIWindow *w in ((UIWindowScene *)scene).windows) {
            if (w.isKeyWindow) return w;
        }
    }
    return UIApplication.sharedApplication.keyWindow;
}

UIViewController *SoulTopViewController(void) {
    UIWindow *keyWindow = SoulKeyWindow();
    UIViewController *vc = keyWindow.rootViewController;
    while (vc.presentedViewController && !vc.presentedViewController.isBeingDismissed) {
        vc = vc.presentedViewController;
    }
    if ([vc isKindOfClass:[UINavigationController class]]) {
        vc = ((UINavigationController *)vc).visibleViewController;
    } else if ([vc isKindOfClass:[UITabBarController class]]) {
        UIViewController *sel = ((UITabBarController *)vc).selectedViewController;
        if ([sel isKindOfClass:[UINavigationController class]]) sel = ((UINavigationController *)sel).visibleViewController;
        if (sel) vc = sel;
    }
    return vc;
}

static UIWindow *SoulHostWindow(void) {
    UIWindow *w = SoulTopViewController().view.window;
    if (w) return w;
    return SoulKeyWindow();
}

#pragma mark - 主题（跟随 SOUL 实际深浅色）

static BOOL SoulColorIsDark(UIColor *c) {
    if (!c) return NO;
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if ([c getRed:&r green:&g blue:&b alpha:&a]) {
        if (a < 0.4) return NO;
        CGFloat lum = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        return lum < 0.5;
    }
    CGFloat w = 0;
    if ([c getWhite:&w alpha:&a]) { if (a < 0.4) return NO; return w < 0.5; }
    return NO;
}

BOOL SoulAppDark(void) {
    UIWindow *w = SoulHostWindow();
    if (w) {
        if (w.overrideUserInterfaceStyle == UIUserInterfaceStyleDark) return YES;
        if (w.overrideUserInterfaceStyle == UIUserInterfaceStyleLight) return NO;
    }
    UIView *v = SoulTopViewController().view;
    int guard = 0;
    while (v && guard++ < 24) {
        UIColor *bg = v.backgroundColor;
        if (bg && CGColorGetAlpha(bg.CGColor) > 0.5) return SoulColorIsDark(bg);
        v = v.superview;
    }
    if (w && w.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark) return YES;
    return NO;
}

static UIColor *SoulAccent(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t) {
        return (t.userInterfaceStyle == UIUserInterfaceStyleDark)
            ? [UIColor colorWithRed:0.53 green:0.51 blue:1.00 alpha:1.0]
            : [UIColor colorWithRed:0.35 green:0.33 blue:0.87 alpha:1.0];
    }];
}
// 面板透明度：数值越高越不透明（这里比之前更实）
static UIColor *SoulPanelBg(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t) {
        return (t.userInterfaceStyle == UIUserInterfaceStyleDark)
            ? [UIColor colorWithRed:0.10 green:0.10 blue:0.12 alpha:0.99]
            : [UIColor colorWithWhite:1.00 alpha:0.99];
    }];
}
static UIColor *SoulRowBg(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t) {
        return (t.userInterfaceStyle == UIUserInterfaceStyleDark)
            ? [UIColor colorWithRed:0.19 green:0.19 blue:0.22 alpha:0.98]
            : [UIColor colorWithWhite:0.95 alpha:0.98];
    }];
}
static UIColor *SoulText(void)    { return [UIColor labelColor]; }
static UIColor *SoulHair(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t) {
        return (t.userInterfaceStyle == UIUserInterfaceStyleDark)
            ? [UIColor colorWithWhite:1.0 alpha:0.16]
            : [UIColor colorWithWhite:0.0 alpha:0.12];
    }];
}

@implementation SoulPickerVC {
    NSInteger _selected;
    NSMutableArray *_rows;
}

- (instancetype)initWithMode:(SoulGameMode)mode {
    if ((self = [super init])) {
        _mode = mode;
        _selected = -1;
        _rows = [NSMutableArray array];
        self.modalPresentationStyle = UIModalPresentationOverFullScreen;
        self.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    }
    return self;
}

- (NSArray<NSArray *> *)options {
    if (_mode == SoulGameModeDice) {
        return @[@[@"随机", @(-1)], @[@"1 点", @1], @[@"2 点", @2], @[@"3 点", @3],
                 @[@"4 点", @4], @[@"5 点", @5], @[@"6 点", @6]];
    }
    return @[@[@"随机", @(-1)], @[@"✋  布", @1], @[@"✌️  剪刀", @2], @[@"✊  石头", @3]];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0 alpha:0.28];
    UIControl *background = [[UIControl alloc] initWithFrame:self.view.bounds];
    background.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [background addTarget:self action:@selector(cancelTapped:) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:background];

    UIView *card = [[UIView alloc] init];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = SoulPanelBg();
    card.layer.cornerRadius = 22;
    card.layer.masksToBounds = YES;
    [self.view addSubview:card];

    UILabel *title = [[UILabel alloc] init];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    title.text = (_mode == SoulGameModeDice) ? @"选择骰子点数" : @"选择猜拳";
    title.textColor = SoulText();
    title.font = [UIFont boldSystemFontOfSize:17];
    title.textAlignment = NSTextAlignmentCenter;
    [card addSubview:title];
    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.translatesAutoresizingMaskIntoConstraints = NO;
    close.accessibilityLabel = @"取消";
    [close setImage:[UIImage systemImageNamed:@"xmark.circle.fill"] forState:UIControlStateNormal];
    close.tintColor = UIColor.secondaryLabelColor;
    [close addTarget:self action:@selector(cancelTapped:) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:close];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 8;
    stack.distribution = UIStackViewDistributionFillEqually;

    UIStackView *line = nil;
    for (NSArray *o in [self options]) {
        UIButton *row = [UIButton buttonWithType:UIButtonTypeCustom];
        row.tag = [o[1] integerValue];
        row.accessibilityLabel = o[0];
        if (row.tag < 0) {
            [row setTitle:@"  随机" forState:UIControlStateNormal];
            [row setImage:[UIImage systemImageNamed:@"shuffle"] forState:UIControlStateNormal];
            [stack addArrangedSubview:row];
        } else {
            if ((row.tag - 1) % 3 == 0) {
                line = [UIStackView new];
                line.spacing = 8;
                line.distribution = UIStackViewDistributionFillEqually;
                [stack addArrangedSubview:line];
            }
            if (_mode == SoulGameModeDice) {
                NSString *name = [NSString stringWithFormat:@"die.face.%ld.fill", (long)row.tag];
                UIImage *face = [UIImage systemImageNamed:name withConfiguration:
                    [UIImageSymbolConfiguration configurationWithPointSize:25 weight:UIImageSymbolWeightMedium]];
                if (face) [row setImage:face forState:UIControlStateNormal];
                else [row setTitle:o[0] forState:UIControlStateNormal];
            } else {
                [row setTitle:o[0] forState:UIControlStateNormal];
                row.titleLabel.adjustsFontSizeToFitWidth = YES;
            }
            [line addArrangedSubview:row];
        }
        [row setTitleColor:SoulText() forState:UIControlStateNormal];
        row.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
        row.backgroundColor = SoulRowBg();
        row.layer.cornerRadius = 14;
        row.layer.borderWidth = 1.5;
        row.layer.borderColor = [UIColor clearColor].CGColor;
        [row addTarget:self action:@selector(rowTapped:) forControlEvents:UIControlEventTouchUpInside];
        [row.heightAnchor constraintEqualToConstant:44].active = YES;
        [_rows addObject:row];
    }
    [card addSubview:stack];

    UIButton *sendBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    sendBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [sendBtn setTitle:@"发送" forState:UIControlStateNormal];
    [sendBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    sendBtn.titleLabel.font = [UIFont boldSystemFontOfSize:17];
    sendBtn.backgroundColor = SoulAccent();
    sendBtn.layer.cornerRadius = 23;
    [sendBtn addTarget:self action:@selector(sendTapped:) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:sendBtn];

    [NSLayoutConstraint activateConstraints:@[
        [card.centerXAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerXAnchor],
        [card.widthAnchor constraintLessThanOrEqualToConstant:420],
        [card.widthAnchor constraintLessThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.widthAnchor constant:-32],
        [card.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-8],
        [close.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-6],
        [close.centerYAnchor constraintEqualToAnchor:title.centerYAnchor],
        [close.widthAnchor constraintEqualToConstant:44],
        [close.heightAnchor constraintEqualToConstant:44],

        [title.topAnchor constraintEqualToAnchor:card.topAnchor constant:18],
        [title.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [title.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],

        [stack.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:12],
        [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],

        [sendBtn.topAnchor constraintEqualToAnchor:stack.bottomAnchor constant:14],
        [sendBtn.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [sendBtn.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [sendBtn.heightAnchor constraintEqualToConstant:46],
        [sendBtn.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-16],
    ]];

    NSLayoutConstraint *width = [card.widthAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.widthAnchor constant:-32];
    width.priority = UILayoutPriorityDefaultHigh;
    width.active = YES;
    [self refresh];
}

- (void)rowTapped:(UIButton *)b {
    _selected = b.tag;
    SoulLog(@"picker row tap -> %ld", (long)_selected);
    [self refresh];
}

- (void)refresh {
    for (UIButton *b in _rows) {
        BOOL active = (b.tag == _selected);
        b.tintColor = active ? SoulAccent() : SoulText();
        b.accessibilityTraits = UIAccessibilityTraitButton | (active ? UIAccessibilityTraitSelected : 0);
        b.backgroundColor = active ? [SoulAccent() colorWithAlphaComponent:0.12] : SoulRowBg();
        b.layer.borderColor = active ? SoulAccent().CGColor : [UIColor clearColor].CGColor;
        [b setTitleColor:active ? SoulAccent() : SoulText() forState:UIControlStateNormal];
    }
}


- (void)sendTapped:(id)sender {
    NSInteger v = _selected;
    SoulLog(@"picker send tap -> %ld", (long)v);
    void (^done)(NSInteger) = self.onDone;
    self.onDone = nil;
    [self dismissViewControllerAnimated:YES completion:^{ if (done) done(v); }];
}

- (void)cancelTapped:(id)sender {
    SoulLog(@"picker cancel");
    void (^done)(NSInteger) = self.onDone;
    self.onDone = nil;
    [self dismissViewControllerAnimated:YES completion:^{ if (done) done(NSNotFound); }];
}

@end
