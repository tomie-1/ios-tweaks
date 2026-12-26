#import <UIKit/UIKit.h>
#import "TimePosition.h"

NSArray<NSString *> *SoulTimePatterns(void);
NSString *SoulFormatTime(NSDate *date, NSInteger style);
NSString *SoulFormatCompactTime(NSDate *date, NSInteger style);
void SoulRenderTime(UIView *cell, UIView *bubble, UIView *badge);
void SoulRemoveTime(UIView *cell);
void SoulRefreshTimeCells(void);

void SoulBindProfileTime(UIView *cell, id model);
void SoulRecordTimeBarTimestamps(NSArray *layouts);
void SoulRestoreTimeBar(UIView *cell);
void SoulApplyTimeBarCell(UIView *cell, id model);
BOOL SoulShouldHideNativeTimeBar(void);

// Shared private-chat cell geometry helpers for timestamps and anti-recall badges.
STBounds SoulBoundsInView(UIView *view, UIView *cell);
BOOL SoulCellIsCard(UIView *cell);
BOOL SoulCellFromMine(UIView *cell, UIView *anchor, BOOL *fromMine);
UIView *SoulMessageAnchorView(UIView *cell, BOOL mine, UIView *fallback);
UIView *SoulCellAvatarView(UIView *cell);
UIView *SoulCardFooterView(UIView *cell, UIView *anchor);
int SoulCollectRowObstacles(UIView *cell, UIView *anchor, STBounds *out, int limit);
int SoulCollectFooterObstacles(UIView *cell, UIView *footer, STBounds *out, int limit);
