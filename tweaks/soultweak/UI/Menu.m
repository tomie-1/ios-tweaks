#import <objc/runtime.h>
#import <objc/message.h>
#import "Settings.h"
#import "Tools.h"
#import "../Features/MessageTime.h"
#import "../Core/Config.h"

static UIColor *STPalette(uint32_t day, uint32_t night) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        uint32_t rgb = traits.userInterfaceStyle == UIUserInterfaceStyleDark ? night : day;
        return [UIColor colorWithRed:(rgb >> 16)/255.0 green:((rgb >> 8)&255)/255.0 blue:(rgb&255)/255.0 alpha:1];
    }];
}
static UIColor *PanelColor(void) { return STPalette(0xf4f5f7, 0x15171c); }
static UIColor *CardColor(void) { return STPalette(0xffffff, 0x20232a); }
static UIColor *TrackColor(void) { return STPalette(0xe8ebef, 0x242832); }
static UIColor *AccentColor(void) { return STPalette(0x008f84, 0x45d9c8); }
static UIColor *AccentSoftColor(void) { return STPalette(0xe6f6f4, 0x1b3230); }
static UIColor *DividerColor(void) { return STPalette(0xebedf0, 0x2c303a); }

@interface STOption : NSObject
@property (copy) NSString *title, *key, *section, *hint;
@end
@implementation STOption
@end

@interface STGroup : NSObject
@property (copy) NSString *title, *symbol;
@property (copy) NSArray<STOption *> *options;
@end
@implementation STGroup
@end

static NSString * const kBackupActionKey = @"__st_config_backup";

static STOption *Option(NSString *title, NSString *key, NSString *section, NSString *hint) {
    STOption *item = [STOption new];
    item.title = title;
    item.key = key;
    item.section = section;
    item.hint = hint;
    return item;
}

static STOption *ActionItem(NSString *title, NSString *key, NSString *section, NSString *hint) {
    return Option(title, key, section, hint);
}

static STGroup *Group(NSString *title, NSString *symbol, NSArray *options) {
    STGroup *group = [STGroup new];
    group.title = title;
    group.symbol = symbol;
    group.options = options;
    return group;
}

static NSArray<STGroup *> *Catalog(void) {
    return @[
        Group(@"聊天", @"bubble.left", @[
            Option(@"骰子与猜拳", kSoulDiceEnabled, @"聊天小工具", @""),
            Option(@"语音自动转文字", kSoulAutoVoiceText, @"聊天小工具", @"仅支持私聊。"),
            Option(@"消息时间", kSoulMessageTime, @"消息显示", @"时分、秒和日期格式"),
            Option(@"消息防撤回", kSoulAntiRecall, @"消息撤回", @""),
            Option(@"超时撤回自己的消息", kSoulOwnRecall, @"消息撤回", @"仅影响本地菜单，可能不稳定。"),
            Option(@"隐藏挚友邀请", kSoulNoCloseFriend, @"邀请", @""),
            Option(@"放宽送礼限制", kSoulGiftFree, @"聊天限制", @"依赖特定版本，建议保持关闭。"),
            Option(@"放宽礼仪分限制", kSoulEtiquetteFree, @"聊天限制", @"仅影响本地判断。")
        ]),
        Group(@"状态", @"eye", @[
            Option(@"禁止已读回执", kSoulBlockRead, @"已读", @""),
            Option(@"隐藏输入与访问状态", kSoulBlockInput, @"状态与通知", @""),
            Option(@"拦截私聊截屏上报", kSoulBlockScreenshotAudit, @"状态与通知", @"阻止 6.46+ 私聊截屏触发审计上报与弹窗。"),
            Option(@"回前台清理通知", kSoulClearNotif, @"状态与通知", @"仅在真正从后台返回或冷启动时清除已送达通知。")
        ]),
        Group(@"分享", @"square.and.arrow.up", @[
            Option(@"图片与视频无水印保存", kSoulSaveNoWM, @"保存与分享", @""),
            Option(@"分享选项", kSoulShareHome, @"保存与分享", @"影响主页和部分帖子的分享菜单。"),
            Option(@"放宽选择数量", kSoulPickerFree, @"媒体选择", @"最多选择 99 项，实际发送数量可能更少。"),
            Option(@"阅后即焚多次查看", kSoulSnapUnlock, @"隐私", @"请尊重对方的隐私。")
        ]),
        Group(@"广告", @"nosign", @[
            Option(@"跳过开屏广告", kSoulNoSplashAd, @"广告", @""),
            Option(@"隐藏应用内广告", kSoulNoAds, @"广告", @"覆盖广场、评论、搜索、聊天、个人页横幅及加速弹窗。"),
            Option(@"界面净化", kSoulPurifyUI, @"界面净化", @"按模块自定义隐藏弹窗、挂件与星球卡片，自动重排。")
        ]),
        Group(@"其他", @"gearshape", @[
            Option(@"隐藏青少年模式提示", kSoulNoTeenPopup, @"提示", @""),
            Option(@"关闭匹配音乐", kSoulMuteMatchBgm, @"声音", @""),
            Option(@"隐藏语音装扮提示", kSoulVoiceUnlock, @"声音", @"仅隐藏提示，不改变装扮状态。"),
            ActionItem(@"配置导入与导出", kBackupActionKey, @"备份与恢复", @"导出或导入白名单开关配置，不含日志与账号信息。"),
            Option(@"调试日志", kSoulDebugLog, @"日志", @"同时记录系统日志和文件日志，关闭后保留旧文件。")
        ])
    ];
}

static BOOL Enabled(STOption *item) {
    return SoulDef(item.key);
}

