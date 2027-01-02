@interface NotificationFilterBar : UIView
@property(nonatomic,copy) NSArray<UIButton *> *buttons;
@property(nonatomic,strong) UILabel *summary;
- (void)configure:(NSArray<UIMenu *> *)menus active:(NSArray<NSNumber *> *)active;
@end

@implementation NotificationFilterBar
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self=[super initWithFrame:frame])) return nil;
    NSMutableArray *buttons=[NSMutableArray array];
    UIImageSymbolConfiguration *symbol=[UIImageSymbolConfiguration configurationWithPointSize:11 weight:UIImageSymbolWeightSemibold];
    for (NSString *label in @[@"筛选",@"开关",@"批量"]) {
        UIButton *button=[UIButton buttonWithType:UIButtonTypeCustom];
        button.tag=buttons.count;
        [button setTitle:label forState:UIControlStateNormal];
        button.titleLabel.font=[UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
        button.layer.cornerRadius=12;
        [button setImage:[UIImage systemImageNamed:@"chevron.down" withConfiguration:symbol] forState:UIControlStateNormal];
        button.semanticContentAttribute=UISemanticContentAttributeForceRightToLeft;
        button.imageEdgeInsets=UIEdgeInsetsMake(0,8,0,0);
        button.titleEdgeInsets=UIEdgeInsetsMake(0,0,0,8);
        button.showsMenuAsPrimaryAction=YES;
        [self addSubview:button];
        [buttons addObject:button];
    }
    self.buttons=buttons;
    self.summary=[UILabel new];
    self.summary.textColor=UIColor.secondaryLabelColor;
    self.summary.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    self.summary.adjustsFontSizeToFitWidth=YES;
    [self addSubview:self.summary];
    return self;
}
- (void)configure:(NSArray<UIMenu *> *)menus active:(NSArray<NSNumber *> *)active {
    for (UIButton *button in self.buttons) {
        BOOL current=active[button.tag].boolValue;
        button.menu=menus[button.tag];
        button.backgroundColor=current?[UIColor.systemBlueColor colorWithAlphaComponent:0.16]:UIColor.secondarySystemGroupedBackgroundColor;
        button.tintColor=current?UIColor.systemBlueColor:UIColor.secondaryLabelColor;
        [button setTitleColor:current?UIColor.systemBlueColor:UIColor.labelColor forState:UIControlStateNormal];
    }
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width=MAX(0,(self.bounds.size.width-56)/3);
    for (UIButton *button in self.buttons)
        button.frame=CGRectIntegral(CGRectMake(20+button.tag*(width+8),8,width,44));
    self.summary.frame=CGRectMake(22,58,MAX(0,self.bounds.size.width-44),20);
}
@end
