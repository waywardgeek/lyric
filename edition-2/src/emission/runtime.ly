package compiler
import "common"

// Scalar output still uses static byte constants; array helpers manage backing
// storage for generated owners without a runtime ownership registry. Meanwhile,
// each active generated function owns one automatic linked call frame. Arithmetic
// guards precede checked C operations in safe mode. Unsafe mode removes those
// guards while retaining explicitly defined wrapping and remainder behavior. Native C compilation is deliberately outside the compiler CLI here.
const EMISSION_RUNTIME: [u8] = """
#include <stdbool.h>
#include <stdint.h>
#include <limits.h>
#include <float.h>
#include <math.h>
_Static_assert(CHAR_BIT == 8, "Lyric requires eight-bit bytes");
_Static_assert(FLT_RADIX == 2 && sizeof(float) == 4 && FLT_MANT_DIG == 24 &&
    FLT_MIN_EXP == -125 && FLT_MAX_EXP == 128 && FLT_HAS_SUBNORM == 1,
    "Lyric requires binary32 float with subnormals");
_Static_assert(sizeof(double) == 8 && DBL_MANT_DIG == 53 &&
    DBL_MIN_EXP == -1021 && DBL_MAX_EXP == 1024 && DBL_HAS_SUBNORM == 1,
    "Lyric requires binary64 double with subnormals");
#if defined(__FAST_MATH__) || (defined(__FINITE_MATH_ONLY__) && __FINITE_MATH_ONLY__ != 0)
#error "Lyric requires IEEE floating behavior; fast-math and finite-math-only are unsupported"
#endif
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <signal.h>
#include <string.h>

#if LY_SAFE
#ifndef __has_builtin
#error "Lyric requires checked arithmetic builtins"
#else
#if !__has_builtin(__builtin_add_overflow) || !__has_builtin(__builtin_sub_overflow) || !__has_builtin(__builtin_mul_overflow)
#error "Lyric requires checked addition, subtraction, and multiplication builtins"
#endif
#endif
#endif

typedef struct { unsigned char dummy; } ly_unit;

typedef struct { const char *file; uint64_t line; uint64_t column; } ly_site;
#if LY_TRACE
typedef struct ly_frame {
    const char *name;
    struct ly_frame *previous;
} ly_frame;
static ly_frame *ly_current_frame = NULL;
#endif

// Negatives precede nonnegatives. Conversion to uint64_t preserves order within
// either sign group, including INT64_MIN, without negation or overflowing math.
static inline int ly_compare_integer(int a_negative, uint64_t a, int b_negative, uint64_t b) {
    if (a_negative != b_negative) {
        return a_negative ? -1 : 1;
    }
    if (a < b) {
        return -1;
    }
    if (a > b) {
        return 1;
    }
    return 0;
}

// bits is already masked to width. In the negative case the complemented
// magnitude-minus-one fits int64_t, including the signed-minimum boundary.
static inline int64_t ly_signed_bits(uint64_t bits, unsigned width) {
    uint64_t mask = width == 64 ? UINT64_MAX : (UINT64_C(1) << width) - 1;
    if ((bits & (UINT64_C(1) << (width - 1))) != 0) {
        return -INT64_C(1) - (int64_t)((~bits) & mask);
    }
    return (int64_t)bits;
}

static void ly_fail(const char *code, ly_site site, const char *message) {
    fprintf(stderr, "%s:%" PRIu64 ":%" PRIu64 ": runtime error %s: %s\n",
        site.file, site.line, site.column, code, message);
#if LY_TRACE
    for (ly_frame *frame = ly_current_frame; frame != NULL; frame = frame->previous) {
        fprintf(stderr, "  in %s\n", frame->name);
    }
#endif
    exit(1);
}

// Width and precision do not establish integer-compatible byte order.
static inline uint32_t ly_f32_bits(float value, ly_site site) {
    uint32_t encoding;
#if LY_SAFE
    const float probe = -2.5;
    memcpy(&encoding, &probe, sizeof encoding);
    if (encoding != UINT32_C(0xc0200000)) {
        fprintf(stderr, "%s: Lyric requires IEEE binary32 integer-compatible bit encoding\n", site.file);
        exit(1);
    }
#else
    (void)site;
#endif
    memcpy(&encoding, &value, sizeof encoding);
    return encoding;
}

/* Exact unsigned product. Output parameters use the caller's canonical tuple
 * fields, avoiding a second aggregate ABI. Every fallback intermediate fits in
 * uint64_t: 32-bit limbs bound the products and the two carry additions.
 * Portable arithmetic adapted from Ryu umul128, Copyright 2018 Ulf Adams,
 * under Apache-2.0. Pinned source and license: third_party/ryu/PROVENANCE.md,
 * third_party/ryu/LICENSE-APACHE. */
static void ly_mul_wide_u64(uint64_t left, uint64_t right, uint64_t *low, uint64_t *high)
{
#if defined(__SIZEOF_INT128__) && __SIZEOF_INT128__ == 16
    unsigned __int128 product = (unsigned __int128)left * (unsigned __int128)right;
    *low = (uint64_t)product;
    *high = (uint64_t)(product >> 64);
#else
    uint64_t mask = UINT64_C(0xffffffff);
    uint64_t left_low = left & mask;
    uint64_t left_high = left >> 32;
    uint64_t right_low = right & mask;
    uint64_t right_high = right >> 32;
    uint64_t bottom = left_low * right_low;
    uint64_t middle = left_high * right_low + (bottom >> 32);
    uint64_t middle_low = middle & mask;
    uint64_t middle_high = middle >> 32;
    middle_low += left_low * right_high;
    *low = (middle_low << 32) | (bottom & mask);
    *high = left_high * right_high + middle_high + (middle_low >> 32);
#endif
}

static inline uint64_t ly_f64_bits(double value, ly_site site) {
    uint64_t encoding;
#if LY_SAFE
    const double probe = -2.5;
    memcpy(&encoding, &probe, sizeof encoding);
    if (encoding != UINT64_C(0xc004000000000000)) {
        fprintf(stderr, "%s: Lyric requires IEEE binary64 integer-compatible bit encoding\n", site.file);
        exit(1);
    }
#else
    (void)site;
#endif
    memcpy(&encoding, &value, sizeof encoding);
    return encoding;
}

// Array storage is owned by generated locals/temporaries, never by a registry.
// Metadata counts elements; stride and all allocation products use size_t only
// after validation. Spare capacity contains no initialized children.
typedef struct { void *data; uint64_t length; uint64_t capacity; } ly_array;

static inline ly_array ly_array_new(uint64_t capacity, size_t stride, ly_site site) {
    if (stride == 0 || capacity > SIZE_MAX / stride) {
        ly_fail("LYR007", site, "array allocation size overflow");
    }
    ly_array result = {NULL, 0, capacity};
    if (capacity != 0) {
        result.data = malloc((size_t)capacity * stride);
        if (result.data == NULL) {
            ly_fail("LYR008", site, "out of memory");
        }
    }
    return result;
}

static inline void ly_array_reserve(ly_array *array, uint64_t required,
    size_t stride, ly_site site) {
    if (stride == 0 || required > SIZE_MAX / stride) {
        ly_fail("LYR007", site, "array allocation size overflow");
    }
    if (required <= array->capacity) {
        return;
    }
    uint64_t limit = SIZE_MAX / stride;
    uint64_t increment = array->capacity / 2;
    if (increment == 0) {
        increment = 1;
    }
    uint64_t capacity = limit;
    if (increment <= limit - array->capacity) {
        capacity = array->capacity + increment;
    }
    if (capacity < required) {
        capacity = required;
    }
    // Do not publish replacement metadata before allocation succeeds.
    void *replacement = realloc(array->data, (size_t)capacity * stride);
    if (replacement == NULL) {
        ly_fail("LYR008", site, "out of memory");
    }
    array->data = replacement;
    array->capacity = capacity;
}

// Class columns and chunk directories grow only when full. All strides
// here are sizeof a complete type. Never clamp away an impossible request.
static inline void ly_class_reserve(ly_array *buffer, uint64_t required,
    size_t stride, ly_site site) {
    if (required <= buffer->capacity) {
        return;
    }
    uint64_t limit = SIZE_MAX / stride;
    uint64_t preferred = buffer->capacity > limit / 2 ? limit : buffer->capacity * 2;
    ly_array_reserve(buffer, preferred > required ? preferred : required, stride, site);
}

static inline void ly_array_drop(ly_array *array, unsigned depth) {
    if (depth > 1) {
        ly_array *children = array->data;
        for (uint64_t i = 0; i < array->length; i += 1) {
            ly_array_drop(&children[i], depth - 1);
        }
    }
    free(array->data);
    *array = (ly_array){0};
}

static inline ly_array ly_array_copy(ly_array source, unsigned depth,
    size_t scalar_size, ly_site site) {
    size_t stride = depth > 1 ? sizeof(ly_array) : scalar_size;
    ly_array result = ly_array_new(source.length, stride, site);
    if (depth > 1) {
        ly_array *from = source.data;
        ly_array *to = result.data;
        for (uint64_t i = 0; i < source.length; i += 1) {
            to[i] = ly_array_copy(from[i], depth - 1, scalar_size, site);
            result.length += 1;
        }
    } else if (source.length != 0) {
        memcpy(result.data, source.data, (size_t)source.length * stride);
        result.length = source.length;
    }
    return result;
}

// Shrinking releases removed nested owners before changing length. Growing
// initializes every new slot before exposing it. Truncation preserves capacity;
// resize-to-zero releases backing storage, as required by the language.
static inline void ly_array_resize(ly_array *array, uint64_t length,
    unsigned depth, size_t scalar_size, bool truncate_only, ly_site site) {
    if (truncate_only && length >= array->length) {
        return;
    }
    if (length < array->length && depth > 1) {
        ly_array *children = array->data;
        for (uint64_t i = length; i < array->length; i += 1) {
            ly_array_drop(&children[i], depth - 1);
        }
    }
    if (length == 0 && !truncate_only) {
        free(array->data);
        *array = (ly_array){0};
        return;
    }
    if (length > array->length) {
        size_t stride = depth > 1 ? sizeof(ly_array) : scalar_size;
        ly_array_reserve(array, length, stride, site);
        if (depth > 1) {
            ly_array *children = array->data;
            for (uint64_t i = array->length; i < length; i += 1) {
                children[i] = (ly_array){0};
            }
        } else {
            unsigned char *data = array->data;
            size_t offset = (size_t)array->length * stride;
            size_t bytes = (size_t)(length - array->length) * stride;
            memset(data + offset, 0, bytes);
        }
    }
    array->length = length;
}

// Establish predictable pipe failure before any user code executes.
static void ly_init(ly_site site) {
#ifdef SIGPIPE
    if (signal(SIGPIPE, SIG_IGN) == SIG_ERR) {
        ly_fail("LYR002", site, "output failure");
    }
#else
    (void)site;
#endif
}

static void ly_overflow(const char *type, const char *operation, ly_site site) {
    char message[80];
    snprintf(message, sizeof message, "integer overflow in %s %s", type, operation);
    ly_fail("LYR001", site, message);
}

static bool ly_bytes_equal(const ly_array *a, const ly_array *b) {
    return a->length == b->length &&
        (!a->length || memcmp(a->data, b->data, a->length) == 0);
}

static bool ly_bytes_less(const ly_array *a, const ly_array *b) {
    uint64_t n = a->length < b->length ? a->length : b->length;
    int order = n ? memcmp(a->data, b->data, n) : 0;
    return order ? order < 0 : a->length < b->length;
}

static uint64_t ly_bytes_hash(const ly_array *a) {
    const uint8_t *bytes = a->data;
    uint64_t hash = UINT64_C(14695981039346656037);
    for (uint64_t i = 0; i < a->length; ++i) {
        hash = (hash ^ bytes[i]) * UINT64_C(1099511628211);
    }
    return hash;
}

static ly_unit ly_print(const ly_array *bytes, bool newline, ly_site site) {
    uint64_t offset = 0;
    while (offset < bytes->length) {
        uint64_t remaining = bytes->length - offset;
        size_t chunk = remaining > SIZE_MAX ? SIZE_MAX : (size_t)remaining;
        size_t written = fwrite((const uint8_t *)bytes->data + offset, 1, chunk, stdout);
        if (written == 0 || ferror(stdout)) {
            ly_fail("LYR002", site, "output failure");
        }
        offset += written;
    }
    if (newline && fputc('\n', stdout) == EOF) {
        ly_fail("LYR002", site, "output failure");
    }
    if (fflush(stdout) == EOF) {
        ly_fail("LYR002", site, "output failure");
    }
    return (ly_unit){0};
}

#if LY_SAFE
static ly_unit ly_assert(bool condition, ly_site site) {
    if (!condition) {
        ly_fail("LYR010", site, "assertion failed");
    }
    return (ly_unit){0};
}
#else
/* IR already evaluated the condition into a temporary. */
#define ly_assert(condition, ...) ((ly_unit){0})
#endif

/* Validate before shifting: C requires a count below the promoted width.
   Unsigned low-bit operations define left shift and explicit signed-right fill. */
static inline uint64_t ly_shift(uint64_t value, uint64_t count, int negative_count,
                                unsigned width, int right, int signed_value, ly_site site) {
#if LY_SAFE
    if (negative_count || count >= width) {
        ly_fail("LYR004", site, "integer shift count outside operand width");
    }
#endif
    uint64_t mask = width == 64 ? UINT64_MAX : (UINT64_C(1) << width) - 1;
    uint64_t bits = value & mask;
    if (!right) { return (bits << count) & mask; }
    uint64_t result = bits >> count;
    if (signed_value && count != 0 && (bits & (UINT64_C(1) << (width - 1)))) {
        result |= mask ^ (mask >> count);
    }
    return result;
}
static inline void ly_conversion(const char *type, ly_site site) {
    char message[96];
    snprintf(message, sizeof message, "integer conversion outside %s range", type);
    ly_fail("LYR005", site, message);
}
/* Unsigned negation obtains magnitude even for INT64_MIN. The checked path
   validates the mathematical value before masking and signed reconstruction. */
static inline uint64_t ly_convert(uint64_t bits, bool negative, unsigned width,
                                  bool target_signed, bool checked,
                                  const char *type, ly_site site) {
    uint64_t mask = width == 64 ? UINT64_MAX : (UINT64_C(1) << width) - 1;
#if LY_SAFE
    if (checked) {
        uint64_t magnitude = negative ? UINT64_C(0) - bits : bits;
        uint64_t limit = mask;
        if (target_signed) {
            limit = UINT64_C(1) << (width - 1);
            if (!negative) {
                limit -= 1;
            }
        }
        if ((negative && !target_signed) || magnitude > limit) {
            char message[96];
            snprintf(message, sizeof message, "integer conversion outside %s range", type);
            ly_fail("LYR005", site, message);
        }
    }
 #endif
    return bits & mask;
}
/* Division checks precede the operation. Remainder handles min/-1 without
   executing C's undefined signed remainder operation. */
static inline int64_t ly_idiv(int64_t a, int64_t b, int64_t minimum,
    int64_t maximum, const char *type, ly_site site) {
    (void)maximum;
#if LY_SAFE
    if (b == 0) {
        ly_fail("LYR003", site, "integer division or remainder by zero");
    }
#endif
#if LY_SAFE
    if (a == minimum && b == -1) {
        ly_overflow(type, "division", site);
    }
#endif
    return a / b;
}

static inline int64_t ly_irem(int64_t a, int64_t b, int64_t minimum,
    int64_t maximum, const char *type, ly_site site) {
    (void)maximum;
    (void)type;
#if LY_SAFE
    if (b == 0) {
        ly_fail("LYR003", site, "integer division or remainder by zero");
    }
#endif
    if (a == minimum && b == -1) {
        return 0;
    }
    return a % b;
}

static inline uint64_t ly_udiv(uint64_t a, uint64_t b, uint64_t maximum,
    const char *type, ly_site site) {
    (void)maximum;
    (void)type;
#if LY_SAFE
    if (b == 0) {
        ly_fail("LYR003", site, "integer division or remainder by zero");
    }
#endif
    return a / b;
}

static inline uint64_t ly_urem(uint64_t a, uint64_t b, uint64_t maximum,
    const char *type, ly_site site) {
    (void)maximum;
    (void)type;
#if LY_SAFE
    if (b == 0) {
        ly_fail("LYR003", site, "integer division or remainder by zero");
    }
#endif
    return a % b;
}

"""