// Glassy indigo-to-teal circular emblem with a crisp 4-point star and slim orbital arc.
static UIImage *Orbit(CGFloat size) {
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat preferredFormat];
    fmt.opaque = NO;
    UIGraphicsImageRenderer *canvas = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(size, size) format:fmt];
    UIImage *image = [canvas imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGContextRef g = ctx.CGContext;
        CGContextScaleCTM(g, size / 48.0, size / 48.0);
        CGRect circle = CGRectMake(1.0, 1.0, 46.0, 46.0);
        CGContextSaveGState(g);
        [[UIBezierPath bezierPathWithOvalInRect:circle] addClip];

        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        UIColor *c0 = [UIColor colorWithRed:0.36 green:0.30 blue:0.96 alpha:1];
        UIColor *c1 = [UIColor colorWithRed:0.10 green:0.66 blue:0.91 alpha:1];
        UIColor *c2 = [UIColor colorWithRed:0.07 green:0.77 blue:0.69 alpha:1];
        CGFloat locs[3] = {0.0, 0.52, 1.0};
        CGGradientRef grad = CGGradientCreateWithColors(rgb, (__bridge CFArrayRef)@[(id)c0.CGColor, (id)c1.CGColor, (id)c2.CGColor], locs);
        CGContextDrawLinearGradient(g, grad, CGPointMake(4, 2), CGPointMake(44, 46), 0);
        CGGradientRelease(grad);

        // Soft upper-left glass specular sheen.
        UIColor *g0 = [UIColor colorWithWhite:1.0 alpha:0.34];
        UIColor *g1 = [UIColor colorWithWhite:1.0 alpha:0.0];
        CGGradientRef glow = CGGradientCreateWithColors(rgb, (__bridge CFArrayRef)@[(id)g0.CGColor, (id)g1.CGColor], NULL);
        CGContextDrawRadialGradient(g, glow, CGPointMake(16, 12), 1, CGPointMake(18, 16), 24, 0);
        CGGradientRelease(glow);
        CGColorSpaceRelease(rgb);

        // Slim tilted orbital ring.
        CGContextSaveGState(g);
        CGContextTranslateCTM(g, 24.0, 24.0);
        CGContextRotateCTM(g, -0.52);
        [[UIColor colorWithWhite:1.0 alpha:0.72] setStroke];
        UIBezierPath *ring = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(-16.5, -6.2, 33.0, 12.4)];
        ring.lineWidth = 1.65;
        [ring stroke];
        // Tiny orbiting spark.
        [[UIColor colorWithWhite:1.0 alpha:0.96] setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(11.6, -7.0, 4.2, 4.2)] fill];
        CGContextRestoreGState(g);

        // Centered crisp 4-point star emblem.
        UIBezierPath *star = [UIBezierPath bezierPath];
        CGFloat cx = 24.0, cy = 24.0, r = 10.6;
        [star moveToPoint:CGPointMake(cx, cy - r)];
        [star addQuadCurveToPoint:CGPointMake(cx + r, cy) controlPoint:CGPointMake(cx + 2.2, cy - 2.2)];
        [star addQuadCurveToPoint:CGPointMake(cx, cy + r) controlPoint:CGPointMake(cx + 2.2, cy + 2.2)];
        [star addQuadCurveToPoint:CGPointMake(cx - r, cy) controlPoint:CGPointMake(cx - 2.2, cy + 2.2)];
        [star addQuadCurveToPoint:CGPointMake(cx, cy - r) controlPoint:CGPointMake(cx - 2.2, cy - 2.2)];
        [star closePath];
        [UIColor.whiteColor setFill];
        [star fill];
        CGContextRestoreGState(g);

        // Delicate inner glass rim highlight.
        [[UIColor colorWithWhite:1.0 alpha:0.34] setStroke];
        UIBezierPath *rim = [UIBezierPath bezierPathWithOvalInRect:CGRectInset(circle, 0.5, 0.5)];
        rim.lineWidth = 1.0;
        [rim stroke];
    }];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

static UIImage *OptionBadgeImage(NSString *symbol, UITraitCollection *traits) {
    UIColor *bg = [AccentSoftColor() resolvedColorWithTraitCollection:traits];
    UIColor *fg = [AccentColor() resolvedColorWithTraitCollection:traits];
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat preferredFormat];
    fmt.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(30, 30) format:fmt];
    UIImage *img = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [bg setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 30, 30) cornerRadius:8.5] fill];
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:14.5 weight:UIImageSymbolWeightMedium];
        UIImage *glyph = [[UIImage systemImageNamed:symbol withConfiguration:cfg] imageWithTintColor:fg renderingMode:UIImageRenderingModeAlwaysOriginal];
        CGSize gs = glyph.size;
        [glyph drawInRect:CGRectMake((30.0 - gs.width)/2.0, (30.0 - gs.height)/2.0, gs.width, gs.height)];
    }];
    return [img imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

@protocol STPanelRouting <NSObject>
- (void)showPage:(UITableViewController *)page;
@end

@interface STMenu : UITableViewController <UISearchBarDelegate>
- (void)refreshMenu;
@property (copy) NSArray<STGroup *> *groups;
@property (strong) STGroup *detail;
@property (strong) UISearchBar *search;
@property (copy) NSArray<NSArray<STOption *> *> *sections;
@property (copy) NSArray<NSString *> *headings;
@end

@implementation STMenu

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 56;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.tableView.backgroundColor = PanelColor();
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleSingleLine;
    self.tableView.separatorColor = DividerColor();
    self.tableView.separatorInset = UIEdgeInsetsMake(0, 58, 0, 16);
    self.tableView.sectionFooterHeight = 4;
    self.tableView.sectionHeaderTopPadding = 4;
    self.tableView.cellLayoutMarginsFollowReadableWidth = NO;
    self.groups = Catalog();
    self.detail = self.groups.firstObject;
    self.search = [[UISearchBar alloc] initWithFrame:CGRectMake(0,0,self.view.bounds.size.width,52)];
    self.search.searchBarStyle = UISearchBarStyleMinimal;
    self.search.placeholder = @"搜索全部功能";
    self.search.delegate = self;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onConfigImported)
                                                 name:kSoulConfigDidImportNotification object:nil];
    [self refreshMenu];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)onConfigImported {
    [self.tableView reloadData];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.tableView reloadData];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (previous.userInterfaceStyle != self.traitCollection.userInterfaceStyle) {
        [self.tableView reloadData];
    }
}

