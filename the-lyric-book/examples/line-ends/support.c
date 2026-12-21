#include "lyric_native.h"

ly_native_lines__Counts block_fold(uint8_t *p, uint64_t n)
{
    uint64_t out = 0, ends = 0;
    for (uint64_t i = 0; i < n; ++i) {
        if (p[i] == 13 && i + 1 < n && p[i + 1] == 10)
            continue;
        if (p[i] == 10) ++ends;
        p[out++] = p[i];
    }
    return (ly_native_lines__Counts){ .item0 = out, .item1 = ends };
}
