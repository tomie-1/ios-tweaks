#pragma once
#include <stdbool.h>
#include <math.h>

typedef struct { double x, y, w, h; } SFXBounds;

// The free edge is the side of the message facing the middle of the chat.
static inline bool SFXTimeFrame(SFXBounds message, bool mine, double rowWidth,
                                double rowHeight, double w, double h,
                                const SFXBounds *obstacles, int count, SFXBounds *result) {
    if (message.w <= 0 || message.h <= 0 || w <= 0 || h <= 0) return false;
    double y = message.y + (message.h - h) / 2;
    double start = mine ? message.x - w - 6 : message.x + message.w + 6;
    double x = start;
    // Move outward past the read/delivery indicators, never across the message.
    for (int pass = 0; pass <= count; ++pass) {
        if (x < 3 || x + w > rowWidth - 3 || y < 0 || y + h > rowHeight ||
            fabs(x - start) > 48) return false;
        bool blocked = false;
        for (int i = 0; i < count; ++i) {
            SFXBounds b = obstacles[i];
            if (b.w <= 0 || b.h <= 0 || y >= b.y+b.h || y+h <= b.y ||
                x >= b.x+b.w+2 || x+w <= b.x-2) continue;
            x = mine ? b.x - 3 - w : b.x + b.w + 3;
            blocked = true;
            break;
        }
        if (!blocked) {
            *result = (SFXBounds){x, y, w, h};
            return true;
        }
    }
    return false;
}


// A wide share card can leave less than a timestamp on either side.
// Keep the footer's native icon and type label clear, then try the row margins.
static inline bool SFXCardTimeFrame(SFXBounds card, SFXBounds footer, bool mine,
                                   double rowWidth, double rowHeight, double w, double h,
                                   const SFXBounds *obstacles, int count, SFXBounds *result) {
    if (!(card.w > 0 && card.h > 0 && w > 0 && h > 0)) return false;
    double edge = mine ? card.x + card.w - w : card.x;
    SFXBounds choices[] = {
        {footer.x + footer.w - w - 9, footer.y + (footer.h - h)/2, w, h},
        {footer.x + 9, footer.y + (footer.h - h)/2, w, h},
        {edge, card.y + card.h + 1, w, h},
        {edge, card.y - h - 1, w, h}
    };
    for (int i=0; i<4; i++) {
        SFXBounds f = choices[i];
        if (i < 2 && (footer.w < w+18 || footer.h < h+2 ||
                      f.x < card.x || f.x+w > card.x+card.w ||
                      f.y < card.y || f.y+h > card.y+card.h)) continue;
        if (f.x < 2 || f.x+w > rowWidth-2 || f.y < 0 || f.y+h > rowHeight) continue;
        bool clear = true;
        for (int j=0; j<count; j++) {
            SFXBounds b = obstacles[j];
            if (f.x < b.x+b.w+3 && f.x+w+3 > b.x && f.y < b.y+b.h && f.y+h > b.y) {
                clear = false;
                break;
            }
        }
        if (clear) { *result = f; return true; }
    }
    return false;
}

static inline bool SFXBoundsOverlap(SFXBounds a, SFXBounds b, double padX, double padY) {
    if (a.w <= 0 || a.h <= 0 || b.w <= 0 || b.h <= 0) return false;
    return a.x < b.x + b.w + padX && a.x + a.w + padX > b.x &&
           a.y < b.y + b.h + padY && a.y + a.h + padY > b.y;
}

static inline bool SFXClearOf(SFXBounds f, const SFXBounds *obstacles, int count,
                              double padX, double padY) {
    for (int i = 0; i < count; ++i) {
        if (SFXBoundsOverlap(f, obstacles[i], padX, padY)) return false;
    }
    return true;
}