- (void)refreshMenu {
    NSString *query = [self.search.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSMutableArray<NSString *> *titles = [NSMutableArray array];
    NSMutableArray<NSMutableArray *> *sections = [NSMutableArray array];
    void (^append)(NSString *, STOption *) = ^(NSString *title, STOption *row) {
        if (![titles.lastObject isEqualToString:title]) {
            [titles addObject:title];
            [sections addObject:[NSMutableArray array]];
        }
        [sections.lastObject addObject:row];
    };
    if (!query.length) {
        for (STOption *item in self.detail.options) append(item.section, item);
    } else {
        for (STGroup *group in self.groups) {
            for (STOption *item in group.options) {
                if ([item.title localizedCaseInsensitiveContainsString:query] ||
                    [item.hint localizedCaseInsensitiveContainsString:query] ||
                    [item.section localizedCaseInsensitiveContainsString:query] ||
                    [group.title localizedCaseInsensitiveContainsString:query])
                    append(group.title, item);
            }
        }
    }
    self.sections = sections;
    self.headings = titles;
    if (!sections.count) {
        UILabel *empty = [UILabel new];
        empty.text = @"没有匹配的功能";
        empty.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
        empty.textAlignment = NSTextAlignmentCenter;
        empty.textColor = UIColor.secondaryLabelColor;
        self.tableView.backgroundView = empty;
    } else {
        self.tableView.backgroundView = nil;
    }
    [self.tableView reloadData];
}

- (void)searchBar:(UISearchBar *)bar textDidChange:(NSString *)text { [self refreshMenu]; }
- (void)searchBarSearchButtonClicked:(UISearchBar *)bar { [bar resignFirstResponder]; }

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {
    return self.sections.count;
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return self.sections[section].count;
}

- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section {
    return 36;
}

- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section {
    UIView *header = [UIView new];
    UILabel *title = [UILabel new];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    title.text = self.headings[section];
    title.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    title.textColor = UIColor.secondaryLabelColor;
    title.accessibilityTraits = UIAccessibilityTraitHeader;
    [header addSubview:title];
    [NSLayoutConstraint activateConstraints:@[
        [title.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:20],
        [title.bottomAnchor constraintEqualToAnchor:header.bottomAnchor constant:-8]
    ]];
    return header;
}

static NSString *IconForOption(NSString *key) {
    static NSDictionary *symbols;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        symbols = @{ kSoulDiceEnabled:@"die.face.5", kSoulMessageTime:@"clock", kSoulAutoVoiceText:@"waveform",
            kSoulAntiRecall:@"arrow.uturn.backward.circle", kSoulOwnRecall:@"clock.arrow.circlepath",
            kSoulNoCloseFriend:@"person.2", kSoulGiftFree:@"gift", kSoulEtiquetteFree:@"star",
            kSoulBlockRead:@"envelope", kSoulBlockInput:@"keyboard", kSoulBlockScreenshotAudit:@"camera.viewfinder",
            kSoulClearNotif:@"bell.slash", kSoulSaveNoWM:@"photo", kSoulShareHome:@"person.crop.circle",
            kSoulPickerFree:@"rectangle.stack", kSoulSnapUnlock:@"timer", kSoulNoSplashAd:@"rectangle.portrait",
            kSoulNoAds:@"nosign", kSoulPurifyUI:@"sparkles", kSoulNoTeenPopup:@"figure.and.child.holdinghands",
            kSoulMuteMatchBgm:@"speaker.slash", kSoulVoiceUnlock:@"mic",
            kBackupActionKey:@"arrow.up.arrow.down.circle", kSoulDebugLog:@"doc.text" };
    });
    return symbols[key] ?: @"circle";
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    STOption *item = self.sections[path.section][path.row];
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIListContentConfiguration *label = [UIListContentConfiguration subtitleCellConfiguration];
    label.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(12, 16, 12, 16);
    label.text = item.title;
    label.textProperties.font = [UIFont systemFontOfSize:15.5 weight:UIFontWeightMedium];
    label.textProperties.color = UIColor.labelColor;
    label.image = OptionBadgeImage(IconForOption(item.key), self.traitCollection);
    label.imageToTextPadding = 12;
    cell.backgroundColor = CardColor();
    if ([item.key isEqual:kSoulMessageTime]) {
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        label.secondaryText = Enabled(item) ? SoulFormatTime(NSDate.date, SoulTimeStyle()) : @"关闭";
        label.secondaryTextProperties.font = Enabled(item)
            ? [UIFont monospacedDigitSystemFontOfSize:12.5 weight:UIFontWeightRegular]
            : [UIFont systemFontOfSize:12.5];
        label.secondaryTextProperties.color = Enabled(item) ? AccentColor() : UIColor.secondaryLabelColor;
        label.textToSecondaryTextVerticalPadding = 3;
        cell.contentConfiguration = label;
        return cell;
    }
    if ([item.key isEqual:kSoulPurifyUI]) {
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        label.secondaryText = Enabled(item) ? @"开启 · 点击自定义" : @"关闭";
        label.secondaryTextProperties.font = [UIFont systemFontOfSize:12.5];
        label.secondaryTextProperties.color = Enabled(item) ? AccentColor() : UIColor.secondaryLabelColor;
        label.textToSecondaryTextVerticalPadding = 3;
        cell.contentConfiguration = label;
        return cell;
    }
    if ([item.key isEqual:kBackupActionKey]) {
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        label.secondaryText = item.hint;
        label.secondaryTextProperties.font = [UIFont systemFontOfSize:12];
        label.secondaryTextProperties.numberOfLines = 0;
        label.secondaryTextProperties.color = UIColor.secondaryLabelColor;
        label.textToSecondaryTextVerticalPadding = 3;
        cell.contentConfiguration = label;
        return cell;
    }
    if (item.hint.length) {
        label.secondaryText = item.hint;
        label.secondaryTextProperties.font = [UIFont systemFontOfSize:12];
        label.secondaryTextProperties.numberOfLines = 0;
        label.secondaryTextProperties.color = UIColor.secondaryLabelColor;
        label.textToSecondaryTextVerticalPadding = 3;
    }
    UISwitch *toggle = [UISwitch new];
    toggle.accessibilityLabel = item.title;
    toggle.accessibilityHint = item.hint;
    toggle.onTintColor = STPalette(0x00b4a2, 0x00a896);
    toggle.transform = CGAffineTransformMakeScale(0.92, 0.92);
    toggle.on = Enabled(item);
    [toggle addAction:[UIAction actionWithHandler:^(UIAction *action) {
        UISwitch *sender = action.sender;
        SoulSetDef(item.key, sender.isOn);
    }] forControlEvents:UIControlEventValueChanged];
    cell.accessoryView = toggle;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.contentConfiguration = label;
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    STOption *item = self.sections[path.section][path.row];
    UITableViewController *next = nil;
    if ([item.key isEqual:kSoulMessageTime]) {
        next = [[STTimeOptions alloc] initWithStyle:UITableViewStyleInsetGrouped];
    } else if ([item.key isEqual:kSoulPurifyUI]) {
        next = [[STPurifyOptions alloc] initWithStyle:UITableViewStyleInsetGrouped];
    } else if ([item.key isEqual:kBackupActionKey]) {
        next = [[STBackupOptions alloc] initWithStyle:UITableViewStyleInsetGrouped];
    }
    if (!next) return;
    [self.search resignFirstResponder];
    [(id<STPanelRouting>)self.parentViewController showPage:next];
}
@end

