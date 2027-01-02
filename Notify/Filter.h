static NSString *fieldName(Field f) {
    return @[@"通知总开关",@"锁定屏幕",@"通知中心",@"横幅",@"声音",@"标记",@"显示预览",@"通知分组",@"播报通知"][f];
}
static NSArray<NSString *> *choices(Field f) {
    switch (f) {
        case Banner:return @[@"关闭",@"临时",@"持续"];
        case Preview:return @[@"默认",@"始终",@"解锁时",@"从不"];
        case Announce:return @[@"关闭",@"仅重要",@"全部"];
        case Grouping:return @[@"自动",@"按应用",@"关闭"];
        default:return @[@"关闭",@"开启"];
    }
}
static NSInteger setting(BBSectionInfo *i,Field f) {
    return valueFor(i,f);
}
static BOOL inFilter(BBSectionInfo *i,Field f,NSInteger segment) {
    if (!availableField(i,f)) return NO;
    if (!segment) return YES;
    NSInteger value=setting(i,f);
    if (choices(f).count==2) return value==(segment==1);
    return value==segment-1;
}
static NSString *settingName(BBSectionInfo *i,Field f) {
    NSInteger value=setting(i,f);
    NSArray *labels=choices(f);
    return value>=0 && value<(NSInteger)labels.count ? labels[value] : @"未知";
}
static BOOL checkFilters(void) {
    BBSectionInfo *i=[NSClassFromString(@"BBSectionInfo") new];
    if (!i) return NO;
    i.announceSetting=1;
    i.allowsNotifications=YES;
    i.showsInLockScreen=YES;
    i.pushSettings=Badge|Sound|Alert;
    for (Field f=Permission;f<=Announce;f++) {
        NSInteger count=choices(f).count;
        for (NSInteger v=0;v<count;v++) {
            BBSectionInfo *trial=[i copy];
            updateField(trial,f,v);
            if (!matches(trial,f,v) || !inFilter(trial,f,0)) return NO;
            for (NSInteger s=1;s<=count;s++)
                if (inFilter(trial,f,s)!=(s==(count==2?2-v:v+1))) return NO;
            for (Field other=Permission;other<=Announce;other++)
                if (f!=other && setting(trial,other)!=setting(i,other)) return NO;
        }
    }
    i.pushSettings|=SoundOn|BadgeOn;
    i.allowsNotifications=NO;
    for (Field f=Lock;f<=Announce;f++)
        for (NSInteger s=0;s<=(NSInteger)choices(f).count;s++)
            if (inFilter(i,f,s)) return NO;
    if (!inFilter(i,Permission,2) || applyDraft([i copy],@{@(Audio):@0})) return NO;
    if (!applyDraft(i,@{@(Permission):@1,@(Center):@0,@(Lock):@0,@(Banner):@0})) return NO;
    if (inFilter(i,Preview,0) || inFilter(i,Grouping,0) || !inFilter(i,Audio,1) || !inFilter(i,Badges,1)) return NO;
    if (!applyDraft(i,@{@(Banner):@1,@(Preview):@2}) || !inFilter(i,Grouping,0)) return NO;
    i.pushSettings=0;
    return !inFilter(i,Audio,2) && !inFilter(i,Badges,0) && !inFilter(i,Banner,1);
}