func emission_runtime(var output: [u8], unsafe_mode: bool) {
    if unsafe_mode {
        append_text(output, "/* UNSAFE: numeric checks and assertion failure disabled. */\n#define LY_SAFE 0\n")
    } else {
        append_text(output, "#define LY_SAFE 1\n")
    }
    append_text(output, EMISSION_RUNTIME)
    // Select at emission time: unsafe C must omit the bounds diagnostic,
    // not merely hide it behind a disabled preprocessor branch.
    append_text(output, "static inline uint64_t ly_array_index(ly_array array, uint64_t index, bool negative, ly_site site) {\n")
    if unsafe_mode {
        append_text(output, "    (void)array;\n    (void)negative;\n    (void)site;\n")
    } else {
        append_text(output, "    if (negative || index >= array.length) {\n")
        append_text(output, "        ly_fail(\"LYR006\", site, \"array index out of bounds\");\n    }\n")
    }
    append_text(output, "    return index;\n}\n")
    output.push(10u8)
    emission_checked_helpers(output, ScalarKind.I8, unsafe_mode)
    emission_checked_helpers(output, ScalarKind.I16, unsafe_mode)
    emission_checked_helpers(output, ScalarKind.I32, unsafe_mode)
    emission_checked_helpers(output, ScalarKind.I64, unsafe_mode)
    emission_checked_helpers(output, ScalarKind.U8, unsafe_mode)
    emission_checked_helpers(output, ScalarKind.U16, unsafe_mode)
    emission_checked_helpers(output, ScalarKind.U32, unsafe_mode)
    emission_checked_helpers(output, ScalarKind.U64, unsafe_mode)
}

