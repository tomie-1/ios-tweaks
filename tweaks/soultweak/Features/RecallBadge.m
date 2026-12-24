#import "RecallBadge.h"
#import "MessageTime.h"
#import "TimePosition.h"
#import "../Core/Logger.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

const NSInteger kSoulRecallBadgeTag = 0x534C5242; /* 'SLRB' */

static char recallBadgeKey;
static char recallMsgIdKey;
static char recallOrigClipsKey;
static NSHashTable<UIView *> *trackedRecallCells;

static void RestoreRecallClips(UIView *cell) {
    NSNumber *origClips = objc_getAssociatedObject(cell, &recallOrigClipsKey);
    if ([origClips isKindOfClass:NSNumber.class]) {
        cell.clipsToBounds = origClips.boolValue;
        objc_setAssociatedObject(cell, &recallOrigClipsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

UIView *SoulRecallBadgeView(UIView *cell) {
    if (!cell) return nil;
    UIView *badge = objc_getAssociatedObject(cell, &recallBadgeKey);
    if (badge && badge.superview == cell) return badge;
    return [cell viewWithTag:kSoulRecallBadgeTag];
}

void SoulRemoveRecallBadge(UIView *cell) {
    if (!cell) return;
    UIView *badge = objc_getAssociatedObject(cell, &recallBadgeKey);
    if (badge) {
        [badge removeFromSuperview];
        objc_setAssociatedObject(cell, &recallBadgeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIView *tagged = [cell viewWithTag:kSoulRecallBadgeTag];
    if (tagged) [tagged removeFromSuperview];
    RestoreRecallClips(cell);
}

void SoulBindRecallMsgId(UIView *cell, NSString *msgId) {
    if (!cell) return;
    objc_setAssociatedObject(cell, &recallMsgIdKey, msgId.length ? msgId : nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

NSString *SoulBoundRecallMsgId(UIView *cell) {
    if (!cell) return nil;
    id value = objc_getAssociatedObject(cell, &recallMsgIdKey);
    return [value isKindOfClass:NSString.class] ? (NSString *)value : nil;
}

NSArray<UIView *> *SoulTrackedRecallCells(void) {
    return trackedRecallCells ? trackedRecallCells.allObjects : @[];
}

static UILabel *CreateRecallBadgeLabel(void) {
    UILabel *label = [[UILabel alloc] init];
    label.tag = kSoulRecallBadgeTag;
    label.text = @"已撤回";
    label.font = [UIFont systemFontOfSize:8.5 weight:UIFontWeightRegular];
    label.textAlignment = NSTextAlignmentCenter;
    label.textColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor colorWithWhite:1.0 alpha:0.36]
            : [UIColor colorWithWhite:0.0 alpha:0.30];
    }];
    label.backgroundColor = UIColor.clearColor;
    label.userInteractionEnabled = NO;
    label.autoresizingMask = UIViewAutoresizingNone;
    return label;
}

BOOL SoulRenderRecallBadge(UIView *cell, UIView *fallbackBubble, BOOL blocked) {
    if (!cell) return NO;
    UIView *existing = SoulRecallBadgeView(cell);
    if (!blocked) {
        if (existing) {
            SoulRemoveRecallBadge(cell);
            SoulLog(@"anti-recall: badge removed cell=%@", NSStringFromClass(cell.class));
            return YES;
        }
        RestoreRecallClips(cell);
        return NO;
    }

    if (!trackedRecallCells) trackedRecallCells = [NSHashTable weakObjectsHashTable];
    [trackedRecallCells addObject:cell];

    CGFloat rowW = cell.bounds.size.width;
    CGFloat rowH = cell.bounds.size.height;
    if (rowW < 20.0 || rowH < 16.0) return NO;

    BOOL mine = NO;
    BOOL hasDir = SoulCellFromMine(cell, fallbackBubble, &mine);
    UIView *anchor = SoulMessageAnchorView(cell, mine, fallbackBubble);
    if (!anchor) {
        if (existing) {
            existing.hidden = YES;
            RestoreRecallClips(cell);
            return YES;
        }
        return NO;
    }
    if (!hasDir) SoulCellFromMine(cell, anchor, &mine);

    UILabel *label = [existing isKindOfClass:UILabel.class] ? (UILabel *)existing : nil;
    if (!label) {
        label = CreateRecallBadgeLabel();
    }

    CGSize textSize = [label.text sizeWithAttributes:@{NSFontAttributeName: label.font}];
    CGFloat w = ceil(textSize.width) + 2.0;
    CGFloat h = ceil(label.font.lineHeight);

    STBounds anchorRect = SoulBoundsInView(anchor, cell);
    UIView *avatar = SoulCellAvatarView(cell);
    BOOL hasAvatar = avatar != nil && avatar != anchor;
    STBounds avatarRect = hasAvatar ? SoulBoundsInView(avatar, cell) : (STBounds){0, 0, 0, 0};

    UIView *footer = SoulCardFooterView(cell, anchor);
    BOOL hasFooter = footer != nil;
    STBounds footerRect = hasFooter ? SoulBoundsInView(footer, cell) : (STBounds){0, 0, 0, 0};

    STBounds footerObstacles[16];
    int footerCount = hasFooter ? SoulCollectFooterObstacles(cell, footer, footerObstacles, 16) : 0;

    STBounds rowObstacles[16];
    int rowCount = SoulCollectRowObstacles(cell, anchor, rowObstacles, 16);

    STBounds f = {0};
    BOOL fits = STRecallBadgeFrame(anchorRect, avatarRect, hasAvatar,
                                    footerRect, hasFooter, mine,
                                    rowW, rowH, w, h,
                                    footerObstacles, footerCount,
                                    rowObstacles, rowCount, &f);
    if (!fits) {
        if (existing && !existing.hidden) {
            existing.hidden = YES;
            RestoreRecallClips(cell);
            return YES;
        }
        return NO;
    }

    CGRect frame = CGRectMake(f.x, f.y, f.w, f.h);
    if (hasAvatar && CGRectGetMaxY(frame) > rowH) {
        if (cell.clipsToBounds) {
            if (!objc_getAssociatedObject(cell, &recallOrigClipsKey)) {
                objc_setAssociatedObject(cell, &recallOrigClipsKey, @(YES), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            cell.clipsToBounds = NO;
        }
    } else {
        RestoreRecallClips(cell);
    }

    __block BOOL changed = NO;
    [UIView performWithoutAnimation:^{
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        if (label.superview != cell) {
            objc_setAssociatedObject(cell, &recallBadgeKey, label, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [cell addSubview:label];
            changed = YES;
        }
        if (label.hidden) {
            label.hidden = NO;
            changed = YES;
        }
        if (!CGRectEqualToRect(label.frame, frame)) {
            label.frame = frame;
            changed = YES;
            SoulLog(@"anti-recall: badge placed cell=%@ avatar=%d footer=%d -> (%.1f,%.1f,%.1f,%.1f)",
                    NSStringFromClass(cell.class), hasAvatar, hasFooter, f.x, f.y, f.w, f.h);
        }
        [cell bringSubviewToFront:label];
        [CATransaction commit];
    }];
    return changed;
}
