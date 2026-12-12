#import <objc/runtime.h>
#import <objc/message.h>
#import "Settings.h"
#import "../Core/Config.h"

@interface SFXOption : NSObject
@property (copy) NSString *title, *key, *symbol, *hint;
@property BOOL initial;
@end
@implementation SFXOption
@end

@interface SFXGroup : NSObject
@property (copy) NSString *title, *symbol, *hint;
@property (strong) UIColor *color;
@property (copy) NSArray<SFXOption *> *options;
@end
@implementation SFXGroup
@end

static SFXOption *Option(NSString *title, NSString *key, BOOL initial, NSString *symbol, NSString *hint) {
    SFXOption *item = [SFXOption new];
    item.title = title;
    item.key = key;
    item.initial = initial;
    item.symbol = symbol;
    item.hint = hint;
    return item;
}

static SFXGroup *Group(NSString *title, NSString *symbol, UIColor *color, NSString *hint, NSArray *options) {
    SFXGroup *group = [SFXGroup new];
    group.title = title;
    group.symbol = symbol;
    group.color = color;
    group.hint = hint;
    group.options = options;
    return group;
}

static NSArray<SFXGroup *> *Catalog(void) {
    return @[
        Group(@"聊天互动", @"bubble.left.and.bubble.right.fill", UIColor.systemIndigoColor, @"骰子、语音与消息撤回", @[
            Option(@"骰子与猜拳", kDiceEnabledKey, NO, @"die.face.5.fill", @"发送前选择点数或手势，也可保留随机结果。"),
            Option(@"语音自动转文字", kFxAutoVoiceText, NO, @"waveform", @"仅处理私聊中显示的语音，群聊暂不支持。"),
            Option(@"消息防撤回", kFxAntiRecall, NO, @"arrow.uturn.backward.circle.fill", @"私聊和群聊共用这一项。"),
            Option(@"超时撤回自己的消息", kFxOwnRecall, YES, @"clock.arrow.circlepath", @"实验功能。仅影响本地菜单，可能导致闪退，建议关闭。"),
            Option(@"隐藏挚友邀请", kFxNoCloseFriend, NO, @"person.2.fill", @"语音匹配时不显示添加挚友的提示。")
        ]),
        Group(@"已读与状态", @"eye.slash.fill", UIColor.systemTealColor, @"未读数、已读回执与活动状态", @[
            Option(@"自动标记已读", kFxAutoRead, NO, @"checkmark.circle.fill", @"收到消息后尝试清除未读数。可能同时发送回执，效果待验证。"),
            Option(@"禁止已读回执", kFxBlockRead, NO, @"envelope.badge.fill", @"单独控制回执发送。与自动已读同时开启时，结果待验证。"),
            Option(@"隐藏输入与访问状态", kFxBlockInput, NO, @"keyboard", @"同时控制正在输入和查看主页两种状态。"),
            Option(@"回前台清理通知", kFxClearNotif, NO, @"bell.slash.fill", @"打开 SOUL 时移除通知中心里已送达的 SOUL 通知。")
        ]),
        Group(@"相册与分享", @"photo.on.rectangle.angled", UIColor.systemBlueColor, @"图片、视频与主页分享", @[
            Option(@"无水印保存与分享", kFxSaveNoWM, NO, @"square.and.arrow.up.fill", @"合并控制无水印保存和分享选项。"),
            Option(@"放宽主页分享限制", kFxShareHome, NO, @"person.crop.circle", @"单独控制主页的分享选项。"),
            Option(@"放宽选择数量", kFxPickerFree, NO, @"rectangle.stack.fill", @"影响图片和视频选择器，实际发送数量仍可能受限。"),
            Option(@"阅后即焚多次查看", kFxSnapUnlock, NO, @"timer", @"涉及截屏和重复查看，请尊重对方的隐私。")
        ]),
        Group(@"界面与声音", @"slider.horizontal.3", UIColor.systemPurpleColor, @"广告、弹窗与匹配音乐", @[
            Option(@"跳过开屏广告", kFxNoSplashAd, NO, @"rectangle.portrait.fill", @"仅在启动时生效，系统启动图仍会显示。"),
            Option(@"隐藏应用内广告", kFxNoAds, NO, @"rectangle.slash.fill", @"包括信息流、搜索、评论和群聊，不影响开屏。"),
            Option(@"隐藏青少年模式提示", kFxNoTeenPopup, NO, @"bubble.left.fill", @"仅控制部分页面的提示。"),
            Option(@"关闭匹配音乐", kFxMuteMatchBgm, NO, @"speaker.slash.fill", @"匹配时不播放背景音乐。"),
            Option(@"隐藏语音装扮提示", kFxVoiceUnlock, NO, @"mic.fill", @"只调整本地显示，无法确认装扮状态。")
        ]),
        Group(@"实验功能", @"testtube.2", UIColor.systemOrangeColor, @"尚未验证，可能影响稳定性", @[
            Option(@"放宽送礼限制", kFxGiftFree, NO, @"gift.fill", @"涉及特定版本的代码修改，建议保持关闭。"),
            Option(@"放宽礼仪分限制", kFxEtiquetteFree, NO, @"star.fill", @"仅涉及客户端判断，服务端结果未知。")
        ]),
        Group(@"诊断", @"stethoscope", UIColor.systemGrayColor, @"调试日志与文件记录", @[
            Option(@"调试日志", kFxDebugLog, NO, @"doc.text.fill", @"同时写入系统和本地文件。关闭后停止追加，已有文件保留。")
        ])
    ];
}

