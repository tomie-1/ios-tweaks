static NSString *fieldName(Field f) {
    return @[@"通知总开关",@"锁定屏幕",@"通知中心",@"横幅",@"声音",@"标记",@"显示预览",@"通知分组"][f];
}
static NSArray<NSString *> *choices(Field f) {
    switch (f) {
        case Banner:return @[@"关闭",@"临时",@"持续"];
        case Preview:return @[@"默认",@"始终",@"解锁时",@"从不"];
        case Grouping:return @[@"自动",@"按应用",@"关闭"];
        default:return @[@"关闭",@"开启"];
    }
}
static NSInteger setting(BBSectionInfo *i,Field f) {
    if (f==Banner && !(i.pushSettings & AlertOn)) return 0;
    return valueFor(i,f);
}
static BOOL inFilter(BBSectionInfo *i,Field f,NSInteger segment) {
    if (!supports(i,f)) return NO;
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
    i.pushSettings=Badge|Sound|Alert;
    for (Field f=Permission;f<=Grouping;f++) {
        NSInteger count=choices(f).count;
        for (NSInteger v=0;v<count;v++) {
            BBSectionInfo *trial=[i copy];
            updateField(trial,f,v);
            if (!matches(trial,f,v) || !inFilter(trial,f,0)) return NO;
            for (NSInteger s=1;s<=count;s++)
                if (inFilter(trial,f,s)!=(s==(count==2?2-v:v+1))) return NO;
            for (Field other=Permission;other<=Grouping;other++)
                if (f!=other && setting(trial,other)!=setting(i,other)) return NO;
        }
    }
    i.pushSettings=0;
    return !inFilter(i,Audio,2) && !inFilter(i,Badges,0) && !inFilter(i,Banner,1);
}