// The backdrop is a sibling behind the floating card. Taps inside the
// card, including table padding and the search field, never reach it.
@interface STSettingsOverlay : UIViewController <STPanelRouting>
@property (strong) UIView *card;
@property (strong) UIView *cardShadow;
@property (strong) UILabel *heading;
@property (strong) UIButton *back;
@property (strong) NSMutableArray<UITableViewController *> *pages;
@property (strong) UIView *body;
@property (strong) UIView *brand;
@property (strong) UIView *categoryBar;
@property (strong) UIButton *findButton;
@property (strong) NSLayoutConstraint *bodyTop;
@property (strong) UIStackView *tabs;
@property (copy) NSArray<UIButton *> *buttons;
@property (assign) BOOL didAnimateIn;
@end

@implementation STSettingsOverlay
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.clearColor;
    UIControl *backdrop = [[UIControl alloc] initWithFrame:self.view.bounds];
    backdrop.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    backdrop.backgroundColor = [UIColor colorWithWhite:0 alpha:0.52];
    backdrop.isAccessibilityElement = YES;
    backdrop.accessibilityTraits = UIAccessibilityTraitButton;
    backdrop.accessibilityLabel = @"关闭助手";
    [backdrop addTarget:self action:@selector(closePanel) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:backdrop];

    STMenu *root = [[STMenu alloc] initWithStyle:UITableViewStyleInsetGrouped];
    self.pages = [NSMutableArray array];

    UIView *cardShadow = [UIView new];
    self.cardShadow = cardShadow;
    cardShadow.translatesAutoresizingMaskIntoConstraints = NO;
    cardShadow.userInteractionEnabled = NO;
    cardShadow.backgroundColor = PanelColor();
    cardShadow.layer.cornerRadius = 22;
    cardShadow.layer.cornerCurve = kCACornerCurveContinuous;
    cardShadow.layer.shadowColor = UIColor.blackColor.CGColor;
    cardShadow.layer.shadowOpacity = 0.24;
    cardShadow.layer.shadowRadius = 26;
    cardShadow.layer.shadowOffset = CGSizeMake(0, 10);
    [self.view addSubview:cardShadow];

    UIView *card = [UIView new];
    self.card = card;
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.layer.cornerRadius = 22;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.borderWidth = 0.5;
    card.layer.borderColor = [STPalette(0xdce0e6, 0x2f343f) resolvedColorWithTraitCollection:self.traitCollection].CGColor;
    card.clipsToBounds = YES;
    card.backgroundColor = PanelColor();
    [self.view addSubview:card];

    UILabel *heading = [UILabel new];
    self.heading = heading;
    heading.translatesAutoresizingMaskIntoConstraints = NO;
    heading.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleHeadline]
                    scaledFontForFont:[UIFont systemFontOfSize:18 weight:UIFontWeightSemibold] maximumPointSize:24];
    heading.adjustsFontForContentSizeCategory = YES;
    heading.textColor = UIColor.labelColor;
    heading.textAlignment = NSTextAlignmentCenter;
    heading.accessibilityTraits = UIAccessibilityTraitHeader;
    heading.adjustsFontSizeToFitWidth = YES;
    heading.minimumScaleFactor = 0.78;
    [card addSubview:heading];

    UIButton *back = [UIButton buttonWithType:UIButtonTypeSystem];
    self.back = back;
    back.translatesAutoresizingMaskIntoConstraints = NO;
    back.accessibilityLabel = @"返回";
    back.tintColor = UIColor.labelColor;
    [back setImage:[UIImage systemImageNamed:@"chevron.backward" withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightSemibold]]
        forState:UIControlStateNormal];
    [back addTarget:self action:@selector(goBack) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:back];
    back.hidden = YES;

    UIView *brand = [UIView new];
    self.brand = brand;
    brand.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:brand];
    UILabel *wordmark = [UILabel new];
    wordmark.translatesAutoresizingMaskIntoConstraints = NO;
    NSMutableAttributedString *name = [[NSMutableAttributedString alloc] initWithString:@"Soul Tweak ✦"
        attributes:@{NSFontAttributeName:[UIFont systemFontOfSize:22 weight:UIFontWeightBold],
                     NSForegroundColorAttributeName:UIColor.labelColor,
                     NSKernAttributeName:@(-0.4)}];
    [name addAttribute:NSForegroundColorAttributeName value:AccentColor() range:NSMakeRange(5, 7)];
    [name addAttributes:@{NSFontAttributeName:[UIFont systemFontOfSize:12 weight:UIFontWeightBold],
                          NSBaselineOffsetAttributeName:@4} range:NSMakeRange(11, 1)];
    wordmark.attributedText = name;
    wordmark.minimumScaleFactor = 0.8;
    wordmark.adjustsFontSizeToFitWidth = YES;
    [brand addSubview:wordmark];

    UIButton *help = [UIButton buttonWithType:UIButtonTypeSystem];
    help.translatesAutoresizingMaskIntoConstraints = NO;
    help.accessibilityLabel = @"使用说明";
    help.tintColor = UIColor.secondaryLabelColor;
    help.backgroundColor = TrackColor();
    help.layer.cornerRadius = 16;
    [help setImage:[UIImage systemImageNamed:@"questionmark" withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold]]
          forState:UIControlStateNormal];
    [help addTarget:self action:@selector(showHelp) forControlEvents:UIControlEventTouchUpInside];
    [brand addSubview:help];

    UIView *bar = [UIView new];
    self.categoryBar = bar;
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:bar];
    UIStackView *tabs = [UIStackView new];
    self.tabs = tabs;
    tabs.translatesAutoresizingMaskIntoConstraints = NO;
    tabs.distribution = UIStackViewDistributionFillEqually;
    tabs.spacing = 2;
    tabs.backgroundColor = TrackColor();
    tabs.layer.cornerRadius = 29;
    tabs.layer.cornerCurve = kCACornerCurveContinuous;
    tabs.layoutMarginsRelativeArrangement = YES;
    tabs.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(4, 4, 4, 4);
    [bar addSubview:tabs];

    UIButton *find = [UIButton buttonWithType:UIButtonTypeSystem];
    self.findButton = find;
    find.translatesAutoresizingMaskIntoConstraints = NO;
    find.tintColor = UIColor.secondaryLabelColor;
    find.backgroundColor = TrackColor();
    find.layer.cornerRadius = 25;
    find.accessibilityLabel = @"搜索全部功能";
    [find setImage:[UIImage systemImageNamed:@"magnifyingglass" withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightMedium]]
          forState:UIControlStateNormal];
    [find addTarget:self action:@selector(toggleSearch) forControlEvents:UIControlEventTouchUpInside];
    [bar addSubview:find];

    [root loadViewIfNeeded];
    root.search.translatesAutoresizingMaskIntoConstraints = NO;
    root.search.hidden = YES;
    [bar addSubview:root.search];

    UIView *footerBar = [UIView new];
    footerBar.translatesAutoresizingMaskIntoConstraints = NO;
    footerBar.backgroundColor = PanelColor();
    [card addSubview:footerBar];
    UIView *footerLine = [UIView new];
    footerLine.translatesAutoresizingMaskIntoConstraints = NO;
    footerLine.backgroundColor = DividerColor();
    [footerBar addSubview:footerLine];

    UIButton *done = [UIButton buttonWithType:UIButtonTypeSystem];
    done.translatesAutoresizingMaskIntoConstraints = NO;
    done.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    [done setTitle:@"完成" forState:UIControlStateNormal];
    [done setTitleColor:AccentColor() forState:UIControlStateNormal];
    done.backgroundColor = AccentSoftColor();
    done.layer.cornerRadius = 17;
    done.layer.cornerCurve = kCACornerCurveContinuous;
    [done addTarget:self action:@selector(closePanel) forControlEvents:UIControlEventTouchUpInside];
    [footerBar addSubview:done];

    UIView *body = [UIView new];
    self.body = body;
    body.translatesAutoresizingMaskIntoConstraints = NO;
    body.clipsToBounds = YES;
    [card addSubview:body];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    UILayoutGuide *space = [UILayoutGuide new];
    [self.view addLayoutGuide:space];
    NSLayoutConstraint *height = [card.heightAnchor constraintEqualToAnchor:self.view.heightAnchor multiplier:0.82];
    height.priority = UILayoutPriorityDefaultHigh;
    self.bodyTop = [body.topAnchor constraintEqualToAnchor:card.topAnchor constant:128];
    [NSLayoutConstraint activateConstraints:@[
        [cardShadow.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],
        [cardShadow.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
        [cardShadow.topAnchor constraintEqualToAnchor:card.topAnchor],
        [cardShadow.bottomAnchor constraintEqualToAnchor:card.bottomAnchor],
        [heading.topAnchor constraintEqualToAnchor:card.topAnchor],
        [heading.heightAnchor constraintEqualToConstant:64],
        [heading.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:52],
        [heading.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-52],
        [back.centerYAnchor constraintEqualToAnchor:heading.centerYAnchor],
        [back.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:4],
        [back.widthAnchor constraintEqualToConstant:48],
        [back.heightAnchor constraintEqualToConstant:48],
        [brand.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:18],
        [brand.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [brand.topAnchor constraintEqualToAnchor:card.topAnchor],
        [brand.heightAnchor constraintEqualToConstant:62],
        [wordmark.leadingAnchor constraintEqualToAnchor:brand.leadingAnchor],
        [wordmark.centerYAnchor constraintEqualToAnchor:brand.centerYAnchor constant:2],
        [wordmark.trailingAnchor constraintLessThanOrEqualToAnchor:help.leadingAnchor constant:-12],
        [help.trailingAnchor constraintEqualToAnchor:brand.trailingAnchor],
        [help.centerYAnchor constraintEqualToAnchor:wordmark.centerYAnchor],
        [help.heightAnchor constraintEqualToConstant:32],
        [help.widthAnchor constraintEqualToConstant:32],
        [bar.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [bar.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
        [bar.heightAnchor constraintEqualToConstant:58],
        [bar.bottomAnchor constraintEqualToAnchor:body.topAnchor constant:-6],
        [tabs.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor],
        [tabs.trailingAnchor constraintEqualToAnchor:find.leadingAnchor constant:-10],
        [tabs.topAnchor constraintEqualToAnchor:bar.topAnchor],
        [tabs.bottomAnchor constraintEqualToAnchor:bar.bottomAnchor],
        [find.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor],
        [find.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
        [find.widthAnchor constraintEqualToConstant:50],
        [find.heightAnchor constraintEqualToConstant:50],
        [root.search.leadingAnchor constraintEqualToAnchor:tabs.leadingAnchor],
        [root.search.trailingAnchor constraintEqualToAnchor:tabs.trailingAnchor],
        [root.search.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
        [footerBar.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],
        [footerBar.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
        [footerBar.bottomAnchor constraintEqualToAnchor:card.bottomAnchor],
        [footerBar.heightAnchor constraintEqualToConstant:54],
        [footerLine.topAnchor constraintEqualToAnchor:footerBar.topAnchor],
        [footerLine.leadingAnchor constraintEqualToAnchor:footerBar.leadingAnchor],
        [footerLine.trailingAnchor constraintEqualToAnchor:footerBar.trailingAnchor],
        [footerLine.heightAnchor constraintEqualToConstant:0.5],
        [done.centerYAnchor constraintEqualToAnchor:footerBar.centerYAnchor],
        [done.trailingAnchor constraintEqualToAnchor:footerBar.trailingAnchor constant:-16],
        [done.heightAnchor constraintEqualToConstant:34],
        [done.widthAnchor constraintEqualToConstant:72],
        self.bodyTop,
        [body.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],
        [body.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
        [body.bottomAnchor constraintEqualToAnchor:footerBar.topAnchor],
        [space.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [space.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor],
        [space.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [space.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [card.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:11],
        [card.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-11],
        [card.centerYAnchor constraintEqualToAnchor:space.centerYAnchor],
        [card.heightAnchor constraintLessThanOrEqualToConstant:840],
        [card.heightAnchor constraintLessThanOrEqualToAnchor:space.heightAnchor constant:-16],
        height
    ]];
    [self showPage:root];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (self.didAnimateIn || UIAccessibilityIsReduceMotionEnabled()) return;
    self.didAnimateIn = YES;
    CGAffineTransform start = CGAffineTransformMakeScale(0.95, 0.95);
    self.card.transform = start;
    self.cardShadow.transform = start;
    self.card.alpha = 0;
    self.cardShadow.alpha = 0;
    [UIView animateWithDuration:0.32 delay:0 usingSpringWithDamping:0.92 initialSpringVelocity:0.2
                        options:UIViewAnimationOptionAllowUserInteraction animations:^{
        self.card.transform = CGAffineTransformIdentity;
        self.cardShadow.transform = CGAffineTransformIdentity;
        self.card.alpha = 1;
        self.cardShadow.alpha = 1;
    } completion:nil];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    self.card.layer.borderColor = [STPalette(0xdce0e6, 0x2f343f) resolvedColorWithTraitCollection:self.traitCollection].CGColor;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (!self.bodyTop || self.categoryBar.hidden) return;
    BOOL compact = self.body.superview.bounds.size.height < 320;
    self.brand.hidden = compact;
    CGFloat top = compact ? 70 : 128;
    if (self.bodyTop.constant != top) self.bodyTop.constant = top;
}

- (void)showHelp {
    UIAlertController *info = [UIAlertController alertControllerWithTitle:@"Soul Tweak"
        message:@"轻点分类切换功能，点放大镜搜索全部设置，所有开关会自动保存。点窗外或「完成」关闭面板。\n\n入口方式：\n1. 主界面长按底部「自己 / 我」标签\n2. 在 SOUL 设置页点击右下角星芒悬浮球（可拖动贴边）"
        preferredStyle:UIAlertControllerStyleAlert];
    [info addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:info animated:YES completion:nil];
}

- (void)toggleSearch {
    if (![self.pages.lastObject isKindOfClass:STMenu.class]) return;
    STMenu *menu = (STMenu *)self.pages.lastObject;
    BOOL opening = menu.search.hidden;
    self.tabs.hidden = opening;
    menu.search.hidden = !opening;
    self.findButton.accessibilityLabel = opening ? @"退出搜索" : @"搜索全部功能";
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightMedium];
    [self.findButton setImage:[UIImage systemImageNamed:opening ? @"xmark" : @"magnifyingglass" withConfiguration:cfg]
                     forState:UIControlStateNormal];
    if (opening) {
        [menu.search becomeFirstResponder];
    } else {
        [menu.search resignFirstResponder];
        menu.search.text = @"";
        [menu refreshMenu];
    }
    [menu.tableView setContentOffset:CGPointZero animated:NO];
}

- (void)showPage:(UITableViewController *)page {
    if (!page || self.isBeingDismissed) return;
    UITableViewController *old = self.pages.lastObject;
    BOOL goingBack = [self.pages containsObject:page];
    if (old == page) return;
    if (old) {
        [old.view endEditing:YES];
        [old willMoveToParentViewController:nil];
        [old.view removeFromSuperview];
        [old removeFromParentViewController];
    }
    if (goingBack) [self.pages removeLastObject];
    else [self.pages addObject:page];

    [self addChildViewController:page];
    [self.view layoutIfNeeded];
    page.view.frame = self.body.bounds;
    page.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.body addSubview:page.view];
    [page didMoveToParentViewController:self];
    [page.tableView reloadData];
    self.back.hidden = self.pages.count == 1;

    STMenu *menu = [page isKindOfClass:STMenu.class] ? (STMenu *)page : nil;
    self.categoryBar.hidden = (menu == nil);
    self.heading.hidden = (menu != nil);
    self.heading.text = menu ? nil : page.title;
    page.tableView.backgroundColor = PanelColor();
    self.bodyTop.constant = menu ? 128 : 64;
    self.brand.hidden = !menu;
    [self.view setNeedsLayout];
    if (menu) [self buildTabs:menu];
    if (old && !UIAccessibilityIsReduceMotionEnabled()) {
        self.body.alpha = 0.55;
        [UIView animateWithDuration:0.18 animations:^{ self.body.alpha = 1; }];
    }
}

- (void)goBack {
    NSUInteger count = self.pages.count;
    if (count > 1) [self showPage:self.pages[count - 2]];
}

- (void)buildTabs:(STMenu *)menu {
    for (UIButton *button in self.buttons) [button removeFromSuperview];
    NSMutableArray *buttons = [NSMutableArray array];
    for (STGroup *group in menu.groups) {
        UIButtonConfiguration *config = [UIButtonConfiguration plainButtonConfiguration];
        config.imagePlacement = NSDirectionalRectEdgeTop;
        config.imagePadding = 3.5;
        config.contentInsets = NSDirectionalEdgeInsetsMake(3, 0, 3, 0);
        config.image = [UIImage systemImageNamed:group.symbol withConfiguration:
                        [UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightMedium]];
        config.attributedTitle = [[NSAttributedString alloc] initWithString:group.title attributes:@{
            NSFontAttributeName: [UIFont systemFontOfSize:10 weight:UIFontWeightMedium]
        }];
        UIButton *button = [UIButton buttonWithConfiguration:config primaryAction:nil];
        button.tag = buttons.count;
        button.accessibilityLabel = group.title;
        button.titleLabel.adjustsFontSizeToFitWidth = YES;
        button.titleLabel.minimumScaleFactor = 0.8;
        button.layer.cornerRadius = 25;
        button.layer.cornerCurve = kCACornerCurveContinuous;
        button.layer.shadowColor = UIColor.blackColor.CGColor;
        button.layer.shadowOffset = CGSizeMake(0, 1.5);
        button.layer.shadowRadius = 4;
        [button addTarget:self action:@selector(selectTab:) forControlEvents:UIControlEventTouchUpInside];
        [self.tabs addArrangedSubview:button];
        [buttons addObject:button];
    }
    self.buttons = buttons;
    [self highlightTab:menu];
}

- (void)highlightTab:(STMenu *)menu {
    for (UIButton *button in self.buttons) {
        STGroup *group = menu.groups[button.tag];
        BOOL active = group == menu.detail;
        button.backgroundColor = active ? STPalette(0xffffff, 0x343a46) : UIColor.clearColor;
        button.layer.shadowOpacity = active ? 0.08 : 0.0;
        UIButtonConfiguration *config = button.configuration;
        config.baseForegroundColor = active ? AccentColor() : UIColor.secondaryLabelColor;
        config.attributedTitle = [[NSAttributedString alloc] initWithString:group.title attributes:@{
            NSFontAttributeName: [UIFont systemFontOfSize:10 weight:active ? UIFontWeightSemibold : UIFontWeightMedium]
        }];
        config.imageColorTransformer = ^UIColor *(UIColor *input) {
            return active ? AccentColor() : UIColor.secondaryLabelColor;
        };
        button.configuration = config;
        button.accessibilityTraits = UIAccessibilityTraitButton | (active ? UIAccessibilityTraitSelected : 0);
    }
}

- (void)selectTab:(UIButton *)sender {
    if (![self.pages.lastObject isKindOfClass:STMenu.class]) return;
    STMenu *menu = (STMenu *)self.pages.lastObject;
    if (!menu.detail || sender.tag >= (NSInteger)menu.groups.count) return;
    [menu.search resignFirstResponder];
    menu.search.text = @"";
    menu.detail = menu.groups[sender.tag];
    UISelectionFeedbackGenerator *fb = [UISelectionFeedbackGenerator new];
    [fb selectionChanged];
    [menu refreshMenu];
    [menu.tableView setContentOffset:CGPointMake(0, -menu.tableView.adjustedContentInset.top) animated:NO];
    if (UIAccessibilityIsReduceMotionEnabled()) {
        [self highlightTab:menu];
    } else {
        [UIView animateWithDuration:0.18 animations:^{ [self highlightTab:menu]; }];
    }
}

- (void)closePanel {
    if (self.isBeingDismissed) return;
    [self.view endEditing:YES];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (BOOL)accessibilityPerformEscape {
    [self closePanel];
    return YES;
}
@end

static void PresentSettings(UIViewController *vc) {
    if (!vc || !vc.view.window || vc.presentedViewController || vc.isBeingDismissed) return;
    if ([vc isKindOfClass:STSettingsOverlay.class]) return;
    STSettingsOverlay *overlay = [STSettingsOverlay new];
    overlay.overrideUserInterfaceStyle = SoulAppDark() ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    overlay.modalPresentationStyle = UIModalPresentationOverFullScreen;
    overlay.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    [vc presentViewController:overlay animated:YES completion:nil];
}

void SoulPresentSettings(UIViewController *vc) {
    UIViewController *target = vc ?: SoulTopViewController();
    while (target.presentedViewController && !target.presentedViewController.isBeingDismissed) {
        target = target.presentedViewController;
    }
    PresentSettings(target);
}

#pragma mark - 主界面底部「我」标签长按入口

static char tabLongPressHelperKey;

@interface STTabBarLongPressHelper : NSObject <UIGestureRecognizerDelegate>
@property (weak) UITabBarController *tabController;
@property (weak) UILongPressGestureRecognizer *gesture;
@end

@implementation STTabBarLongPressHelper
- (void)handleLongPress:(UILongPressGestureRecognizer *)gr {
    if (gr.state != UIGestureRecognizerStateBegan) return;
    UIView *bar = gr.view ?: self.tabController.tabBar;
    if (!bar || bar.hidden || bar.alpha < 0.01 || bar.bounds.size.width < 40) return;
    NSInteger count = [bar isKindOfClass:UITabBar.class] ? (NSInteger)((UITabBar *)bar).items.count : 5;
    if (count < 4) count = 5;
    CGPoint pt = [gr locationInView:bar];
    CGFloat minX = bar.bounds.size.width * ((CGFloat)(count - 1) / (CGFloat)count);
    if (pt.x < minX || pt.y < 0 || pt.y > bar.bounds.size.height) return;
    UIImpactFeedbackGenerator *haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
    [haptic impactOccurred];
    SoulPresentSettings(self.tabController);
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    return YES;
}
@end

static void InstallTabBarLongPressOnView(UIView *bar, UITabBarController *tabVC) {
    if (!bar || ![bar isKindOfClass:UIView.class]) return;
    STTabBarLongPressHelper *helper = objc_getAssociatedObject(bar, &tabLongPressHelperKey);
    if (helper && helper.gesture.view == bar) {
        helper.tabController = tabVC;
        return;
    }
    helper = [STTabBarLongPressHelper new];
    helper.tabController = tabVC;
    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:helper action:@selector(handleLongPress:)];
    lp.minimumPressDuration = 0.45;
    lp.cancelsTouchesInView = NO;
    lp.delegate = helper;
    helper.gesture = lp;
    [bar addGestureRecognizer:lp];
    objc_setAssociatedObject(bar, &tabLongPressHelperKey, helper, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static UIView *ReadTabBarIvar(id obj, const char *name) {
    Ivar ivar = class_getInstanceVariable([obj class], name);
    if (!ivar) return nil;
    id v = object_getIvar(obj, ivar);
    return [v isKindOfClass:UIView.class] ? (UIView *)v : nil;
}

void SoulInstallTabLongPress(UITabBarController *tabVC) {
    if (!tabVC || ![tabVC isKindOfClass:UITabBarController.class]) return;
    InstallTabBarLongPressOnView(tabVC.tabBar, tabVC);
    SEL customSel = NSSelectorFromString(@"customTabBarView");
    if ([tabVC respondsToSelector:customSel]) {
        id v = ((id (*)(id, SEL))objc_msgSend)(tabVC, customSel);
        if ([v isKindOfClass:UIView.class]) InstallTabBarLongPressOnView((UIView *)v, tabVC);
    }
    InstallTabBarLongPressOnView(ReadTabBarIvar(tabVC, "_customTabBar"), tabVC);
    InstallTabBarLongPressOnView(ReadTabBarIvar(tabVC, "_cusTab25"), tabVC);
}

#pragma mark - 设置页悬浮入口

static char entryKey;

// Keep the hit area limited to the button. The web page receives all other touches.
@interface STFloatingEntry : UIButton
@property (weak) UIViewController *owner;
@property (strong) NSLayoutConstraint *horizontal;
@property (strong) NSLayoutConstraint *vertical;
@property CGPoint dragOrigin;
@end

@implementation STFloatingEntry
- (void)openMenu {
    PresentSettings(self.owner);
}

- (void)pressDown {
    if (UIAccessibilityIsReduceMotionEnabled()) return;
    [UIView animateWithDuration:0.12 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
        self.transform = CGAffineTransformMakeScale(0.90, 0.90);
    } completion:nil];
}

- (void)pressUp {
    if (UIAccessibilityIsReduceMotionEnabled()) { self.transform = CGAffineTransformIdentity; return; }
    [UIView animateWithDuration:0.28 delay:0 usingSpringWithDamping:0.72 initialSpringVelocity:0.3
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
        self.transform = CGAffineTransformIdentity;
    } completion:nil];
}

- (void)moveEntry:(UIPanGestureRecognizer *)pan {
    UIView *host = self.superview;
    CGRect safe = host.safeAreaLayoutGuide.layoutFrame;
    if (pan.state == UIGestureRecognizerStateBegan) {
        self.dragOrigin = self.center;
        [self pressDown];
    }
    CGPoint offset = [pan translationInView:host];
    CGFloat left = CGRectGetMinX(safe) + 36;
    CGFloat right = MAX(left, CGRectGetMaxX(safe) - 36);
    CGFloat top = CGRectGetMinY(safe) + 76;
    CGFloat bottom = MAX(top, CGRectGetMaxY(safe) - 36);
    CGFloat x = MIN(right, MAX(left, self.dragOrigin.x + offset.x));
    CGFloat y = MIN(bottom, MAX(top, self.dragOrigin.y + offset.y));
    BOOL ended = pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled;
    if (ended) {
        x = x < CGRectGetMidX(safe) ? left : right;
        [self pressUp];
    }
    self.horizontal.constant = x - CGRectGetMaxX(safe);
    self.vertical.constant = y - CGRectGetMaxY(safe);
    if (ended && !UIAccessibilityIsReduceMotionEnabled()) {
        [UIView animateWithDuration:0.38 delay:0 usingSpringWithDamping:0.82 initialSpringVelocity:0.4
                            options:UIViewAnimationOptionBeginFromCurrentState animations:^{
            [host layoutIfNeeded];
        } completion:nil];
    } else {
        [host layoutIfNeeded];
    }
}
@end

void SoulRemoveEntry(UIViewController *vc) {
    STFloatingEntry *button = objc_getAssociatedObject(vc, &entryKey);
    [button removeFromSuperview];
    objc_setAssociatedObject(vc, &entryKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void SoulInstallEntry(UIViewController *vc) {
    if (!vc) return;
    UIView *host = vc.view;
    STFloatingEntry *button = objc_getAssociatedObject(vc, &entryKey);
    if (button.superview == host) {
        [host bringSubviewToFront:button];
        return;
    }
    [button removeFromSuperview];
    button = [[STFloatingEntry alloc] initWithFrame:CGRectZero];
    button.owner = vc;
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [button setImage:Orbit(46) forState:UIControlStateNormal];
    button.accessibilityLabel = @"SOUL 助手";
    button.accessibilityHint = @"轻点打开，拖动可调整位置";
    button.layer.shadowColor = [UIColor colorWithRed:0.12 green:0.30 blue:0.55 alpha:1].CGColor;
    button.layer.shadowOffset = CGSizeMake(0, 4);
    button.layer.shadowRadius = 10;
    button.layer.shadowOpacity = 0.28;
    [button addTarget:button action:@selector(pressDown) forControlEvents:UIControlEventTouchDown];
    [button addTarget:button action:@selector(pressUp) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [button addTarget:button action:@selector(openMenu) forControlEvents:UIControlEventTouchUpInside];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:button action:@selector(moveEntry:)];
    pan.cancelsTouchesInView = YES;
    [button addGestureRecognizer:pan];
    [host addSubview:button];
    objc_setAssociatedObject(vc, &entryKey, button, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    UILayoutGuide *safe = host.safeAreaLayoutGuide;
    button.horizontal = [button.centerXAnchor constraintEqualToAnchor:safe.rightAnchor constant:-36];
    button.vertical = [button.centerYAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-108];
    button.horizontal.priority = UILayoutPriorityDefaultHigh;
    button.vertical.priority = UILayoutPriorityDefaultHigh;
    [NSLayoutConstraint activateConstraints:@[
        [button.widthAnchor constraintEqualToConstant:48],
        [button.heightAnchor constraintEqualToConstant:48],
        [button.centerXAnchor constraintGreaterThanOrEqualToAnchor:safe.leftAnchor constant:36],
        [button.centerXAnchor constraintLessThanOrEqualToAnchor:safe.rightAnchor constant:-36],
        [button.centerYAnchor constraintGreaterThanOrEqualToAnchor:safe.topAnchor constant:76],
        [button.centerYAnchor constraintLessThanOrEqualToAnchor:safe.bottomAnchor constant:-36],
        button.horizontal, button.vertical
    ]];
}