static BOOL Enabled(SFXOption *item) {
    return SoulDefOn(item.key, item.initial);
}

// The same orbital mark appears on the settings page and on the overview.
static UIImage *Orbit(CGFloat size) {
    UIGraphicsImageRenderer *canvas = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(size, size)];
    UIImage *image = [canvas imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGContextRef g = ctx.CGContext;
        CGContextScaleCTM(g, size / 48, size / 48);
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 48, 48) cornerRadius:15] addClip];
        UIColor *a = [UIColor colorWithRed:0.35 green:0.28 blue:0.92 alpha:1];
        UIColor *b = [UIColor colorWithRed:0.10 green:0.78 blue:0.79 alpha:1];
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        CGGradientRef gradient = CGGradientCreateWithColors(rgb, (__bridge CFArrayRef)@[(id)a.CGColor,(id)b.CGColor], NULL);
        CGContextDrawLinearGradient(g, gradient, CGPointZero, CGPointMake(46,48), 0);
        CGGradientRelease(gradient);
        CGColorSpaceRelease(rgb);
        CGContextTranslateCTM(g,24,24);
        CGContextRotateCTM(g,-0.55);
        [UIColor.whiteColor set];
        CGContextSetLineWidth(g,2.2);
        CGContextStrokeEllipseInRect(g, CGRectMake(-18,-7,36,14));
        CGContextFillEllipseInRect(g, CGRectMake(-9,-9,18,18));
        CGContextFillEllipseInRect(g, CGRectMake(9,-12,5,5));
    }];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

static UIImage *Tile(NSString *symbol, UIColor *color) {
    UIGraphicsImageRenderer *canvas = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(34,34)];
    UIImage *image = [canvas imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [color setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0,0,34,34) cornerRadius:10] fill];
        UIImage *glyph = [UIImage systemImageNamed:symbol] ?: [UIImage systemImageNamed:@"sparkles"];
        glyph = [glyph imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal];
        CGFloat scale = 21 / MAX(glyph.size.width,glyph.size.height);
        CGFloat w = glyph.size.width*scale, h = glyph.size.height*scale;
        [glyph drawInRect:CGRectMake((34-w)/2, (34-h)/2, w, h)];
    }];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

@interface SFXMenu : UITableViewController <UISearchBarDelegate>
@property (copy) NSArray<SFXGroup *> *groups;
@property (strong) SFXGroup *detail;
@property (strong) UISearchBar *search;
@property (copy) NSArray<SFXOption *> *results;
@property BOOL activeOnly;
@end

@implementation SFXMenu

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 78;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(finish)];
    if (self.detail || self.activeOnly) {
        self.title = self.detail.title ?: @"已开启";
        self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
    } else {
        self.groups = Catalog();
        self.title = @"SOUL 助手";
        self.navigationItem.backButtonTitle = @"助手";
        self.search = [[UISearchBar alloc] initWithFrame:CGRectMake(0,0,self.view.bounds.size.width,56)];
        self.search.searchBarStyle = UISearchBarStyleMinimal;
        self.search.placeholder = @"搜索功能";
        self.search.delegate = self;
        self.tableView.tableHeaderView = self.search;
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshMenu];
}

