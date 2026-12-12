#include <assert.h>
#include <stdio.h>
#include "../Features/TimePosition.h"

int main(void) {
    int cases = 0;
    for (int row = 320; row <= 440; row += 20) {
        for (int height = 17; height <= 201; height += 8) {
            for (int width = 29; width <= 165; width += 17) {
                SFXBounds left = {42, 7, width, height};
                SFXBounds right = {row - 42 - width, 7, width, height};
                SFXBounds a, b;
                assert(SFXTimeFrame(left, false, row, height + 14, 39, 12, NULL, 0, &a));
                assert(SFXTimeFrame(right, true, row, height + 14, 39, 12, NULL, 0, &b));
                assert(a.x == 42 + width + 6 && b.x + b.w == right.x - 6);
                assert(a.x + b.x + b.w == row);
                assert(a.y == b.y && a.y + 6 == 7 + height / 2.0);
                SFXBounds icons[] = {{right.x-31, b.y, 12, 12}, {right.x-16, b.y, 14, 12}};
                assert(SFXTimeFrame(right, true, row, height+14, 39, 12, icons, 2, &b));
                assert(b.x + b.w <= icons[0].x - 2 && b.y == a.y);
                ++cases;
            }
        }
    }
    SFXBounds card = {65, 5, 232, 130}, time;
    assert(!SFXTimeFrame(card, true, 320, 150, 100, 12, NULL, 0, &time));
    assert(SFXTimeFrame(card, true, 320, 150, 50, 24, NULL, 0, &time));
    assert(time.y + 12 == 70);
    SFXBounds blocked = {0, 40, 65, 70};
    assert(!SFXTimeFrame(card, true, 320, 150, 50, 24, &blocked, 1, &time));
    SFXBounds wide = {12, 5, 296, 140}, footer = {12, 115, 296, 30};
    SFXBounds type = {18, 120, 76, 20};
    for (int mine = 0; mine <= 1; mine++) {
        assert(!SFXTimeFrame(wide, mine, 320, 150, 94, 13, &type, 1, &time));
        assert(SFXCardTimeFrame(wide, footer, mine, 320, 150, 94, 13, &type, 1, &time));
        assert(time.x >= 97 && time.y + 6.5 == 130);
        SFXBounds full = footer;
        assert(!SFXCardTimeFrame(wide, footer, mine, 320, 150, 94, 13, &full, 1, &time));
        assert(SFXCardTimeFrame(wide, footer, mine, 320, 168, 94, 13, &full, 1, &time));
        assert(time.y > 145);
    }

    // Fixed slot directly centered under avatar for all message types (cards + regular bubbles).
    SFXBounds leftAvatar = {16, 6, 40, 40};
    SFXBounds rightAvatar = {428 - 16 - 40, 6, 40, 40};
    SFXBounds profileCard = {66, 6, 300, 108};
    SFXBounds profileFooter = {66, 82, 300, 32};
    SFXBounds footerItems[2] = {
        {66, 82, 300, 0.5},   // top hairline separator
        {78, 90, 48, 16}      // "个人主页" label text rect
    };
    SFXBounds badge;
    // With visible avatar: "已撤回" (27x11 at 8.5pt ceil lineHeight) sits centered at the exact
    // same +2pt offset beneath the avatar for both tall cards (114pt) and compact 52pt/55pt rows.
    assert(SFXRecallBadgeFrame(profileCard, leftAvatar, true, profileFooter, true, false,
                               428, 114, 27, 11, footerItems, 2, &leftAvatar, 1, &badge));
    assert(badge.x == leftAvatar.x + (leftAvatar.w - 27) / 2.0);
    assert(badge.y == leftAvatar.y + leftAvatar.h + 2.0);
    assert(badge.x + badge.w <= profileCard.x);
    double cardBadgeY = badge.y;

    // Without visible avatar (e.g. own message with avatar hidden): falls back neatly into card footer next to type label.
    for (int mine = 0; mine <= 1; mine++) {
        assert(SFXRecallBadgeFrame(profileCard, (SFXBounds){0}, false, profileFooter, true, mine,
                                   428, 114, 27, 11, footerItems, 2, NULL, 0, &badge));
        assert(badge.x >= footerItems[1].x + footerItems[1].w + 5.0);
        assert(badge.x + badge.w <= profileFooter.x + profileFooter.w - 8.0);
        assert(badge.y >= profileFooter.y && badge.y + badge.h <= profileFooter.y + profileFooter.h);
        SFXBounds timeObs[2] = {footerItems[1], badge};
        // Full yyyy-MM-dd HH:mm:ss timestamp (~114pt) must also fit next to badge in profile footer.
        assert(SFXCardTimeFrame(profileCard, profileFooter, mine, 428, 114,
                                114, 13, timeObs, 2, &time));
        assert(time.x >= badge.x + badge.w + 3.0);
        assert(time.y >= profileFooter.y && time.y + time.h <= profileFooter.y + profileFooter.h);
    }

    // Standard bubbles with avatar: exact same avatar+2pt Y as tall cards, including compact 52pt rows at h=11.
    SFXBounds leftBubble = {66, 8, 140, 38};
    SFXBounds rightBubble = {428 - 66 - 140, 8, 140, 38};
    assert(SFXRecallBadgeFrame(leftBubble, leftAvatar, true, (SFXBounds){0}, false, false,
                               428, 55, 27, 11, NULL, 0, &leftAvatar, 1, &badge));
    assert(badge.x == leftAvatar.x + (leftAvatar.w - 27) / 2.0 && badge.y == cardBadgeY);
    assert(SFXRecallBadgeFrame(rightBubble, rightAvatar, true, (SFXBounds){0}, false, true,
                               428, 55, 27, 11, NULL, 0, &rightAvatar, 1, &badge));
    assert(badge.x == rightAvatar.x + (rightAvatar.w - 27) / 2.0 && badge.y == cardBadgeY);
    assert(SFXRecallBadgeFrame(leftBubble, leftAvatar, true, (SFXBounds){0}, false, false,
                               428, 52, 27, 11, NULL, 0, &leftAvatar, 1, &badge));
    assert(badge.x == leftAvatar.x + (leftAvatar.w - 27) / 2.0 && badge.y == cardBadgeY);

    // Without avatar: goes below bubble aligned to its side; if row is tight, moves to side instead of clipping.
    assert(SFXRecallBadgeFrame(leftBubble, (SFXBounds){0}, false, (SFXBounds){0}, false, false,
                               428, 62, 29, 11, NULL, 0, NULL, 0, &badge));
    assert(badge.x == leftBubble.x && badge.y >= leftBubble.y + leftBubble.h && badge.y + badge.h <= 62);
    assert(SFXRecallBadgeFrame(leftBubble, (SFXBounds){0}, false, (SFXBounds){0}, false, false,
                               428, 52, 29, 11, NULL, 0, NULL, 0, &badge));
    assert(badge.x >= leftBubble.x + leftBubble.w + 6.0 && badge.y + badge.h <= 52);

    // Full-bleed card without avatar, footer, or outside margins: falls back safely inside card.
    SFXBounds fullCard = {12, 4, 296, 132};
    assert(SFXRecallBadgeFrame(fullCard, (SFXBounds){0}, false, (SFXBounds){0}, false, false,
                               320, 140, 29, 11, NULL, 0, NULL, 0, &badge));
    assert(badge.x >= fullCard.x && badge.x + badge.w <= fullCard.x + fullCard.w);
    assert(badge.y >= fullCard.y && badge.y + badge.h <= fullCard.y + fullCard.h);

    printf("OK: %d mirrored layout cases plus card, avatar slot, and recall badge checks\n", cases);
}
