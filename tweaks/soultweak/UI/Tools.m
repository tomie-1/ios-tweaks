#import "Tools.h"
#import "Settings.h"
#import "../Features/MessageTime.h"
#import "../Core/Config.h"

static UIColor *ToolsPalette(uint32_t day, uint32_t night) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        uint32_t rgb = traits.userInterfaceStyle == UIUserInterfaceStyleDark ? night : day;
        return [UIColor colorWithRed:(rgb >> 16)/255.0 green:((rgb >> 8)&255)/255.0 blue:(rgb&255)/255.0 alpha:1];
    }];
}

static void StyleSubpageTable(UITableView *tableView) {
    tableView.backgroundColor = ToolsPalette(0xf4f5f7, 0x15171c);
    tableView.separatorStyle = UITableViewCellSeparatorStyleSingleLine;
    tableView.separatorColor = ToolsPalette(0xebedf0, 0x2c303a);
    tableView.separatorInset = UIEdgeInsetsMake(0, 16, 0, 16);
    tableView.sectionHeaderTopPadding = 4;
    tableView.sectionFooterHeight = 4;
    tableView.rowHeight = UITableViewAutomaticDimension;
    tableView.estimatedRowHeight = 52;
    tableView.cellLayoutMarginsFollowReadableWidth = NO;
    tableView.tintColor = ToolsPalette(0x008f84, 0x45d9c8);
}

static UIView *SectionHeaderView(NSString *text) {
    UIView *header = [UIView new];
    UILabel *title = [UILabel new];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    title.text = text;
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

static UIImageView *CheckmarkBadge(BOOL selected) {
    if (!selected) return nil;
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightMedium];
    UIImageView *iv = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark.circle.fill" withConfiguration:cfg]];
    iv.tintColor = ToolsPalette(0x008f84, 0x45d9c8);
    [iv sizeToFit];
    return iv;
}

static void ShowNoticeAlert(UIViewController *vc, NSString *title, NSString *message) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [vc presentViewController:alert animated:YES completion:nil];
}

#pragma mark - 消息时间选项（含自定义格式）

@implementation SFXTimeOptions
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"消息时间";
    StyleSubpageTable(self.tableView);
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {
    if (!SoulDef(kFxMessageTime)) return 1;
    return SoulTimeScope() == SoulTimeScopeBarOnly ? 2 : 3;
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 2 + (NSInteger)SoulTimePatterns().count; // 关闭 + 5 预设 + 自定义
    if (section == 1) return 3;
    return 1;
}

- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section {
    return 36;
}

- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section {
    return SectionHeaderView(section == 0 ? @"时间格式预览" : (section == 1 ? @"显示方式" : @"原生时间条"));
}

