/*
 * The boundary of the test: everything that the two sides know about each other. Both compilers read this file, so it
 * uses only fixed widths. It is an experiment, not an interface of PIF.
 */
#pragma once
#include <stddef.h>
#include <stdint.h>

#define BOUNDARY_VERSION 1u

/* Results. Every result but RESULT_OK means that the receiver has changed nothing. */
#define RESULT_OK 0
#define RESULT_VERSION 1  /* unknown version */
#define RESULT_VALUE 2    /* a value does not fit the other side, or has no meaning */
#define RESULT_RESERVED 3 /* a reserved member is not zero */
#define RESULT_TEXT 4     /* text with a zero byte, or not UTF-8 */

struct pair { int32_t first, second; };
struct floats { float x, y; };
struct triple { uint8_t part[3]; };
struct wire_time {
    int64_t seconds;     /* since 1970, can be negative */
    int32_t nanoseconds; /* 0 to 999999999 */
    uint32_t reserved;   /* 0 */
};
struct wire_status {
    uint32_t version;
    uint32_t mode;
    uint64_t size;
    struct wire_time accessed, modified;
};

/* One member for each type that may cross. */
#define NUMBERS(X) \
    X(int8_t, i8) X(uint8_t, u8) X(int16_t, i16) X(uint16_t, u16) X(int32_t, i32) X(uint32_t, u32) \
    X(int64_t, i64) X(uint64_t, u64) X(float, f32) X(double, f64) X(void *, pointer)
#define STRUCTURES(X) \
    X(struct pair, pair) X(struct floats, floats) X(struct triple, triple) X(struct wire_time, time) \
    X(struct wire_time, time2) X(struct triple, triple2)
#define MEMBER(type, name) type name;
struct values { NUMBERS(MEMBER) STRUCTURES(MEMBER) };

/* Functions that give back filled[0] to filled[5], each as its narrow type. They leave other bits in the rest of the
   register, which the calling convention allows. They are written in assembler, see registers.asm. */
struct narrow_results {
    int8_t (*i8)(const uint64_t *filled);
    uint8_t (*u8)(const uint64_t *filled);
    int16_t (*i16)(const uint64_t *filled);
    uint16_t (*u16)(const uint64_t *filled);
    int32_t (*i32)(const uint64_t *filled);
    uint32_t (*u32)(const uint64_t *filled);
};

/* Calls that exist on both sides with the same code, see both.c. A receiver stores its arguments in *out. */
struct calls {
    int32_t size_of_long;
    int32_t clang;            /* 1 if Clang has built this side, else 0 */
    uint32_t (*entered)(void); /* how often the calls below, up to nest, came to this side */
    void (*numbers)(struct values *out, int8_t, uint8_t, int16_t, uint16_t, int32_t, uint32_t, int64_t, uint64_t, float,
        double, void *);
    void (*numbers_mixed)(double, int8_t, float, uint64_t, struct values *out, void *, uint8_t, int16_t, int64_t, uint16_t,
        int32_t, uint32_t);
    void (*structures)(struct pair, struct triple, struct wire_time, struct floats, struct values *out, struct wire_time,
        struct triple);
    void (*structures_mixed)(struct values *out, struct floats, struct wire_time, struct triple, struct wire_time,
        struct triple, struct pair);
#define RETURN(type, name) type (*return_##name)(const struct values *);
    NUMBERS(RETURN) STRUCTURES(RETURN)
    uint64_t (*nest)(const struct calls *self, const struct calls *other, uint32_t depth, uint64_t value);
    void (*widen)(int64_t *wide, int8_t, uint8_t, int16_t, uint16_t, int32_t, uint32_t);
    void (*widen_results)(int64_t *wide, const struct narrow_results *from, const uint64_t *filled);
    uint64_t (*hold)(const uint64_t *numbers, const double *floats, void (*callback)(void), double *sum);
    void (*variadic)(struct values *out, int32_t count, ...); /* diagnostic only: no variadic call may cross */

    /* Calls the other side with *in. The results are in out[0] to out[4]. */
    void (*send)(const struct calls *other, const struct values *in, struct values *out);
    void (*send_variadic)(const struct calls *other, const struct values *in, struct values *out);
};

struct backend {
    uint32_t version;
    uint32_t size; /* of this structure */
    const struct calls *calls;
    int32_t (*receive_status)(const struct wire_status *status);
    int32_t (*receive_name)(const uint8_t *text, uint64_t length); /* UTF-8, without a zero byte */
};

struct application {
    uint32_t version;
    uint32_t size; /* of this structure */
    const struct calls *calls;
    int32_t (*receive_status)(const struct wire_status *status);
    int32_t (*receive_name)(const uint8_t *text, uint64_t length);

    /* For the test. A status in numbers: size, seconds and nanoseconds accessed, seconds and nanoseconds modified. */
    void (*sizes)(int32_t sizes[5]); /* long, pointer, size_t, time, file size */
    int32_t (*send_status)(const int64_t numbers[5], uint32_t mode);
    int32_t (*pass_status)(const struct wire_status *status); /* sends it as it is, without a check */
    int32_t (*send_name)(const uint8_t *text, uint64_t length);
    void (*read_status)(int64_t numbers[5], uint32_t *mode);
    void (*copy_bytes)(const void *time, int64_t numbers[2]); /* wrong on purpose: copies 16 bytes as its own time */
    uint32_t (*large_frame)(uint32_t value, uint32_t index);
    int32_t (*trace)(void (*callback)(int32_t line));
    const uint32_t *received; /* how often the backend has sent something */
    const uint8_t *name;
    uint64_t (*name_length)(void);
    const void *state; /* only to see that it does not change */
    uint64_t state_size;
};

typedef int32_t application_open_function(uint32_t version, const struct backend *backend, struct application *out);
application_open_function application_open;

_Static_assert(sizeof(struct wire_time) == 16 && offsetof(struct wire_time, nanoseconds) == 8
    && offsetof(struct wire_time, reserved) == 12, "struct wire_time");
_Static_assert(sizeof(struct wire_status) == 48 && offsetof(struct wire_status, size) == 8
    && offsetof(struct wire_status, accessed) == 16 && offsetof(struct wire_status, modified) == 32, "struct wire_status");
_Static_assert(sizeof(struct pair) == 8 && sizeof(struct floats) == 8 && sizeof(struct triple) == 3, "small structures");
