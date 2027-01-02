// BulletinBoard on iOS 15 uses separate supported and enabled bits.
enum { Badge=1, Sound=2, Alert=4, BadgeOn=8, SoundOn=16, AlertOn=32 };

typedef NS_ENUM(NSInteger, Field) {
    Permission, Lock, Center, Banner, Audio, Badges, Preview, Grouping
};

static NSInteger valueFor(BBSectionInfo *i,Field field) {
    switch (field) {
        case Permission:return i.allowsNotifications;
        case Lock:return i.showsInLockScreen;
        case Center:return i.showsInNotificationCenter;
        case Banner:return (i.pushSettings & AlertOn) ? i.alertType : 0;
        case Audio:return !!(i.pushSettings & SoundOn);
        case Badges:return !!(i.pushSettings & BadgeOn);
        case Preview:return i.contentPreviewSetting;
        case Grouping:return i.bulletinGroupingSetting;
    }
    return -1;
}
static void updateField(BBSectionInfo *i,Field field,NSInteger value) {
    switch (field) {
        case Permission:i.allowsNotifications=value;break;
        case Lock:i.showsInLockScreen=value;break;
        case Center:i.showsInNotificationCenter=value;break;
        case Banner:i.alertType=value;break;
        case Preview:i.contentPreviewSetting=value;break;
        case Grouping:i.bulletinGroupingSetting=value;break;
        default:break;
    }
    NSUInteger bit=field==Audio?SoundOn:field==Badges?BadgeOn:field==Banner?AlertOn:0;
    if (bit) i.pushSettings=value ? i.pushSettings|bit : i.pushSettings&~bit;
}
static BOOL supports(BBSectionInfo *i,Field f) {
    NSUInteger bit=f==Audio?Sound:f==Badges?Badge:f==Banner?Alert:0;
    return !bit || (i.pushSettings & bit);
}
// Gate children by their parents, without overwriting dormant preferences.
static BOOL availableField(BBSectionInfo *i,Field f) {
    if (!i || !supports(i,f)) return NO;
    if (f==Permission) return YES;
    if (!i.allowsNotifications) return NO;
    if (f==Preview || f==Grouping)
        return i.showsInLockScreen || i.showsInNotificationCenter ||
               (supports(i,Banner) && valueFor(i,Banner)!=0);
    return YES;
}

// Field order puts permission and presentation settings before their dependents.
static BOOL applyDraft(BBSectionInfo *i,NSDictionary *changes) {
    for (Field f=Permission;f<=Grouping;f++) {
        NSNumber *v=changes[@(f)];
        if (!v) continue;
        if (!availableField(i,f)) return NO;
        updateField(i,f,v.integerValue);
    }
    return YES;
}
static BOOL matches(BBSectionInfo *i,Field f,NSInteger value) {
    if (!i || valueFor(i,f)!=value) return NO;
    return f!=Banner || !!(i.pushSettings&AlertOn)==!!value;
}

@interface Detail : UITableViewController
@property(nonatomic,strong) BBSectionInfo *original;
@property(nonatomic,strong) NSMutableDictionary<NSNumber *,NSNumber *> *changes;
@property(nonatomic,strong) NSArray<NSArray<NSNumber *> *> *groups;
@property(nonatomic,copy) void (^saved)(void);
@end

