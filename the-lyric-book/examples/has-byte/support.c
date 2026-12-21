#include "lyric_native.h"
#include <string.h>

int32_t block_has(const uint8_t *p, uint64_t n, uint8_t target)
{
    if (n == 0) return 0;
    return memchr(p, target, (size_t)n) != NULL;
}