- (void)finish {
    [self.navigationController dismissViewControllerAnimated:YES completion:nil];
}

- (void)refreshMenu {
    NSString *query = [self.search.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (self.detail) {
        self.results = self.detail.options;
    } else if (query.length || self.activeOnly) {
        NSMutableArray *matches = [NSMutableArray array];
        for (SFXGroup *group in self.groups) {
            for (SFXOption *item in group.options) {
                if (self.activeOnly ? Enabled(item) :
                    ([item.title localizedCaseInsensitiveContainsString:query] ||
                     [item.hint localizedCaseInsensitiveContainsString:query] ||
                     [group.title localizedCaseInsensitiveContainsString:query])) {
                    [matches addObject:item];
                }
            }
        }
        self.results = matches;
    } else {
        self.results = nil;
    }
    [self.tableView reloadData];
}

- (void)searchBar:(UISearchBar *)bar textDidChange:(NSString *)text { [self refreshMenu]; }
- (void)searchBarSearchButtonClicked:(UISearchBar *)bar { [bar resignFirstResponder]; }

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {
    return self.results ? 1 : 2;
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return self.results ? self.results.count : (section == 0 ? 1 : self.groups.count);
}

- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    if (!self.results) return section == 1 ? @"功能分组" : nil;
    if (!self.results.count) return self.activeOnly ? @"目前没有开启的功能" : @"没有匹配的功能";
    if (self.detail) return self.detail.hint;
    return self.activeOnly ? @"关闭后会从此列表移除" : @"搜索结果";
}

- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if (self.results || section != 1) return nil;
    return @"已开启数量按开关统计，实际效果取决于 SOUL 版本。";
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    // Separate cells keep switches bound to a stable key when search results change.
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIListContentConfiguration *label = [UIListContentConfiguration subtitleCellConfiguration];
    label.textProperties.numberOfLines = 0;
    label.secondaryTextProperties.numberOfLines = 0;
    label.secondaryTextProperties.color = UIColor.secondaryLabelColor;
    label.textToSecondaryTextVerticalPadding = 4;
    label.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(14,16,14,12);
    if (self.results) {
        SFXOption *item = self.results[path.row];
        label.text = item.title;
        label.secondaryText = item.hint;
        SFXGroup *owner = self.detail;
        for (SFXGroup *group in self.groups) {
            if ([group.options containsObject:item]) { owner = group; break; }
        }
        label.image = Tile(item.symbol, owner.color);
        UISwitch *toggle = [UISwitch new];
        toggle.accessibilityLabel = item.title;
        toggle.accessibilityHint = item.hint;
        toggle.onTintColor = UIColor.systemIndigoColor;
        toggle.on = Enabled(item);
        __weak SFXMenu *weakMenu = self;
        [toggle addAction:[UIAction actionWithHandler:^(__kindof UIAction *action) {
            UISwitch *sender = action.sender;
            SoulSetDef(item.key, sender.isOn);
            if (weakMenu.activeOnly) [weakMenu refreshMenu];
        }] forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        if (path.section == 0) {
            NSInteger count = 0, total = 0;
            for (SFXGroup *group in self.groups) {
                total += group.options.count;
                for (SFXOption *item in group.options) count += Enabled(item);
            }
            label.text = [NSString stringWithFormat:@"已开启 %ld 项", (long)count];
            label.textProperties.font = [UIFont preferredFontForTextStyle:UIFontTextStyleTitle2];
            label.secondaryText = [NSString stringWithFormat:@"共 %ld 项 · 查看已开启的功能", (long)total];
            label.image = Orbit(52);
            cell.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
                return traits.userInterfaceStyle == UIUserInterfaceStyleDark
                    ? [UIColor colorWithRed:0.16 green:0.16 blue:0.28 alpha:1]
                    : [UIColor colorWithRed:0.91 green:0.92 blue:1 alpha:1];
            }];
        } else {
            SFXGroup *group = self.groups[path.row];
            NSInteger count = 0;
            for (SFXOption *item in group.options) count += Enabled(item);
            label.text = group.title;
            label.image = Tile(group.symbol, group.color);
            label.secondaryText = group.hint;
            if (count) {
                label.text = [NSString stringWithFormat:@"%@  ·  %ld 项开启", group.title, (long)count];
            }
        }
    }
    cell.contentConfiguration = label;
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (self.results) return;
    [self.search resignFirstResponder];
    SFXMenu *next = [[SFXMenu alloc] initWithStyle:UITableViewStyleInsetGrouped];
    next.groups = self.groups;
    if (path.section == 0) next.activeOnly = YES;
    else next.detail = self.groups[path.row];
    [self.navigationController pushViewController:next animated:YES];
}
@end

