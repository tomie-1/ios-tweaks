#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <unistd.h>

@interface BBSectionInfo : NSObject
@property BOOL allowsNotifications, showsInLockScreen, showsInNotificationCenter;
@property NSUInteger pushSettings, alertType;
@property NSInteger contentPreviewSetting, bulletinGroupingSetting, announceSetting;
@property(readonly) NSInteger timeSensitiveSetting, directMessagesSetting;
@property(readonly) BOOL isRestricted, usesManagedSettings, isModificationAllowed, suppressFromSettings;
@property(copy) NSString *sectionID, *displayName, *appName;
@property(readonly) NSInteger authorizationStatus;
@end
@interface BBSettingsGateway : NSObject
- (NSArray *)allSectionInfo;
- (NSInteger)effectiveGlobalAnnounceSetting;
- (BBSectionInfo *)sectionInfoForSectionID:(NSString *)key;
- (void)setSectionInfo:(BBSectionInfo *)info forSectionID:(NSString *)key;
@end

static BBSettingsGateway *gateway(void) {
    dlopen("/System/Library/PrivateFrameworks/BulletinBoard.framework/BulletinBoard", RTLD_NOW);
    return [NSClassFromString(@"BBSettingsGateway") new];
}
static BOOL editable(BBSectionInfo *i) {
    return i && !i.isRestricted && !i.suppressFromSettings &&
        (!i.usesManagedSettings || i.isModificationAllowed);
}

static NSString *titleFor(BBSectionInfo *i) {
    return i.displayName.length ? i.displayName : (i.appName.length ? i.appName : i.sectionID);
}
static NSInteger globalAnnouncement(BBSettingsGateway *g) {
    if (![g respondsToSelector:@selector(effectiveGlobalAnnounceSetting)]) return 0;
    return [g effectiveGlobalAnnounceSetting];
}
#import "Detail.h"
#import "Filter.h"
#import "StatusBar.h"

static int check(void) {
    BBSettingsGateway *g=gateway();
    NSArray *d=[g allSectionInfo];
    printf("records=%lu class=%s\n",(unsigned long)d.count,object_getClassName(d));
    if (![d isKindOfClass:NSArray.class] || !d.count) return 1;
    if (!checkFilters()) { puts("filter tests FAILED"); return 8; }
    puts("filter tests passed");
    int counts[3]={0};
    for (BBSectionInfo *i in d) if (!i.suppressFromSettings && inFilter(i,Announce,0)) counts[setting(i,Announce)]++;
    printf("announce global=%ld eligible off=%d priority=%d all=%d\n",(long)globalAnnouncement(g),counts[0],counts[1],counts[2]);
    NSCountedSet *stats=[NSCountedSet new];
    for (BBSectionInfo *i in d) {
        [stats addObject:[NSString stringWithFormat:@"allow=%d editable=%d hidden=%d auth=%ld",i.allowsNotifications,editable(i),i.suppressFromSettings,(long)i.authorizationStatus]];
    }
    for (NSString *s in stats) printf("%s count=%lu\n",s.UTF8String,(unsigned long)[stats countForObject:s]);
    return 0;
}

