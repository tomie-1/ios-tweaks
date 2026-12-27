#pragma once
#include <stdbool.h>
#include <stddef.h>

typedef struct {
    size_t position; // 在完整分组中的下标
    bool moving;
    size_t slot;     // 移除拖动组后，前面保留的条目数
} LNDragRow;

static inline bool LNPlanDrag(LNDragRow *rows, size_t count, size_t source, size_t total) {
    if (source >= count || !rows[source].moving) return false;
    size_t removed = 0;
    for (size_t i = 0; i < count; i++) {
        if (rows[i].position >= total || (i && rows[i-1].position >= rows[i].position)) return false;
        // 选中行消失后，上下边界是同一位置。未选中行向下拖时才越过它。
        rows[i].slot = rows[i].position - removed + (i > source && !rows[i].moving);
        removed += rows[i].moving;
    }
    return true;
}
