#import <UIKit/UIKit.h>

extern const NSInteger kSoulRecallBadgeTag;

UIView *SoulRecallBadgeView(UIView *cell);
void SoulRemoveRecallBadge(UIView *cell);
void SoulBindRecallMsgId(UIView *cell, NSString *msgId);
NSString *SoulBoundRecallMsgId(UIView *cell);
NSArray<UIView *> *SoulTrackedRecallCells(void);

// Returns YES if badge visibility or frame changed.
BOOL SoulRenderRecallBadge(UIView *cell, UIView *fallbackBubble, BOOL blocked);