// Device smoke test. Only ever target this app, never a caller-supplied ID.
static int testOwnPermission(void) {
    NSString *key=@"com.tomie.notify";
    if (![NSBundle.mainBundle.bundleIdentifier isEqual:key]) return 2;
    BBSettingsGateway *g=gateway();
    BBSectionInfo *before=[g sectionInfoForSectionID:key];
    if (!before) {
        BBSectionInfo *initial=[NSClassFromString(@"BBSectionInfo") new];
        initial.sectionID=key;
        initial.displayName=@"通知管理";
        initial.appName=@"通知管理";
        initial.allowsNotifications=NO;
        [g setSectionInfo:initial forSectionID:key];
        usleep(600000);
        before=[g sectionInfoForSectionID:key];
    }
    printf("own present=%d restricted=%d managed=%d\n",!!before,before.isRestricted,before.usesManagedSettings);
    if (!before || ![before.sectionID isEqual:key] || before.isRestricted || before.usesManagedSettings) {
        printf("no own editable section\n");
        return 3;
    }
    BBSectionInfo *trial=[before copy];
    if (!trial || trial==before) return 4;
    BOOL changed=NO;
    @try {
        trial.pushSettings|=Badge|Sound|Alert;
        NSInteger wanted[]={!before.allowsNotifications,!before.showsInLockScreen,!before.showsInNotificationCenter,2,1,1,2,1};
        for (Field f=Permission;f<=Grouping;f++) updateField(trial,f,wanted[f]);
        [g setSectionInfo:trial forSectionID:key];
        usleep(1800000);
        BBSectionInfo *after=[gateway() sectionInfoForSectionID:key];
        changed=after && after.allowsNotifications!=before.allowsNotifications;
        for (Field f=Permission;f<=Grouping;f++) {
            printf("field %ld expected %ld read %ld\n",(long)f,(long)wanted[f],(long)valueFor(after,f));
            if (!matches(after,f,wanted[f])) changed=NO;
        }
        printf("own before=%d/%ld trial=%d/%ld\n",before.allowsNotifications,(long)before.authorizationStatus,after.allowsNotifications,(long)after.authorizationStatus);
    } @finally {
        [g setSectionInfo:before forSectionID:key];
    }
    usleep(600000);
    BBSectionInfo *restored=[gateway() sectionInfoForSectionID:key];
    printf("own restored=%d/%ld\n",restored.allowsNotifications,(long)restored.authorizationStatus);
    if (!restored || restored.pushSettings!=before.pushSettings) return 6;
    for (Field f=Permission;f<=Grouping;f++) if (valueFor(restored,f)!=valueFor(before,f)) return 7;
    return changed && restored && restored.authorizationStatus==before.authorizationStatus && restored.allowsNotifications==before.allowsNotifications ? 0 : 5;
}
int main(int argc,char **argv) {
    @autoreleasepool {
        if (argc==2 && !strcmp(argv[1],"--check")) return check();
        if (argc==2 && !strcmp(argv[1],"--test-own")) return testOwnPermission();
        return UIApplicationMain(argc,argv,nil,@"NotifyDelegate");
    }
}

@interface UIImage (AppIcon)
+ (UIImage *)_applicationIconImageForBundleIdentifier:(NSString *)bundle format:(int)format scale:(CGFloat)scale;
@end

@interface NotifyController : UITableViewController <UISearchResultsUpdating>
@property(nonatomic,strong) NSArray<BBSectionInfo *> *items, *shown;
@property(nonatomic,strong) NotificationFilterBar *filter;
@property(nonatomic,strong) UISearchController *search;
@property(nonatomic,strong) NSMutableSet<NSString *> *selected;
@property(nonatomic,strong) NSCache *icons;
@property(nonatomic,strong) UILabel *status;
@property(nonatomic) BOOL busy, batch;
@property(nonatomic) Field field;
@property(nonatomic) NSInteger mode, announceGlobal;
- (void)confirm:(NSInteger)value;
- (void)apply:(NSArray<NSString *> *)keys value:(NSInteger)value;
@end

