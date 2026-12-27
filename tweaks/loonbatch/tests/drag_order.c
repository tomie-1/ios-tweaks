#include "../DragOrder.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    LNDragRow pair[] = {{1,true,0}, {4,true,0}};
    assert(LNPlanDrag(pair, 2, 0, 6));
    assert(pair[0].slot == 1 && pair[1].slot == 3);
    pair[1].position = 2;
    assert(LNPlanDrag(pair, 2, 1, 6) && pair[0].slot == pair[1].slot);
    pair[1].position = 1;
    assert(!LNPlanDrag(pair, 2, 0, 6));
    assert(!LNPlanDrag(pair, 0, 0, 0));

    // 枚举八项中所有隐藏、可见、拖动组合。用完整列表逐项计数核对每个落点。
    unsigned cases = 0;
    for (unsigned visible = 1; visible < 256; visible++) {
        for (unsigned group = visible; group; group = (group - 1) & visible) {
            LNDragRow rows[8];
            size_t n = 0;
            for (unsigned j = 0; j < 8; j++)
                if (visible & (1u << j)) rows[n++] = (LNDragRow){j, (group >> j) & 1u, 0};
            for (size_t src = 0; src < n; src++) {
                if (!rows[src].moving) continue;
                assert(LNPlanDrag(rows, n, src, 8));
                for (size_t dst = 0; dst < n; dst++) {
                    size_t boundary = rows[dst].position + (dst > src);
                    size_t expected = 0;
                    for (size_t k = 0; k < boundary; k++) expected += !(group & (1u << k));
                    assert(rows[dst].slot == expected);
                    if (dst) assert(rows[dst].slot >= rows[dst-1].slot);
                    cases++;
                }
            }
        }
    }
    printf("Checked %u drop targets\n", cases);
}
