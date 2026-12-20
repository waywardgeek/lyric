// Private to generated fiber programs. The scheduler owns a context until
// its body has returned and execution is back on the scheduler stack.
#include <stdint.h>
#include <sys/mman.h>
#include <unistd.h>
#define MINICORO_IMPL
#define MCO_USE_VMEM_ALLOCATOR
#include "minicoro.h"

static mco_coro *ly_fiber_create(void (*body)(mco_coro *), void *data, size_t usable) {
    long page_size = sysconf(_SC_PAGESIZE);
    if (page_size <= 0) {
        return NULL;
    }
    size_t page = (size_t)page_size;
    if (page > (SIZE_MAX - usable) / 2) {
        return NULL;
    }
    // One page for alignment and one for the guard. The mapping also holds
    // minicoro's metadata, so protect only a full page inside the stack.
    mco_desc desc = mco_desc_init(body, usable + 2 * page);
    desc.user_data = data;
    mco_coro *co = NULL;
    if (mco_create(&co, &desc) != MCO_SUCCESS) {
        return NULL;
    }
    uintptr_t base = (uintptr_t)co->stack_base;
    uintptr_t guard = (base + page - 1) / page * page;
    if (guard + page + usable > base + co->stack_size ||
        mprotect((void *)guard, page, PROT_NONE) != 0) {
        mco_destroy(co);
        return NULL;
    }
    return co;
}

#ifdef LYRIC_FIBER_ENTRY
static void ly_fiber_body(mco_coro *co) {
    ly_fiber_entry *entry = mco_get_user_data(co);
    if (entry->invoke) {
        entry->invoke(entry);
    } else {
        entry->run();
    }
}

// The saved trace head lives on the same stack as the frames it links.
static inline void ly_cooperate(ly_site site) {
#if LY_TRACE
    ly_frame *fiber = ly_current_frame;
#endif
    mco_result result = mco_yield(mco_running());
#if LY_TRACE
    ly_current_frame = fiber;
#endif
    if (result != MCO_SUCCESS) {
        ly_fail("LYR017", site, "cannot suspend fiber");
    }
}

// The opaque pointer crosses the generated C boundary, never the stack itself.
static void *ly_run_fiber(ly_fiber_entry *entry, void *saved, ly_site site) {
    mco_coro *co = saved;
    if (!co) {
        co = ly_fiber_create(ly_fiber_body, entry, entry->stack_bytes);
        if (!co) {
            ly_fail("LYR008", site, "cannot allocate guarded fiber stack");
        }
    }
#if LY_TRACE
    ly_frame *scheduler = ly_current_frame;
    ly_current_frame = NULL;
#endif
    mco_result result = mco_resume(co);
#if LY_TRACE
    ly_current_frame = scheduler;
#endif
    if (result != MCO_SUCCESS) {
        ly_fail("LYR017", site, "cannot resume fiber");
    }
    if (mco_status(co) == MCO_SUSPENDED) {
        return co;
    }
    if (mco_status(co) != MCO_DEAD || mco_destroy(co) != MCO_SUCCESS) {
        ly_fail("LYR017", site, "cannot release fiber stack");
    }
    return NULL;
}
#endif