@implementation NotifyController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title=@"通知管理";
    self.navigationController.navigationBar.prefersLargeTitles=YES;
    self.icons=[NSCache new];
    self.icons.countLimit=120;
    self.selected=[NSMutableSet set];
    self.search=[[UISearchController alloc] initWithSearchResultsController:nil];
    self.search.obscuresBackgroundDuringPresentation=NO;
    self.search.hidesNavigationBarDuringPresentation=NO;
    self.search.automaticallyShowsCancelButton=YES;

    self.search.searchBar.placeholder=@"搜索应用或标识符";
    self.search.searchResultsUpdater=self;
    self.navigationItem.searchController=self.search;
    self.navigationItem.hidesSearchBarWhenScrolling=NO;
    self.definesPresentationContext=YES;
    self.filter=[[NotificationFilterBar alloc] initWithFrame:CGRectMake(0,0,self.tableView.bounds.size.width,78)];
    self.tableView.tableHeaderView=self.filter;
    self.tableView.rowHeight=66;
    self.tableView.keyboardDismissMode=UIScrollViewKeyboardDismissModeOnDrag;
    self.refreshControl=[UIRefreshControl new];
    [self.refreshControl addTarget:self action:@selector(refresh) forControlEvents:UIControlEventValueChanged];
    self.status=[[UILabel alloc] initWithFrame:CGRectMake(0,0,self.tableView.bounds.size.width,90)];
    self.status.textAlignment=NSTextAlignmentCenter;
    self.status.numberOfLines=0;
    self.status.textColor=UIColor.secondaryLabelColor;
    self.status.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    self.tableView.tableFooterView=self.status;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(active:) name:UIApplicationDidBecomeActiveNotification object:nil];
    [self refresh];
}
#import "FilterUITest.h"
- (void)active:(NSNotification *)note { [self refresh]; }
- (void)chooseField:(Field)field {
    if (self.busy || self.batch) return;
    self.field=field;
    self.title=field==Permission?@"通知管理":fieldName(field);
    self.mode=0;
    [self.tableView setContentOffset:CGPointMake(0,-self.tableView.adjustedContentInset.top) animated:NO];
    [self filterChanged];
}
- (NSArray *)modeLabels {
    NSArray *values=choices(self.field);
    if (self.field==Announce) return @[@"不限",@"关闭",@"仅重要",@"全部播报"];
    return values.count==2?@[@"全部",@"已开启",@"已关闭"]:[@[@"全部"] arrayByAddingObjectsFromArray:values];
}
- (void)chooseMode:(NSInteger)mode {
    if (self.busy || self.batch || mode<0 || mode>=self.modeLabels.count) return;
    self.mode=mode;
    [self filterChanged];
}
- (void)updateMenus {
    __weak NotifyController *weakSelf=self;
    NSMutableArray *fields=[NSMutableArray array], *modes=[NSMutableArray array];
    for (Field f=Permission;f<=Announce;f++) {
        UIAction *a=[UIAction actionWithTitle:fieldName(f) image:nil identifier:nil handler:^(UIAction *action){
            [weakSelf chooseField:f];
        }];
        a.state=self.field==f?UIMenuElementStateOn:UIMenuElementStateOff;
        [fields addObject:a];
    }
    NSArray *labels=self.modeLabels;
    for (NSInteger idx=0;idx<(NSInteger)labels.count;idx++) {
        UIAction *a=[UIAction actionWithTitle:labels[idx] image:nil identifier:nil handler:^(UIAction *action){
            [weakSelf chooseMode:idx];
        }];
        a.state=self.mode==idx?UIMenuElementStateOn:UIMenuElementStateOff;
        [modes addObject:a];
    }
    UIAction *manual=[UIAction actionWithTitle:self.batch?@"完成并退出批量":@"手动选择" image:[UIImage systemImageNamed:self.batch?@"xmark":@"checkmark.circle"] identifier:nil handler:^(UIAction *action){
        [weakSelf toggleBatch];
    }];
    UIAction *all=[UIAction actionWithTitle:self.selected.count?@"清空选择":@"全选当前结果" image:[UIImage systemImageNamed:@"checkmark.circle.fill"] identifier:nil handler:^(UIAction *action){
        if (!weakSelf.batch) [weakSelf toggleBatch];
        [weakSelf selectAll];
    }];
    [self.filter configure:@[[UIMenu menuWithTitle:@"选择权限" children:fields],
                             [UIMenu menuWithTitle:fieldName(self.field) children:modes],
                             [UIMenu menuWithTitle:@"批量选择" children:@[manual,all]]]
                   active:@[@(self.field!=Permission),@(self.mode!=0),@(self.batch)]];
    for (UIButton *button in self.filter.buttons)
        button.enabled=!self.busy && (button.tag==2?(self.batch || self.shown.count):!self.batch);
    self.filter.summary.text=[NSString stringWithFormat:@"%@  ·  %@  ·  %lu 个应用",fieldName(self.field),labels[self.mode],(unsigned long)self.shown.count];
}
- (void)filterChanged {
    [self.selected removeAllObjects];
    [self updateSearchResultsForSearchController:self.search];
}
- (void)updateSearchResultsForSearchController:(UISearchController *)search {
    NSString *q=[search.searchBar.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSInteger mode=self.mode;
    NSMutableArray *rows=[NSMutableArray array];
    for (BBSectionInfo *i in self.items) {
        if (self.field==Announce && self.announceGlobal!=2) continue;
        if (!inFilter(i,self.field,mode)) continue;
        if (q.length && ![titleFor(i) localizedCaseInsensitiveContainsString:q] && ![i.sectionID localizedCaseInsensitiveContainsString:q]) continue;
        [rows addObject:i];
    }
    self.shown=rows;
    [self.selected intersectSet:[NSSet setWithArray:[rows valueForKey:@"sectionID"]]];
    [self updateControls];
    [self.tableView reloadData];
}
- (void)updateControls {
    if (self.isViewLoaded && self.filter) [self updateMenus];
    if (self.field==Announce && self.announceGlobal!=2)
        self.filter.summary.text=self.announceGlobal==1?@"请先在系统设置中开启「播报通知」":@"系统播报状态不可用";
    if (self.batch) {
        __weak NotifyController *weakSelf=self;
        NSArray *values=choices(self.field);
        NSMutableArray *items=[NSMutableArray array];
        UIBarButtonItem *count=[[UIBarButtonItem alloc] initWithTitle:[NSString stringWithFormat:@"已选 %lu",(unsigned long)self.selected.count] style:0 target:nil action:nil];
        count.enabled=NO;
        [items addObject:count];
        for (NSInteger v=0;v<(NSInteger)values.count;v++) {
            [items addObject:[UIBarButtonItem flexibleSpaceItem]];
            UIAction *action=[UIAction actionWithTitle:values[v] image:nil identifier:nil handler:^(UIAction *a){
                [weakSelf confirm:v];
            }];
            UIBarButtonItem *item=[[UIBarButtonItem alloc] initWithPrimaryAction:action];
            item.enabled=self.selected.count && !self.busy;
            [items addObject:item];
        }
        self.toolbarItems=items;
    }
    if (!self.busy) self.status.text=!self.items.count ? @"未读取到通知设置\n请检查越狱状态，下拉重试" : [NSString stringWithFormat:@"显示 %lu 项 · 共 %lu 项\n点按应用查看详细权限",(unsigned long)self.shown.count,(unsigned long)self.items.count];
}
- (void)toggleBatch {
    [self.search.searchBar resignFirstResponder];
    [self.selected removeAllObjects];
    // Keep selection keyed by identifier when the list changes.
    self.batch=!self.batch;
    [self.navigationController setToolbarHidden:!self.batch animated:YES];
    [self updateControls];
    [self.tableView reloadData];
}
- (void)selectAll {
    if (self.selected.count) [self.selected removeAllObjects];
    else for (BBSectionInfo *i in self.shown) if (editable(i)) [self.selected addObject:i.sectionID];
    [self updateControls];
    [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return self.shown.count; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    UITableViewCell *cell=[t dequeueReusableCellWithIdentifier:@"app"];
    if (!cell) cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"app"];
    BBSectionInfo *i=self.shown[p.row];
    UIListContentConfiguration *c=[UIListContentConfiguration subtitleCellConfiguration];
    c.text=titleFor(i);
    c.textProperties.numberOfLines=1;
    NSMutableArray *summary=[NSMutableArray array];
    if (i.allowsNotifications) {
        if (i.showsInLockScreen) [summary addObject:@"锁屏"];
        if (i.showsInNotificationCenter) [summary addObject:@"通知中心"];
        if (i.alertType && (i.pushSettings&AlertOn)) [summary addObject:@"横幅"];
        if (i.pushSettings&SoundOn) [summary addObject:@"声音"];
        if (i.pushSettings&BadgeOn) [summary addObject:@"标记"];
    }
    c.secondaryText=summary.count?[summary componentsJoinedByString:@" · "]:i.sectionID;
    if (self.field!=Permission) {
        c.secondaryText=[NSString stringWithFormat:@"%@ · %@",fieldName(self.field),settingName(i,self.field)];
    }
    c.secondaryTextProperties.numberOfLines=1;
    c.secondaryTextProperties.color=UIColor.secondaryLabelColor;
    UIImage *icon=[self.icons objectForKey:i.sectionID];
    if (!icon && [UIImage respondsToSelector:@selector(_applicationIconImageForBundleIdentifier:format:scale:)]) {
        icon=[UIImage _applicationIconImageForBundleIdentifier:i.sectionID format:2 scale:UIScreen.mainScreen.scale];
        if (icon) [self.icons setObject:icon forKey:i.sectionID];
    }
    c.image=icon ?: [UIImage systemImageNamed:@"app"];
    c.imageProperties.maximumSize=CGSizeMake(40,40);
    c.imageProperties.cornerRadius=9;
    cell.contentConfiguration=c;
    cell.selectionStyle=UITableViewCellSelectionStyleDefault;
    if (self.batch) {
        cell.accessoryView=nil;
        cell.accessoryType=[self.selected containsObject:i.sectionID]?UITableViewCellAccessoryCheckmark:UITableViewCellAccessoryNone;
        c.secondaryText=[NSString stringWithFormat:@"%@ · %@",editable(i)?settingName(i,self.field):@"受限",fieldName(self.field)];
        cell.contentConfiguration=c;
    } else if (choices(self.field).count>2) {
        __weak NotifyController *weakSelf=self;
        Field field=self.field;
        NSArray *values=choices(field);
        NSMutableArray *actions=[NSMutableArray array];
        for (NSInteger v=0;v<(NSInteger)values.count;v++) {
            UIAction *action=[UIAction actionWithTitle:values[v] image:nil identifier:nil handler:^(UIAction *a) {
                if (weakSelf.field==field && !weakSelf.batch && setting(i,field)!=v)
                    [weakSelf apply:@[i.sectionID] value:v];
            }];
            if (!accepts(i,field,v)) action.attributes=UIMenuElementAttributesDisabled;
            action.state=setting(i,field)==v?UIMenuElementStateOn:UIMenuElementStateOff;
            [actions addObject:action];
        }
        UIButton *button=[UIButton buttonWithType:UIButtonTypeSystem];
        [button setTitle:[settingName(i,field) stringByAppendingString:@" ▾"] forState:UIControlStateNormal];
        button.accessibilityLabel=[NSString stringWithFormat:@"%@，%@，%@",titleFor(i),fieldName(field),settingName(i,field)];
        button.menu=[UIMenu menuWithTitle:fieldName(field) children:actions];
        button.showsMenuAsPrimaryAction=YES;
        button.enabled=editable(i) && !self.busy;
        button.frame=CGRectMake(0,0,76,44);
        cell.accessoryType=UITableViewCellAccessoryNone;
        cell.accessoryView=button;
    } else {
        UISwitch *sw=[UISwitch new];
        sw.on=setting(i,self.field);
        sw.tag=self.field;
        sw.enabled=editable(i) && !self.busy;
        sw.accessibilityLabel=[NSString stringWithFormat:@"%@，%@",titleFor(i),fieldName(self.field)];
        sw.accessibilityIdentifier=i.sectionID;
        [sw addTarget:self action:@selector(changed:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryType=UITableViewCellAccessoryNone; cell.accessoryView=sw;
    }
    return cell;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p {
    [t deselectRowAtIndexPath:p animated:NO];
    BBSectionInfo *i=self.shown[p.row];
    if (self.busy) return;
    if (!self.batch) {
        Detail *detail=[[Detail alloc] initWithStyle:UITableViewStyleInsetGrouped];
        detail.original=i;
        detail.announceGlobal=self.announceGlobal;
        __weak NotifyController *weakSelf=self;
        detail.saved=^{ [weakSelf refresh]; };
        [self.navigationController pushViewController:detail animated:YES];
        return;
    }
    if (!editable(i)) return;
    if ([self.selected containsObject:i.sectionID]) [self.selected removeObject:i.sectionID];
    else [self.selected addObject:i.sectionID];
    [self updateControls];
    [t reloadRowsAtIndexPaths:@[p] withRowAnimation:UITableViewRowAnimationNone];
}
- (void)changed:(UISwitch *)sender {
    if (sender.tag==self.field && !self.batch)
        [self apply:@[sender.accessibilityIdentifier] value:sender.isOn];
}
- (void)confirm:(NSInteger)value {
    NSInteger skipped=0;
    NSMutableArray *keys=[NSMutableArray array], *names=[NSMutableArray array];
    for (BBSectionInfo *i in self.shown) {
        if ([self.selected containsObject:i.sectionID] && setting(i,self.field)!=value) {
            if (!accepts(i,self.field,value)) { skipped++; continue; }
            [keys addObject:i.sectionID];
            if (names.count<5) [names addObject:titleFor(i)];
        }
    }
    NSString *title=keys.count?[NSString stringWithFormat:@"将 %lu 个应用的「%@」设为「%@」？",(unsigned long)keys.count,fieldName(self.field),choices(self.field)[value]]:@"所选应用无需更改";
    NSString *message=[names componentsJoinedByString:@"、"];
    if (keys.count>names.count) message=[message stringByAppendingString:@" 等"];
    if (skipped) message=[message stringByAppendingFormat:@"\n跳过 %ld 个不支持该模式的应用",(long)skipped];
    UIAlertController *a=[UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:keys.count?@"取消":@"好" style:UIAlertActionStyleCancel handler:nil]];
    if (keys.count) [a addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){
        [self toggleBatch];
        [self apply:keys value:value];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)refresh { [self apply:@[] value:0]; }
- (void)apply:(NSArray<NSString *> *)keys value:(NSInteger)value {
    Field field=self.field;
    if (self.busy) return;
    self.busy=YES;
    self.tableView.userInteractionEnabled=NO;
    self.navigationItem.prompt=keys.count>1?@"正在更新通知设置…":nil;
    self.status.text=keys.count?@"正在更新通知设置…":@"正在读取通知设置…";
    [self updateControls];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        NSInteger global=0;
        NSMutableArray *rows=[NSMutableArray array];
        NSMutableArray *failed=[NSMutableArray array];
        @try {
            BBSettingsGateway *g=gateway();
            global=globalAnnouncement(g);
            for (NSString *key in keys) {
                if (field==Announce && global!=2) break;
                @autoreleasepool {
                    BBSectionInfo *i=[[g sectionInfoForSectionID:key] copy];
                    if (![i.sectionID isEqual:key] || !editable(i) || !availableField(i,field) || !accepts(i,field,value)) continue;
                    if (setting(i,field)!=value) {
                        updateField(i,field,value);
                        [g setSectionInfo:i forSectionID:key];
                    }
                }
            }
            NSArray *all=nil;
            for (int attempt=0;attempt<4;attempt++) {
                if (keys.count) usleep(100000*(attempt+1));
                all=[keys.count?gateway():g allSectionInfo];
                NSDictionary *byID=[NSDictionary dictionaryWithObjects:all ?: @[] forKeys:[all valueForKey:@"sectionID"] ?: @[]];
                [failed removeAllObjects];
                for (NSString *key in keys) {
                    BBSectionInfo *info=byID[key];
                    if ((field==Announce && global!=2) || !info || !availableField(info,field) || !matches(info,field,value)) [failed addObject:info?titleFor(info):key];
                }
                if (!failed.count) break;
            }
            for (BBSectionInfo *i in all) {
                if (!i.suppressFromSettings && i.sectionID.length) [rows addObject:i];
            }
            [rows sortUsingComparator:^NSComparisonResult(BBSectionInfo *a,BBSectionInfo *b){
                return [titleFor(a) localizedStandardCompare:titleFor(b)];
            }];
        } @catch (NSException *e) {
            [failed setArray:keys];
            [rows removeAllObjects];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            self.announceGlobal=global;
            self.items=rows;
            self.navigationItem.prompt=nil;
            self.busy=NO;
            self.tableView.userInteractionEnabled=YES;
            [self.refreshControl endRefreshing];
            [self updateSearchResultsForSearchController:self.search];
            if (!keys.count) [self performSelector:@selector(checkFilterUI) withObject:nil afterDelay:0.8];
            if (failed.count) {
                NSString *title=[NSString stringWithFormat:@"%lu 项未能确认更改",(unsigned long)failed.count];
                UIAlertController *a=[UIAlertController alertControllerWithTitle:title message:[failed componentsJoinedByString:@"、"] preferredStyle:UIAlertControllerStyleAlert];
                [a addAction:[UIAlertAction actionWithTitle:@"好" style:0 handler:nil]];
                [self presentViewController:a animated:YES completion:nil];
            }
        });
    });
}
@end
@interface NotifyDelegate : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@end
@implementation NotifyDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window=[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    NotifyController *root=[[NotifyController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    self.window.rootViewController=[[UINavigationController alloc] initWithRootViewController:root];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