// Place the low-key anti-recall label in a fixed slot directly centered under the avatar
// whenever an avatar is visible and there is room below it, avoiding any collision with
// bubbles, cards, status icons, or timestamps. Falls back cleanly when no avatar is shown.
static inline bool SFXRecallBadgeFrame(SFXBounds anchor, SFXBounds avatar, bool hasAvatar,
                                       SFXBounds footer, bool hasFooter,
                                       bool mine, double rowWidth, double rowHeight,
                                       double w, double h,
                                       const SFXBounds *footerObstacles, int footerCount,
                                       const SFXBounds *rowObstacles, int rowCount,
                                       SFXBounds *result) {
    if (anchor.w <= 0 || anchor.h <= 0 || w <= 0 || h <= 0 ||
        rowWidth <= 0 || rowHeight <= 0) return false;

    if (hasAvatar && avatar.w > 0 && avatar.h > 0) {
        double ax = avatar.x + (avatar.w - w) / 2.0;
        if (ax < 2.0) ax = 2.0;
        if (ax + w > rowWidth - 2.0) ax = rowWidth - w - 2.0;
        // Always keep the exact same +2pt gap beneath the avatar on every row (cards and
        // compact single-line messages alike). Next row's avatar starts at y=6pt, so a
        // 2-5pt overflow past a tight single-line rowHeight never touches the next avatar.
        double belowY = avatar.y + avatar.h + 2.0;
        if (belowY >= 0.0 && belowY + h <= rowHeight + 8.0) {
            SFXBounds f = {ax, belowY, w, h};
            if (!SFXBoundsOverlap(f, anchor, 0.0, 0.0)) {
                *result = f;
                return true;
            }
        }
    }

    if (hasFooter && footer.w >= w + 16 && footer.h >= h + 2) {
        double fy = footer.y + (footer.h - h) / 2.0;
        double leftEnd = footer.x;
        bool hasLeft = false;
        for (int i = 0; i < footerCount; ++i) {
            SFXBounds b = footerObstacles[i];
            if (b.w <= 2.5 || b.h <= 2.5) continue;
            if (b.x < footer.x + footer.w * 0.65 && b.x + b.w > leftEnd) {
                leftEnd = b.x + b.w;
                hasLeft = true;
            }
        }
        SFXBounds footerChoices[3] = {
            {hasLeft ? leftEnd + 6.0 : footer.x + 10.0, fy, w, h},
            {footer.x + footer.w - w - 9.0, fy, w, h},
            {footer.x + 9.0, fy, w, h}
        };
        for (int i = 0; i < 3; ++i) {
            SFXBounds f = footerChoices[i];
            if (f.x < footer.x + 6.0 || f.x + w > footer.x + footer.w - 8.0) continue;
            if (f.x < anchor.x || f.x + w > anchor.x + anchor.w ||
                f.y < anchor.y || f.y + h > anchor.y + anchor.h) continue;
            if (f.x < 2.0 || f.x + w > rowWidth - 2.0 ||
                f.y < 0.0 || f.y + h > rowHeight) continue;
            if (SFXClearOf(f, footerObstacles, footerCount, 3.0, 0.0)) {
                *result = f;
                return true;
            }
        }
    }

    // Standard messages: prefer directly below the bubble/card when the row has room.
    double alignedX = mine ? anchor.x + anchor.w - w : anchor.x;
    if (alignedX < 4.0) alignedX = 4.0;
    if (alignedX + w > rowWidth - 4.0) alignedX = rowWidth - w - 4.0;
    if (alignedX >= 2.0 && alignedX + w <= rowWidth - 2.0) {
        double belowGaps[2] = {2.0, 1.0};
        for (int g = 0; g < 2; ++g) {
            SFXBounds f = {alignedX, anchor.y + anchor.h + belowGaps[g], w, h};
            if (f.y >= 0.0 && f.y + h <= rowHeight - 0.5 &&
                SFXClearOf(f, rowObstacles, rowCount, 2.0, 0.0)) {
                *result = f;
                return true;
            }
        }
    }

    // Side margin aligned near the bottom of the anchor (avoids clipping when row margin is tight).
    double sideY = anchor.h >= h ? anchor.y + anchor.h - h : anchor.y + (anchor.h - h) / 2.0;
    double sideStart = mine ? anchor.x - w - 6.0 : anchor.x + anchor.w + 6.0;
    double sideX = sideStart;
    for (int pass = 0; pass <= rowCount; ++pass) {
        if (sideX < 3.0 || sideX + w > rowWidth - 3.0 ||
            sideY < 0.0 || sideY + h > rowHeight ||
            fabs(sideX - sideStart) > 48.0) break;
        bool blocked = false;
        for (int i = 0; i < rowCount; ++i) {
            SFXBounds b = rowObstacles[i];
            if (!SFXBoundsOverlap((SFXBounds){sideX, sideY, w, h}, b, 2.0, 0.0)) continue;
            sideX = mine ? b.x - 3.0 - w : b.x + b.w + 3.0;
            blocked = true;
            break;
        }
        if (!blocked) {
            *result = (SFXBounds){sideX, sideY, w, h};
            return true;
        }
    }

    // Above the anchor if there is clean top margin.
    if (alignedX >= 2.0 && alignedX + w <= rowWidth - 2.0) {
        SFXBounds above = {alignedX, anchor.y - h - 2.0, w, h};
        if (above.y >= 1.0 && above.y + h <= rowHeight &&
            SFXClearOf(above, rowObstacles, rowCount, 2.0, 0.0)) {
            *result = above;
            return true;
        }
    }

    // Fallback inside large cards/media when no outside margin exists at all.
    if (anchor.w >= w + 16.0 && anchor.h >= h + 16.0) {
        double innerY = anchor.y + anchor.h - h - 6.0;
        SFXBounds innerChoices[2] = {
            {mine ? anchor.x + 8.0 : anchor.x + anchor.w - w - 8.0, innerY, w, h},
            {mine ? anchor.x + anchor.w - w - 8.0 : anchor.x + 8.0, innerY, w, h}
        };
        for (int i = 0; i < 2; ++i) {
            SFXBounds f = innerChoices[i];
            if (f.x < 2.0 || f.x + w > rowWidth - 2.0 ||
                f.y < 0.0 || f.y + h > rowHeight) continue;
            if (!hasFooter || SFXClearOf(f, footerObstacles, footerCount, 3.0, 0.0)) {
                *result = f;
                return true;
            }
        }
    }

    return false;
}
