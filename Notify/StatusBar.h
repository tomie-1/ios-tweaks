// Use plain buttons so the status options also work with custom UIKit themes.
@interface NotificationFilterBar : UIControl
@property(nonatomic) NSInteger selectedSegmentIndex;
@property(nonatomic,copy) NSArray<UIButton *> *buttons;
- (void)setLabels:(NSArray<NSString *> *)labels;
@end

@implementation NotificationFilterBar
- (void)setLabels:(NSArray<NSString *> *)labels {
    for (UIButton *button in self.buttons) [button removeFromSuperview];
    NSMutableArray *buttons=[NSMutableArray array];
    for (NSString *label in labels) {
        UIButton *button=[UIButton buttonWithType:UIButtonTypeCustom];
        button.tag=buttons.count;
        [button setTitle:label forState:UIControlStateNormal];
        button.titleLabel.font=[UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
        button.titleLabel.adjustsFontSizeToFitWidth=YES;
        button.titleLabel.minimumScaleFactor=0.7;
        button.layer.cornerRadius=10;
        [button addTarget:self action:@selector(tapped:) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:button];
        [buttons addObject:button];
    }
    self.buttons=buttons;
    self.selectedSegmentIndex=0;
    [self setNeedsLayout];
}
- (void)setSelectedSegmentIndex:(NSInteger)index {
    _selectedSegmentIndex=index;
    for (UIButton *button in self.buttons) {
        BOOL current=button.tag==index;
        button.backgroundColor=current?UIColor.systemBlueColor:UIColor.secondarySystemGroupedBackgroundColor;
        [button setTitleColor:current?UIColor.whiteColor:UIColor.labelColor forState:UIControlStateNormal];
        button.accessibilityTraits=UIAccessibilityTraitButton | (current?UIAccessibilityTraitSelected:0);
    }
}
- (void)tapped:(UIButton *)sender {
    if (!self.enabled) return;
    self.selectedSegmentIndex=sender.tag;
    [self sendActionsForControlEvents:UIControlEventValueChanged];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    NSInteger n=self.buttons.count;
    if (!n) return;
    CGFloat width=MAX(0,(self.bounds.size.width-40-6*(n-1))/n);
    for (UIButton *button in self.buttons)
        button.frame=CGRectIntegral(CGRectMake(20+button.tag*(width+6),8,width,44));
}
@end
