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

@implementation SFXTimeOptions
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"消息时间";
    self.tableView.backgroundColor = ToolsPalette(0xf4f5f7, 0x15171c);
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleSingleLine;
    self.tableView.separatorColor = ToolsPalette(0xebedf0, 0x2c303a);
    self.tableView.separatorInset = UIEdgeInsetsMake(0, 16, 0, 16);
    self.tableView.sectionHeaderTopPadding = 4;
    self.tableView.sectionFooterHeight = 4;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 52;
    self.tableView.cellLayoutMarginsFollowReadableWidth = NO;
    self.tableView.tintColor = ToolsPalette(0x008f84, 0x45d9c8);
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {
    if (!SoulDef(kFxMessageTime)) return 1;
    return SoulTimeScope() == SoulTimeScopeBarOnly ? 2 : 3;
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 1 + (NSInteger)SoulTimePatterns().count;
    if (section == 1) return 3;
    return 1;
}

- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section {
    return 36;
}

- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section {
    UIView *header = [UIView new];
    UILabel *title = [UILabel new];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    title.text = section == 0 ? @"时间格式预览" : (section == 1 ? @"显示方式" : @"原生时间条");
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

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.backgroundColor = ToolsPalette(0xffffff, 0x20232a);
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(12, 16, 12, 16);
    content.textToSecondaryTextVerticalPadding = 3;

    if (path.section == 0) {
        NSInteger selected = SoulDef(kFxMessageTime) ? SoulTimeStyle() + 1 : 0;
        BOOL active = (path.row == selected);
        content.text = path.row ? SoulFormatTime(NSDate.date, path.row - 1) : @"关闭";
        content.textProperties.font = path.row
            ? [UIFont monospacedDigitSystemFontOfSize:15.5 weight:active ? UIFontWeightSemibold : UIFontWeightRegular]
            : [UIFont systemFontOfSize:15.5 weight:active ? UIFontWeightSemibold : UIFontWeightRegular];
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
