#import "MessageTime.h"
#import "TimePosition.h"
#import "../Core/Config.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

static char timeLabelKey, profileTimeKey, timeModelStampKey, timeBarStampKey, timeBarOrigTextKey, timeBarOrigClipsKey, timeBarHiddenKey;

static double ExtractTimestampSeconds(id model) {
    if (!model) return 0;
    id value = nil;
    @try {
        value = [model valueForKey:@"timestamp"];
        if (![value isKindOfClass:NSNumber.class] || [value doubleValue] <= 0)
            value = [[model valueForKey:@"message"] valueForKey:@"timestamp"];
    } @catch (__unused NSException *error) {}
    double seconds = [value isKindOfClass:NSNumber.class] ? [value doubleValue] : 0;
    if (seconds > 1e11) seconds /= 1000.0;
    return (seconds >= 946684800 && seconds < 4102444800.0) ? seconds : 0;
}

// Keep only numeric display data for the current binding, never a message object.
void SoulBindProfileTime(UIView *cell, id model) {
    NSArray *pair = nil;
    @try {
        if (model) {
            id direction = [model valueForKey:@"fromMine"];
            double seconds = ExtractTimestampSeconds(model);
            if ([direction isKindOfClass:NSNumber.class] && seconds > 0)
                pair = @[direction, @(seconds)];
        }
    } @catch (__unused NSException *error) {}
    objc_setAssociatedObject(cell, &profileTimeKey, pair, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static NSHashTable<UIView *> *trackedCells;
static NSHashTable<UIView *> *trackedTimeBars;

NSArray<NSString *> *SoulTimePatterns(void) {
    return @[@"HH:mm", @"HH:mm:ss", @"MM-dd HH:mm", @"yyyy-MM-dd HH:mm", @"yyyy-MM-dd HH:mm:ss"];
}

static NSString *SoulPatternForStyle(NSInteger style) {
    if (style == kSoulTimeStyleCustom) return SoulCustomTimePattern();
    NSArray<NSString *> *patterns = SoulTimePatterns();
    if (style < 0 || style >= (NSInteger)patterns.count) style = 0;
    return patterns[style];
}

// Only used on the main thread, including the preview in settings.
NSString *SoulFormatTime(NSDate *date, NSInteger style) {
    NSString *pattern = SoulPatternForStyle(style);
    static NSDateFormatter *formatter;
    if (!formatter) {
        formatter = [NSDateFormatter new];
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    }
    if (![formatter.dateFormat isEqualToString:pattern]) formatter.dateFormat = pattern;
    NSTimeZone *zone = NSTimeZone.localTimeZone;
    if (![formatter.timeZone isEqual:zone]) formatter.timeZone = zone;
    return [formatter stringFromDate:date];
}

// Compact single-line time for regular bubbles (keeps HH:mm or HH:mm:ss without repeating the date).
NSString *SoulFormatCompactTime(NSDate *date, NSInteger style) {
    NSString *pattern = SoulPatternForStyle(style);
    NSInteger compactStyle = [pattern containsString:@"s"] ? 1 : 0;
    return SoulFormatTime(date, compactStyle);
}

void SoulRemoveTime(UIView *cell) {
    UILabel *label = objc_getAssociatedObject(cell, &timeLabelKey);
    if (label) {
        [label removeFromSuperview];
        objc_setAssociatedObject(cell, &timeLabelKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static UILabel *TimeBarLabel(UIView *cell) {
    Ivar ivar = class_getInstanceVariable(object_getClass(cell), "_timeLabel");
    const char *type = ivar ? ivar_getTypeEncoding(ivar) : NULL;
    if (!type || type[0] != '@' || type[1] == '?') return nil;
    id label = object_getIvar(cell, ivar);
    return [label isKindOfClass:UILabel.class] ? (UILabel *)label : nil;
}

BOOL SoulShouldHideNativeTimeBar(void) {
    return SoulDef(kSoulMessageTime) && SoulTimeScope() != SoulTimeScopeBarOnly && SoulHideNativeTimeBar();
}

void SoulRestoreTimeBar(UIView *cell) {
    UILabel *label = TimeBarLabel(cell);
    if (objc_getAssociatedObject(label, &timeBarHiddenKey)) {
        label.hidden = NO;
        objc_setAssociatedObject(label, &timeBarHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSNumber *origClips = objc_getAssociatedObject(cell, &timeBarOrigClipsKey);
    if ([origClips isKindOfClass:NSNumber.class]) {
        cell.clipsToBounds = origClips.boolValue;
        objc_setAssociatedObject(cell, &timeBarOrigClipsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void UpdateTimeBarLabel(UIView *cell) {
    UILabel *label = TimeBarLabel(cell);
    if (!label) return;
    if (SoulShouldHideNativeTimeBar()) {
        if (!label.hidden) {
            objc_setAssociatedObject(label, &timeBarHiddenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            label.hidden = YES;
        }
        if (!objc_getAssociatedObject(cell, &timeBarOrigClipsKey)) {
            objc_setAssociatedObject(cell, &timeBarOrigClipsKey, @(cell.clipsToBounds), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        cell.clipsToBounds = YES;
        return;
    }
    SoulRestoreTimeBar(cell);
    NSNumber *stamp = objc_getAssociatedObject(cell, &timeBarStampKey);
    NSString *orig = objc_getAssociatedObject(cell, &timeBarOrigTextKey);
    if (!SoulDef(kSoulMessageTime) || ![stamp isKindOfClass:NSNumber.class]) {
        if (orig && ![label.text isEqualToString:orig]) label.text = orig;
        return;
    }
    double seconds = stamp.doubleValue;
    if (!(seconds >= 946684800 && seconds < 4102444800.0)) return;
    NSString *formatted = SoulFormatTime([NSDate dateWithTimeIntervalSince1970:seconds], SoulTimeStyle());
    if (![label.text isEqualToString:formatted]) label.text = formatted;
}

void SoulRecordTimeBarTimestamps(NSArray *layouts) {
    if (![layouts isKindOfClass:NSArray.class] || !layouts.count) return;
    NSUInteger count = layouts.count;
    for (NSUInteger i = 0; i < count; ++i) {
        id item = layouts[i];
        BOOL isTime = NO;
        @try {
            id flag = [item valueForKey:@"istime"];
            if ([flag isKindOfClass:NSNumber.class]) isTime = [flag boolValue];
        } @catch (__unused NSException *error) {}
        if (!isTime) continue;
        double seconds = ExtractTimestampSeconds(item);
        if (seconds <= 0) {
            for (NSUInteger j = i + 1; j < count && j <= i + 4; ++j) {
                seconds = ExtractTimestampSeconds(layouts[j]);
                if (seconds > 0) break;
            }
        }
        if (seconds <= 0 && i > 0) {
            seconds = ExtractTimestampSeconds(layouts[i - 1]);
        }
        if (seconds > 0) {
            objc_setAssociatedObject(item, &timeModelStampKey, @(seconds), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
}

void SoulApplyTimeBarCell(UIView *cell, id model) {
    if (!cell) return;
    if (!trackedTimeBars) trackedTimeBars = [NSHashTable weakObjectsHashTable];
    [trackedTimeBars addObject:cell];
    NSString *orig = nil;
    @try {
        id value = [model valueForKey:@"timeStr"];
        if ([value isKindOfClass:NSString.class]) orig = (NSString *)value;
    } @catch (__unused NSException *error) {}
    if (!orig) {
        UILabel *label = TimeBarLabel(cell);
        orig = label.text;
    }
    objc_setAssociatedObject(cell, &timeBarOrigTextKey, orig, OBJC_ASSOCIATION_COPY_NONATOMIC);
    NSNumber *stamp = model ? objc_getAssociatedObject(model, &timeModelStampKey) : nil;
    if (![stamp isKindOfClass:NSNumber.class]) {
        double seconds = ExtractTimestampSeconds(model);
        if (seconds > 0) stamp = @(seconds);
    }
    objc_setAssociatedObject(cell, &timeBarStampKey, stamp, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UpdateTimeBarLabel(cell);
}

static UITableView *EnclosingTableView(UIView *view) {
    for (UIView *cur = view.superview; cur; cur = cur.superview) {
        if ([cur isKindOfClass:UITableView.class]) return (UITableView *)cur;
    }
    return nil;
}

void SoulRefreshTimeCells(void) {
    NSMutableSet<UITableView *> *tables = [NSMutableSet set];
    for (UIView *cell in trackedCells.allObjects) [cell setNeedsLayout];
    for (UIView *bar in trackedTimeBars.allObjects) {
        UpdateTimeBarLabel(bar);
        UITableView *tv = EnclosingTableView(bar);
        if (tv) [tables addObject:tv];
    }
    for (UITableView *tv in tables) {
        if (tv.dataSource && tv.numberOfSections > 0) [tv reloadData];
    }
}

// Read already-mounted views without calling getters that may create hidden UI.
static UIView *MountedView(UIView *cell, const char *field) {
    Ivar ivar = class_getInstanceVariable(object_getClass(cell), field);
    const char *type = ivar ? ivar_getTypeEncoding(ivar) : NULL;
    if (!type || type[0] != '@' || type[1] == '?') return nil;
    UIView *view = object_getIvar(cell, ivar);
    if (![view isKindOfClass:UIView.class] || ![view isDescendantOfView:cell] ||
        view.bounds.size.width < 2 || view.bounds.size.height < 2) return nil;
    for (UIView *v = view; v && v != cell; v = v.superview)
        if (v.hidden || v.alpha < 0.01) return nil;
    if ([view isKindOfClass:UIImageView.class]) {
        UIImageView *iv = (UIImageView *)view;
        if (!iv.image && !iv.animationImages.count) return nil;
    }
    return view;
}

static UIView *TimeAnchor(UIView *cell, BOOL mine, UIView *fallback) {
    if ([cell isKindOfClass:NSClassFromString(@"SOPrivateActionLinkBaseCell")]) {
        UIView *container = MountedView(cell, "_containerView");
        if (container) return container;
    }
    static const char *fields[] = {
        "_pcNewUIPostView", "_laPostView", "_invisibleView", "_containerView",
        "_songListShareView", "_topicBgView", "_musicBgView", "_commonBusinessView",
        "_emojiImageView", "_customCartoonImage", "_giftmojiView", "_photoImage",
        "_animationView", "_bgView"
    };
    for (NSUInteger i=0; i<sizeof(fields)/sizeof(fields[0]); ++i) {
        UIView *v = MountedView(cell, fields[i]);
        if (v && v.bounds.size.width < cell.bounds.size.width-8) return v;
    }
    UIView *bubble = MountedView(cell, mine ? "_rightBubbleViewNewUI" : "_leftBubbleViewNewUI");
    if (!bubble) bubble = MountedView(cell, mine ? "_rightChatBubbles" : "_leftChatBubbles");
    if (bubble) return bubble;
    if ([cell isKindOfClass:NSClassFromString(@"SOChatEmojiTableViewCell")]) {
        UIView *emoji = MountedView(cell, "_messagelabel");
        if (emoji) return emoji;
    }
    if (fallback) return fallback;
    // Swift sticker and shared-comment views don't always expose ObjC ivars.
    NSString *name = NSStringFromClass(cell.class);
    if (![name containsString:@"ExclusiveSticker"] && ![name containsString:@"SharePostComment"]) return nil;
    UIView *host = [cell isKindOfClass:UITableViewCell.class] ? ((UITableViewCell *)cell).contentView : cell;
    UIView *best = nil;
    for (UIView *v in host.subviews) {
        if (v.hidden || v.alpha < 0.01 || v.bounds.size.width < 52 || v.bounds.size.height < 32 ||
            v.bounds.size.width >= cell.bounds.size.width-8 || [v isKindOfClass:UIControl.class]) continue;
        if (!best || v.bounds.size.width > best.bounds.size.width) best = v;
    }
    return best;
}

STBounds SoulBoundsInView(UIView *view, UIView *cell) {
    CGRect r = [view convertRect:view.bounds toView:cell];
    return (STBounds){r.origin.x, r.origin.y, r.size.width, r.size.height};
}

static STBounds BoundsInCell(UIView *view, UIView *cell) {
    return SoulBoundsInView(view, cell);
}

BOOL SoulCellIsCard(UIView *cell) {
    return [cell isKindOfClass:NSClassFromString(@"SOPrivateActionLinkBaseCell")] ||
           [cell isKindOfClass:NSClassFromString(@"SOPrivateShareUserCardCell")];
}

BOOL SoulCellFromMine(UIView *cell, UIView *anchor, BOOL *fromMine) {
    NSNumber *direction = nil;
    @try {
        id model = [cell valueForKey:@"model"];
        if (![model isKindOfClass:NSClassFromString(@"SOChatMessageModel")])
            model = [cell valueForKey:@"msgLayout"];
        if ([model isKindOfClass:NSClassFromString(@"SOChatMessageModel")])
            direction = [model valueForKey:@"fromMine"];
    } @catch (__unused NSException *error) {}
    if (![direction isKindOfClass:NSNumber.class]) {
        NSArray *pair = objc_getAssociatedObject(cell, &profileTimeKey);
        if (pair.count == 2 && [pair[0] isKindOfClass:NSNumber.class]) direction = pair[0];
    }
    if ([direction isKindOfClass:NSNumber.class]) {
        if (fromMine) *fromMine = direction.boolValue;
        return YES;
    }
    if (anchor && cell.bounds.size.width > 1) {
        CGRect r = [anchor convertRect:anchor.bounds toView:cell];
        if (fromMine) *fromMine = CGRectGetMidX(r) > cell.bounds.size.width / 2.0;
        return YES;
    }
    return NO;
}

UIView *SoulMessageAnchorView(UIView *cell, BOOL mine, UIView *fallback) {
    return TimeAnchor(cell, mine, fallback);
}

UIView *SoulCellAvatarView(UIView *cell) {
    return MountedView(cell, "_headPortraitView");
}

UIView *SoulCardFooterView(UIView *cell, UIView *anchor) {
    if (!SoulCellIsCard(cell) || !anchor) return nil;
    UIView *footer = MountedView(cell, "_bottomView");
    return (footer && [footer isDescendantOfView:anchor]) ? footer : nil;
}

int SoulCollectRowObstacles(UIView *cell, UIView *anchor, STBounds *out, int limit) {
    // 排除瞬态发送转圈 _messagesendingImage，避免发送→回执瞬间时间标签左右跳动重影
    static const char *excluded[] = {"_readImage", "_messageStatusImage",
        "_headPortraitView", "_selectModeView", "_msgFromTailView", "_leftEditBtn"};
    int count = 0;
    for (NSUInteger i=0; i<sizeof(excluded)/sizeof(excluded[0]) && count < limit; ++i) {
        UIView *v = MountedView(cell, excluded[i]);
        if (v && v != anchor) out[count++] = BoundsInCell(v, cell);
    }
    return count;
}

int SoulCollectFooterObstacles(UIView *cell, UIView *footer, STBounds *out, int limit) {
    if (!footer || footer.subviews.count > 16) return 0;
    int count = 0;
    for (UIView *child in footer.subviews) {
        if (count >= limit) break;
        if (child.hidden || child.alpha < 0.01 || CGRectIsEmpty(child.bounds)) continue;
        // Skip hairline separators across the top of the card footer.
        if (child.bounds.size.height <= 2.5 || child.bounds.size.width <= 2.5) continue;
        CGRect bounds = child.bounds;
        if ([child isKindOfClass:UILabel.class]) {
            UILabel *native = (UILabel *)child;
            if (!native.text.length && !native.attributedText.length) continue;
            bounds = [native textRectForBounds:bounds limitedToNumberOfLines:native.numberOfLines];
        } else if ([child isKindOfClass:UIImageView.class]) {
            if (!((UIImageView *)child).image) continue;
        }
        if (bounds.size.width < 1 || bounds.size.height < 1) continue;
        CGRect r = [child convertRect:bounds toView:cell];
        out[count++] = (STBounds){r.origin.x, r.origin.y, r.size.width, r.size.height};
    }
    return count;
}

void SoulRenderTime(UIView *cell, UIView *bubble, UIView *badge) {
    if (!trackedCells) trackedCells = [NSHashTable weakObjectsHashTable];
    [trackedCells addObject:cell];
    SoulTimeScopeMode scope = SoulTimeScope();
    if (scope == SoulTimeScopeBarOnly) {
        SoulRemoveTime(cell);
        return;
    }
    NSNumber *direction = nil;
    double seconds = 0;
    @try {
        id model = [cell valueForKey:@"model"];
        if (![model isKindOfClass:NSClassFromString(@"SOChatMessageModel")])
            model = [cell valueForKey:@"msgLayout"];
        if ([model isKindOfClass:NSClassFromString(@"SOChatMessageModel")]) {
            direction = [model valueForKey:@"fromMine"];
            seconds = ExtractTimestampSeconds(model);
        }
    } @catch (__unused NSException *error) {}
    if (![direction isKindOfClass:NSNumber.class] || seconds <= 0) {
        NSArray *pair = objc_getAssociatedObject(cell, &profileTimeKey);
        if (pair.count == 2) {
            direction = pair[0];
            seconds = [pair[1] isKindOfClass:NSNumber.class] ? [pair[1] doubleValue] : 0;
        }
    }
    if (!(seconds >= 946684800 && seconds < 4102444800.0) || ![direction isKindOfClass:NSNumber.class]) {
        SoulRemoveTime(cell);
        return;
    }
    BOOL mine = direction.boolValue;
    UIView *anchor = TimeAnchor(cell, mine, bubble);
    if (!anchor) { SoulRemoveTime(cell); return; }
    UILabel *label = objc_getAssociatedObject(cell, &timeLabelKey);
    if (!label) {
        label = [UILabel new];
        label.font = [UIFont monospacedDigitSystemFontOfSize:10 weight:UIFontWeightRegular];
        label.textColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
            return tc.userInterfaceStyle == UIUserInterfaceStyleDark
                ? [UIColor colorWithWhite:1.0 alpha:0.38]
                : [UIColor colorWithWhite:0.0 alpha:0.32];
        }];
        label.userInteractionEnabled = NO;
    }
    NSDate *date = [NSDate dateWithTimeIntervalSince1970:seconds];
    BOOL isCard = SoulCellIsCard(cell);
    NSInteger style = SoulTimeStyle();
    NSString *text = (scope == SoulTimeScopeCompact && !isCard)
        ? SoulFormatCompactTime(date, style)
        : SoulFormatTime(date, style);
    STBounds message = BoundsInCell(anchor, cell);
    STBounds obstacles[24];
    int count = SoulCollectRowObstacles(cell, anchor, obstacles, 16);
    if (badge && !badge.hidden) obstacles[count++] = BoundsInCell(badge, cell);
    UIView *footer = SoulCardFooterView(cell, anchor);
    STBounds footerRect = {0};
    if (footer) {
        footerRect = BoundsInCell(footer, cell);
        count += SoulCollectFooterObstacles(cell, footer, obstacles + count, 24 - count);
    }
    BOOL dated = [text containsString:@" "];
    for (int attempt=0; attempt<(isCard ? 4 : 2); ++attempt) {
        BOOL twoLines = attempt % 2;
        if (twoLines && !dated) continue;
        NSString *display = twoLines ? [text stringByReplacingOccurrencesOfString:@" " withString:@"\n"] : text;
        CGSize size = [display sizeWithAttributes:@{NSFontAttributeName:label.font}];
        if (twoLines) {
            CGFloat w = 0;
            for (NSString *part in [display componentsSeparatedByString:@"\n"])
                w = MAX(w, [part sizeWithAttributes:@{NSFontAttributeName:label.font}].width);
            size = CGSizeMake(w, 2*ceil(label.font.lineHeight));
        }
        STBounds f;
        CGFloat w = ceil(size.width)+1, h = ceil(size.height);
        BOOL fits = attempt < 2
            ? STTimeFrame(message, mine, cell.bounds.size.width, cell.bounds.size.height, w, h, obstacles, count, &f)
            : STCardTimeFrame(message, footerRect, mine, cell.bounds.size.width, cell.bounds.size.height, w, h, obstacles, count, &f);
        if (!fits) continue;
        CGRect frame = CGRectMake(f.x, f.y, f.w, f.h);
        [UIView performWithoutAnimation:^{
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            if (![label.text isEqualToString:display]) {
                label.numberOfLines = twoLines ? 2 : 1;
                label.text = display;
            }
            label.textAlignment = mine ? NSTextAlignmentRight : NSTextAlignmentLeft;
            if (label.superview != cell) {
                objc_setAssociatedObject(cell, &timeLabelKey, label, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [cell addSubview:label];
            }
            if (!CGRectEqualToRect(label.frame, frame)) label.frame = frame;
            [CATransaction commit];
        }];
        return;
    }
    SoulRemoveTime(cell);
}