- (void)promptCustomTimePattern {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"自定义时间格式"
                                                                   message:@"支持 yyyy/MM/dd HH:mm:ss 等标准日期符号，最长 40 字符。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text = SoulCustomTimePattern();
        tf.placeholder = @"MM/dd HH:mm:ss";
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
        tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *act) {
        NSString *input = alert.textFields.firstObject.text ?: @"";
        if (!SoulSetCustomTimePattern(input)) {
            ShowNoticeAlert(weakSelf, @"格式无效", @"请至少包含一种日期或时间符号（y/M/d/H/h/m/s），且不含换行。");
            return;
        }
        SoulSetTimeStyle(kSoulTimeStyleCustom);
        SoulSetDef(kFxMessageTime, YES);
        SoulRefreshTimeCells();
        [weakSelf.tableView reloadData];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.backgroundColor = ToolsPalette(0xffffff, 0x20232a);
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(12, 16, 12, 16);
    content.textToSecondaryTextVerticalPadding = 3;

    if (path.section == 0) {
        NSInteger presetCount = (NSInteger)SoulTimePatterns().count;
        NSInteger customRow = 1 + presetCount;
        NSInteger selected = SoulDef(kFxMessageTime) ? SoulTimeStyle() + 1 : 0;
        BOOL active = (path.row == selected);
        if (path.row == 0) {
            content.text = @"关闭";
            content.textProperties.font = [UIFont systemFontOfSize:15.5 weight:active ? UIFontWeightSemibold : UIFontWeightRegular];
        } else if (path.row == customRow) {
            content.text = [NSString stringWithFormat:@"自定义 · %@", SoulFormatTime(NSDate.date, kSoulTimeStyleCustom)];
            content.textProperties.font = [UIFont monospacedDigitSystemFontOfSize:15.5 weight:active ? UIFontWeightSemibold : UIFontWeightRegular];
            content.secondaryText = [NSString stringWithFormat:@"格式：%@（点击编辑）", SoulCustomTimePattern()];
            content.secondaryTextProperties.font = [UIFont systemFontOfSize:12];
            content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
        } else {
            content.text = SoulFormatTime(NSDate.date, path.row - 1);
            content.textProperties.font = [UIFont monospacedDigitSystemFontOfSize:15.5 weight:active ? UIFontWeightSemibold : UIFontWeightRegular];
        }
        content.textProperties.color = active ? ToolsPalette(0x008f84, 0x45d9c8) : UIColor.labelColor;
        cell.contentConfiguration = content;
        cell.accessoryView = CheckmarkBadge(active);
        if (active) cell.accessibilityTraits |= UIAccessibilityTraitSelected;
        return cell;
    }

    if (path.section == 1) {
        NSArray<NSString *> *titles = @[@"仅原生时间条", @"精简气泡时间", @"每条完整显示"];
        NSArray<NSString *> *hints = @[
            @"只在居中时间条按格式显示，最清爽",
            @"时间条和卡片完整显示，普通消息只显示时分秒",
            @"每条消息均按所选完整格式显示"
        ];
        BOOL active = (path.row == SoulTimeScope());
        content.text = titles[path.row];
        content.textProperties.font = [UIFont systemFontOfSize:15.5 weight:active ? UIFontWeightSemibold : UIFontWeightMedium];
        content.textProperties.color = active ? ToolsPalette(0x008f84, 0x45d9c8) : UIColor.labelColor;
        content.secondaryText = hints[path.row];
        content.secondaryTextProperties.font = [UIFont systemFontOfSize:12.5];
        content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
        content.secondaryTextProperties.numberOfLines = 0;
        cell.contentConfiguration = content;
        cell.accessoryView = CheckmarkBadge(active);
        if (active) cell.accessibilityTraits |= UIAccessibilityTraitSelected;
        return cell;
    }

    content.text = @"隐藏原生居中时间条";
    content.textProperties.font = [UIFont systemFontOfSize:15.5 weight:UIFontWeightMedium];
    content.textProperties.color = UIColor.labelColor;
    content.secondaryText = @"每条消息已带时间时，隐藏原生每 5 分钟的居中时间行";
    content.secondaryTextProperties.font = [UIFont systemFontOfSize:12.5];
    content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
    content.secondaryTextProperties.numberOfLines = 0;
    cell.contentConfiguration = content;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    UISwitch *toggle = [UISwitch new];
    toggle.onTintColor = ToolsPalette(0x00b4a2, 0x00a896);
    toggle.transform = CGAffineTransformMakeScale(0.92, 0.92);
    toggle.on = SoulHideNativeTimeBar();
    [toggle addAction:[UIAction actionWithHandler:^(UIAction *action) {
        UISwitch *sender = action.sender;
        SoulSetHideNativeTimeBar(sender.isOn);
        SoulRefreshTimeCells();
    }] forControlEvents:UIControlEventValueChanged];
    cell.accessoryView = toggle;
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (path.section == 0) {
        NSInteger customRow = 1 + (NSInteger)SoulTimePatterns().count;
        if (path.row == customRow) {
            [self promptCustomTimePattern];
            return;
        }
        if (path.row > 0) SoulSetTimeStyle(path.row - 1);
        SoulSetDef(kFxMessageTime, path.row > 0);
    } else if (path.section == 1) {
        SoulSetTimeScope((SoulTimeScopeMode)path.row);
    } else {
        return;
    }
    UISelectionFeedbackGenerator *fb = [UISelectionFeedbackGenerator new];
    [fb selectionChanged];
    SoulRefreshTimeCells();
    [table reloadData];
}
@end

#pragma mark - 界面净化分项设置（含星球卡片自定义与自动重排）

@implementation SFXPurifyOptions
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"界面净化";
    StyleSubpageTable(self.tableView);
}