@implementation Detail
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title=titleFor(self.original);
    self.navigationItem.largeTitleDisplayMode=UINavigationItemLargeTitleDisplayModeNever;
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"保存" style:UIBarButtonItemStyleDone target:self action:@selector(save)];
    self.navigationItem.rightBarButtonItem.enabled=NO;
    self.changes=[NSMutableDictionary dictionary];
    NSMutableArray *alerts=[@[@(Lock),@(Center)] mutableCopy];
    for (NSInteger f=Banner;f<=Badges;f++) if (supports(self.original,f)) [alerts addObject:@(f)];
    self.groups=@[@[@(Permission)],alerts,@[@(Preview),@(Grouping)]];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { if (![self current:Permission]) return 1;
    return [self current:Lock] || [self current:Center] ||
           (supports(self.original,Banner) && [self current:Banner]) ? 3 : 2; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return self.groups[s].count; }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s {
    return @[@"",@"提醒方式",@"显示选项"][s];
}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    if (!s) return [self current:Permission] ? self.original.sectionID :
        [self.original.sectionID stringByAppendingString:@"\n开启通知后可设置子选项，原有偏好会保留。"];
    if (s==1) return @"开启锁定屏幕、通知中心或横幅后，可设置预览和分组。";
    return @"修改后点右上角“保存”生效。";
}
- (NSInteger)current:(Field)f {
    NSNumber *n=self.changes[@(f)];
    return n?n.integerValue:valueFor(self.original,f);
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    Field f=self.groups[p.section][p.row].integerValue;
    UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.selectionStyle=UITableViewCellSelectionStyleNone;
    NSString *name=@[@"允许通知",@"锁定屏幕",@"通知中心",@"横幅",@"声音",@"标记",@"显示预览",@"通知分组"][f];
    cell.textLabel.text=name;
    NSArray *options=@{@(Banner):@[@"关闭",@"临时",@"持续"],@(Preview):@[@"默认",@"始终",@"解锁时",@"从不"],@(Grouping):@[@"自动",@"按应用",@"关闭"]}[@(f)];
    UIControl *control;
    if (options) {
        UISegmentedControl *seg=[[UISegmentedControl alloc] initWithItems:options];
        NSInteger v=[self current:f];
        seg.selectedSegmentIndex=(v>=0 && v<options.count)?v:UISegmentedControlNoSegment;
        control=seg;
    } else {
        UISwitch *sw=[UISwitch new];
        sw.on=[self current:f];
        control=sw;
    }
    control.enabled=editable(self.original) && (f==Permission || [self current:Permission]);
    control.accessibilityLabel=name;
    control.tag=f;
    [control addTarget:self action:@selector(change:) forControlEvents:UIControlEventValueChanged];
    cell.accessoryView=control;
    return cell;
}
- (void)change:(UIControl *)sender {
    Field f=sender.tag;
    NSInteger v=[sender isKindOfClass:UISwitch.class]?[(UISwitch *)sender isOn]:[(UISegmentedControl *)sender selectedSegmentIndex];
    if (valueFor(self.original,f)==v) [self.changes removeObjectForKey:@(f)];
    else self.changes[@(f)]=@(v);
    if (f<=Banner) {
        BBSectionInfo *draft=[self.original copy];
        for (Field child=Permission;child<=Grouping;child++) {
            NSNumber *change=self.changes[@(child)];
            if (!change) continue;
            if (availableField(draft,child)) updateField(draft,child,change.integerValue);
            else [self.changes removeObjectForKey:@(child)];
        }
    }
    self.navigationItem.rightBarButtonItem.enabled=self.changes.count>0;
    if (f<=Banner) [self.tableView reloadData];
}
- (void)save {
    NSString *key=self.original.sectionID;
    NSDictionary *changes=self.changes.copy;
    self.navigationItem.rightBarButtonItem.enabled=NO;
    self.navigationItem.hidesBackButton=YES;
    self.tableView.userInteractionEnabled=NO;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        BOOL ok=NO;
        @try {
            BBSettingsGateway *g=gateway();
            BBSectionInfo *i=[[g sectionInfoForSectionID:key] copy];
            BOOL valid=editable(i) && [i.sectionID isEqual:key];
            valid=valid && applyDraft(i,changes);
            if (valid) {
                [g setSectionInfo:i forSectionID:key];
                for (int pass=0;pass<4 && !ok;pass++) {
                    usleep(120000*(pass+1));
                    BBSectionInfo *after=[gateway() sectionInfoForSectionID:key];
                    ok=after!=nil;
                    for (NSNumber *n in changes)
                        if (!availableField(after,n.integerValue) || !matches(after,n.integerValue,[changes[n] integerValue])) ok=NO;
                }
            }
        } @catch (NSException *exception) { ok=NO; }
        dispatch_async(dispatch_get_main_queue(), ^{
            self.tableView.userInteractionEnabled=YES;
            self.navigationItem.hidesBackButton=NO;
            self.navigationItem.rightBarButtonItem.enabled=YES;
            if (ok) {
                [self.navigationController popViewControllerAnimated:YES];
                self.saved();
            } else {
                UIAlertController *a=[UIAlertController alertControllerWithTitle:@"未能确认全部更改" message:@"请返回列表，下拉刷新并核对系统设置。" preferredStyle:UIAlertControllerStyleAlert];
                [a addAction:[UIAlertAction actionWithTitle:@"好" style:0 handler:nil]];
                [self presentViewController:a animated:YES completion:nil];
            }
        });
    });
}
@end
