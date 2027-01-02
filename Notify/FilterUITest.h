// Local opt-in smoke test. Only the filter header is rendered, never the app list.
- (void)checkFilterUI {
    NSString *base=[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Caches/com.tomie.notify.filter-test"];
    NSString *flag=[base stringByAppendingString:@".request"];
    if (![[NSFileManager defaultManager] fileExistsAtPath:flag] || self.busy || !self.view.window || !self.items.count) return;
    [[NSFileManager defaultManager] removeItemAtPath:flag error:nil];
    Field old=self.field;
    NSInteger mode=self.mode;
    [self chooseField:Audio];
    UIWindow *window=self.view.window;
    [window layoutIfNeeded];
    [self.filter layoutIfNeeded];
    NSMutableString *report=[NSMutableString stringWithFormat:@"frame=%@\n",NSStringFromCGRect([self.filter convertRect:self.filter.bounds toView:window])];
    for (UIButton *button in self.filter.buttons) {
        CGPoint center=[button convertPoint:CGPointMake(CGRectGetMidX(button.bounds),CGRectGetMidY(button.bounds)) toView:window];
        UIView *hit=[window hitTest:center withEvent:nil];
        [report appendFormat:@"%@ hit=%d menu=%d items=%lu\n",button.currentTitle,hit==button,button.showsMenuAsPrimaryAction && button.enabled,(unsigned long)button.menu.children.count];
    }
    for (Field f=Permission;f<=Grouping;f++) {
        [self chooseField:f];
        NSUInteger excluded=0,invalid=0;
        for (BBSectionInfo *i in self.shown) {
            if (!i.allowsNotifications) excluded++;
            if ((f==Preview || f==Grouping) && !i.showsInLockScreen && !i.showsInNotificationCenter &&
                !(supports(i,Banner) && setting(i,Banner))) invalid++;
        }
        [report appendFormat:@"%@ rows=%lu masterOff=%lu missingDisplay=%lu\n",fieldName(f),(unsigned long)self.shown.count,(unsigned long)excluded,(unsigned long)invalid];
    }
    [self chooseField:Audio];
    for (NSInteger idx=0;idx<3;idx++) {
        [self chooseMode:idx];
        BOOL correct=self.mode==idx;
        for (BBSectionInfo *i in self.shown)
            if (idx && setting(i,Audio)!=(idx==1)) correct=NO;
        [report appendFormat:@"mode=%ld correct=%d rows=%lu\n",(long)idx,correct,(unsigned long)self.shown.count];
    }
    [self toggleBatch];
    [report appendFormat:@"batch navigation buttons=%lu\n",(unsigned long)(self.navigationItem.leftBarButtonItems.count+self.navigationItem.rightBarButtonItems.count)];
    [self selectAll];
    [report appendFormat:@"after select all navigation buttons=%lu\n",(unsigned long)(self.navigationItem.leftBarButtonItems.count+self.navigationItem.rightBarButtonItems.count)];
    [report appendFormat:@"selected=%lu\n",(unsigned long)self.selected.count];
    [self toggleBatch];
    [self.filter layoutIfNeeded];
    UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithBounds:self.filter.bounds];
    UIImage *image=[renderer imageWithActions:^(UIGraphicsImageRendererContext *context){
        [self.filter.layer renderInContext:context.CGContext];
    }];
    [UIImagePNGRepresentation(image) writeToFile:[base stringByAppendingString:@".png"] atomically:YES];
    [self chooseField:old];
    self.mode=mode;
    [self filterChanged];
    [report writeToFile:[base stringByAppendingString:@".txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
}