// One template emits exact-width helpers. The builtin result pointer fixes
// the overflow boundary even when C promotes narrow arithmetic operands.
// No manual-guard fallback remains alongside this implementation.
func emission_checked_helpers(var output: [u8], kind: ScalarKind, unsafe_mode: bool) {
    let c_type = emission_c_type(kind)
    let name = semantic_scalar_name(kind)
    var operation = 0u64
    while operation < 3u64 {
        let suffix = if operation == 0u64 {
            "add"
        } else if operation == 1u64 {
            "sub"
        } else {
            "mul"
        }
        let description = if operation == 0u64 {
            "addition"
        } else if operation == 1u64 {
            "subtraction"
        } else {
            "multiplication"
        }
        append_text(output, f"static inline {c_type} ly_{name}_{suffix}({c_type} a, {c_type} b, ly_site site) {{\n")
        if unsafe_mode {
            // Unsigned 64-bit operations avoid narrow integer promotions and
            // signed overflow. Reconstruct signed results only after masking.
            let operator = if operation == 0u64 {
                "+"
            } else if operation == 1u64 {
                "-"
            } else {
                "*"
            }
            let width = semantic_integer_width(kind)
            let mask = if width == 64u64 {
                "UINT64_MAX"
            } else {
                f"((UINT64_C(1) << {width}) - 1)"
            }
            append_text(output, f"    uint64_t bits = ((uint64_t)a {operator} (uint64_t)b) & {mask};\n")
            if semantic_signed(kind) {
                append_text(output, f"    return ({c_type})ly_signed_bits(bits, {width});\n")
            } else {
                append_text(output, f"    return ({c_type})bits;\n")
            }
            append_text(output, "}\n\n")
        } else {
            append_text(output, f"    {c_type} result;\n")
            append_text(output, f"    if (__builtin_{suffix}_overflow(a, b, &result)) {{\n")
            append_text(output, f"        ly_overflow(\"{name}\", \"{description}\", site);\n")
            append_text(output, "    }\n    return result;\n}\n\n")
        }
        operation += 1u64
    }
}