static void PresentSettings(UIViewController *vc) {
    if (!vc.view.window || vc.presentedViewController || vc.isBeingDismissed) return;
    SFXMenu *root = [[SFXMenu alloc] initWithStyle:UITableViewStyleInsetGrouped];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:root];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    nav.overrideUserInterfaceStyle = SoulAppDark() ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    nav.navigationBar.prefersLargeTitles = YES;
    nav.view.tintColor = UIColor.systemIndigoColor;
    nav.sheetPresentationController.prefersGrabberVisible = YES;
    nav.sheetPresentationController.preferredCornerRadius = 26;
    [vc presentViewController:nav animated:YES completion:nil];
}

#pragma mark - 右上角入口图标（与导航栏标题垂直对齐）

static const void *kSoulEntryInstalledKey = &kSoulEntryInstalledKey;

static UILabel *SoulFindWidestLabel(UIView *root, UILabel *best) {
    if ([root isKindOfClass:[UILabel class]]) {
        UILabel *l = (UILabel *)root;
        if (l.text.length && !l.hidden && l.alpha > 0.05 && CGRectGetWidth(l.bounds) > 30) {
            if (!best || CGRectGetWidth(l.bounds) > CGRectGetWidth(best.bounds)) best = l;
        }
    }
    for (UIView *s in root.subviews) best = SoulFindWidestLabel(s, best);
    return best;
}

void SoulInstallEntry(UIViewController *vc) {
    if (!vc) return;
    UIButton *existing = objc_getAssociatedObject(vc, kSoulEntryInstalledKey);
    if (existing.superview && [existing isDescendantOfView:vc.view]) {
        [existing.superview bringSubviewToFront:existing];
        return;
    }
    [existing removeFromSuperview];

    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.translatesAutoresizingMaskIntoConstraints = NO;
    [btn setImage:Orbit(34) forState:UIControlStateNormal];
    btn.accessibilityLabel = @"SOUL 助手";
    __weak UIViewController *weakVC = vc;
    [btn addAction:[UIAction actionWithHandler:^(UIAction *action) {
        PresentSettings(weakVC);
    }] forControlEvents:UIControlEventTouchUpInside];

    UIView *nav = nil;
    SEL navSel = NSSelectorFromString(@"navView");
    if ([vc respondsToSelector:navSel]) {
        id v = ((id (*)(id, SEL))objc_msgSend)(vc, navSel);
        if ([v isKindOfClass:[UIView class]] && [v isDescendantOfView:vc.view]) nav = v;
    }

    UIView *host = nav ?: vc.view;
    [host addSubview:btn];
    objc_setAssociatedObject(vc, kSoulEntryInstalledKey, btn, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    UILabel *titleLabel = nav ? SoulFindWidestLabel(nav, nil) : nil;

    NSMutableArray *cs = [NSMutableArray array];
    [cs addObject:[btn.widthAnchor constraintEqualToConstant:44]];
    [cs addObject:[btn.heightAnchor constraintEqualToConstant:44]];
    [cs addObject:[btn.trailingAnchor constraintEqualToAnchor:host.trailingAnchor constant:-7]];
    if (titleLabel) {
        [cs addObject:[btn.centerYAnchor constraintEqualToAnchor:titleLabel.centerYAnchor]];
    } else if (nav) {
        [cs addObject:[btn.bottomAnchor constraintEqualToAnchor:nav.bottomAnchor]];
    } else {
        [cs addObject:[btn.centerYAnchor constraintEqualToAnchor:vc.view.safeAreaLayoutGuide.topAnchor constant:22]];
    }
    [NSLayoutConstraint activateConstraints:cs];
}