static NSArray<NSArray *> *PurifyGeneralRows(void) {
    return @[
        @[@"隐藏全局活动与引导弹窗", kFxPurifyGlobalPopup, @YES, @"拦截全局活动弹窗与 Furion 卡片引导"],
        @[@"隐藏广场活动悬浮球", kFxPurifyFloatingBall, @YES, @"隐藏广场右下角活动挂件"],
        @[@"隐藏聊天页顶部推荐引导", kFxPurifyChatGuide, @YES, @"隐藏聊天列表顶部推荐横幅"],
        @[@"隐藏长按「问问豚豚」", kFxPurifyTunTun, @YES, @"精简私聊消息长按菜单"],
        @[@"隐藏星球福袋与红点", kFxPurifyLuckyBag, @YES, @"隐藏星球页福袋入口与红点提醒"],
        @[@"隐藏广场关注页语聊房", kFxPurifyFollowRooms, @YES, @"移除关注页穿插的语聊房卡片"]
    ];
}

static NSArray<NSArray *> *PurifyPlanetCardRows(void) {
    return @[
        @[@"隐藏群聊派对", kFxPurifyCardParty, @NO, @"同时关闭星球派对推荐区"],
        @[@"隐藏萌面匹配", kFxPurifyCardMask, @NO, @""],
        @[@"隐藏蒙面酒馆", kFxPurifyCardTavern, @NO, @""],
        @[@"隐藏奇遇铃", kFxPurifyCardLoveBell, @NO, @"支持独立隐藏叠卡中的奇遇铃项"],
        @[@"隐藏同城群 / 兴趣群组", kFxPurifyCardGroup, @NO, @"隐藏叠卡中的同城群与兴趣群组"],
        @[@"隐藏校园吧", kFxPurifyCardCampus, @NO, @"隐藏叠卡中的校园吧入口"],
        @[@"隐藏星球实验室", kFxPurifyCardLab, @NO, @"同时隐藏叠卡实验室项与实验室分区"],
        @[@"隐藏语音匹配", kFxPurifyCardVoice, @NO, @""],
        @[@"隐藏灵魂匹配", kFxPurifyCardSoul, @NO, @""]
    ];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {
    return SoulDef(kFxPurifyUI) ? 3 : 1;
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 1;
    if (section == 1) return (NSInteger)PurifyGeneralRows().count;
    return (NSInteger)PurifyPlanetCardRows().count;
}

- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section {
    return 36;
}

- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section {
    if (section == 0) return SectionHeaderView(@"总开关");
    if (section == 1) return SectionHeaderView(@"全站与聊天");
    return SectionHeaderView(@"星球卡片（隐藏后自动重排，刷新生效）");
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.backgroundColor = ToolsPalette(0xffffff, 0x20232a);
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(12, 16, 12, 16);
    content.textToSecondaryTextVerticalPadding = 3;
    content.textProperties.font = [UIFont systemFontOfSize:15.5 weight:UIFontWeightMedium];
    content.textProperties.color = UIColor.labelColor;
    content.secondaryTextProperties.font = [UIFont systemFontOfSize:12];
    content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
    content.secondaryTextProperties.numberOfLines = 0;

    UISwitch *toggle = [UISwitch new];
    toggle.onTintColor = ToolsPalette(0x00b4a2, 0x00a896);
    toggle.transform = CGAffineTransformMakeScale(0.92, 0.92);

    if (path.section == 0) {
        content.text = @"启用界面净化";
        content.secondaryText = @"开启后可逐项自定义需要隐藏的界面模块，隐藏星球卡片后自动重排。";
        toggle.on = SoulDef(kFxPurifyUI);
        __weak typeof(self) weakSelf = self;
        [toggle addAction:[UIAction actionWithHandler:^(UIAction *action) {
            UISwitch *sender = action.sender;
            SoulSetDef(kFxPurifyUI, sender.isOn);
            [weakSelf.tableView reloadData];
        }] forControlEvents:UIControlEventValueChanged];
    } else {
        NSArray *row = (path.section == 1 ? PurifyGeneralRows() : PurifyPlanetCardRows())[path.row];
        NSString *title = row[0];
        NSString *key = row[1];
        BOOL defOn = [row[2] boolValue];
        NSString *hint = row[3];
        content.text = title;
        if (hint.length) content.secondaryText = hint;
        toggle.on = SoulPurifyStoredOn(key, defOn);
        [toggle addAction:[UIAction actionWithHandler:^(UIAction *action) {
            UISwitch *sender = action.sender;
            SoulSetDef(key, sender.isOn);
        }] forControlEvents:UIControlEventValueChanged];
    }

    cell.accessoryView = toggle;
    cell.contentConfiguration = content;
    return cell;
}
@end

#pragma mark - 配置导入与导出（白名单 JSON）

@implementation SFXBackupOptions
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"配置导入与导出";
    StyleSubpageTable(self.tableView);
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {
    return 2;
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? 2 : 1;
}

- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section {
    return 36;
}

- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section {
    return SectionHeaderView(section == 0 ? @"导出配置" : @"导入配置");
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.backgroundColor = ToolsPalette(0xffffff, 0x20232a);
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(12, 16, 12, 16);
    content.textToSecondaryTextVerticalPadding = 3;
    content.textProperties.font = [UIFont systemFontOfSize:15.5 weight:UIFontWeightMedium];
    content.textProperties.color = UIColor.labelColor;
    content.secondaryTextProperties.font = [UIFont systemFontOfSize:12.5];
    content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
    content.secondaryTextProperties.numberOfLines = 0;

    UIImageSymbolConfiguration *sym = [UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightMedium];
    NSString *iconName = @"square.and.arrow.up";
    if (path.section == 0 && path.row == 0) {
        content.text = @"复制配置到剪贴板";
        content.secondaryText = @"仅导出功能开关与消息时间设置，不含日志、撤回记录与账号数据。";
        iconName = @"doc.on.doc";
    } else if (path.section == 0 && path.row == 1) {
        content.text = @"分享配置文本";
        content.secondaryText = @"调用系统分享面板保存到「文件」、备忘录或隔空投送。";
        iconName = @"square.and.arrow.up";
    } else {
        content.text = @"从剪贴板导入";
        content.secondaryText = @"导入前自动校验白名单与格式，损坏或未知字段不会覆盖现有配置。";
        iconName = @"square.and.arrow.down";
    }
    content.image = [[UIImage systemImageNamed:iconName withConfiguration:sym] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    content.imageProperties.tintColor = ToolsPalette(0x008f84, 0x45d9c8);
    content.imageToTextPadding = 12;
    cell.contentConfiguration = content;
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (path.section == 0) {
        NSInteger count = 0;
        NSString *json = SoulExportConfigJSON(&count);
        if (!json.length) {
            ShowNoticeAlert(self, @"导出失败", @"无法序列化当前配置。");
            return;
        }
        if (path.row == 0) {
            UIPasteboard.generalPasteboard.string = json;
            ShowNoticeAlert(self, @"已复制到剪贴板", [NSString stringWithFormat:@"已导出 %ld 项开关及时间配置，不含日志与账号信息。", (long)count]);
        } else {
            UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[json] applicationActivities:nil];
            share.popoverPresentationController.sourceView = self.view;
            share.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
            [self presentViewController:share animated:YES completion:nil];
        }
        return;
    }

    NSString *clip = UIPasteboard.generalPasteboard.string ?: @"";
    NSInteger validCount = 0;
    NSString *errMsg = nil;
    if (!SoulValidateConfigJSON(clip, &validCount, &errMsg)) {
        ShowNoticeAlert(self, @"无法导入", errMsg ?: @"配置格式校验未通过，未修改原配置。");
        return;
    }
    UIAlertController *confirm = [UIAlertController alertControllerWithTitle:@"确认导入配置"
                                                                     message:[NSString stringWithFormat:@"检测到 %ld 项有效配置，确认覆盖当前对应设置吗？", (long)validCount]
                                                              preferredStyle:UIAlertControllerStyleAlert];
    [confirm addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [confirm addAction:[UIAlertAction actionWithTitle:@"导入" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *act) {
        NSInteger applied = 0;
        NSString *importErr = nil;
        if (SoulImportConfigJSON(clip, &applied, &importErr)) {
            ShowNoticeAlert(weakSelf, @"导入成功", [NSString stringWithFormat:@"已应用 %ld 项配置。", (long)applied]);
        } else {
            ShowNoticeAlert(weakSelf, @"导入失败", importErr ?: @"未能写入配置。");
        }
    }]];
    [self presentViewController:confirm animated:YES completion:nil];
}
@end
