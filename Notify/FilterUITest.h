// Local opt-in smoke test. Only the filter header is rendered, never the app list.
- (void)checkFilterUI {
    NSString *base=[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Caches/com.tomie.notify.filter-test"];
    NSString *flag=[base stringByAppendingString:@".request"];
    if (![[NSFileManager defaultManager] fileExistsAtPath:flag] || self.busy || !self.view.window || !self.items.count) return;
    [[NSFileManager defaultManager] removeItemAtPath:flag error:nil];
    Field old=self.field;
    NSInteger mode=self.filter.selectedSegmentIndex;
    [self chooseField:Audio];
    UIWindow *window=self.view.window;
    [window layoutIfNeeded];
    [self.filter layoutIfNeeded];
    NSMutableString *report=[NSMutableString stringWithFormat:@"frame=%@\n",NSStringFromCGRect([self.filter convertRect:self.filter.bounds toView:window])];
    for (UIButton *button in self.filter.buttons) {
        CGPoint center=[button convertPoint:CGPointMake(CGRectGetMidX(button.bounds),CGRectGetMidY(button.bounds)) toView:window];
        UIView *hit=[window hitTest:center withEvent:nil];
        [button sendActionsForControlEvents:UIControlEventTouchUpInside];
        BOOL correct=self.filter.selectedSegmentIndex==button.tag;
        for (BBSectionInfo *i in self.shown)
            if (button.tag && setting(i,Audio)!=(button.tag==1)) correct=NO;
        [report appendFormat:@"%@ hit=%d correct=%d rows=%lu\n",button.currentTitle,hit==button,correct,(unsigned long)self.shown.count];
    }
    [self.filter layoutIfNeeded];
    UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithBounds:self.filter.bounds];
    UIImage *image=[renderer imageWithActions:^(UIGraphicsImageRendererContext *context){
        [self.filter.layer renderInContext:context.CGContext];
    }];
    [UIImagePNGRepresentation(image) writeToFile:[base stringByAppendingString:@".png"] atomically:YES];
    [self chooseField:old];
    self.filter.selectedSegmentIndex=mode;
    [self filterChanged];
    [report writeToFile:[base stringByAppendingString:@".txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
}
