/*
 * The calls that exist on both sides. Each compiler builds this file once, as application_calls or backend_calls, so
 * each call goes in both directions.
 */
#include "boundary.h"
#include <stdarg.h>

static uint32_t entries;

static uint32_t entered(void)
{
    return entries;
}

static void numbers(struct values *out, int8_t i8, uint8_t u8, int16_t i16, uint16_t u16, int32_t i32, uint32_t u32,
    int64_t i64, uint64_t u64, float f32, double f64, void *pointer)
{
#define STORE(type, name) out->name = name;
    entries++;
    NUMBERS(STORE)
}

static void numbers_mixed(double f64, int8_t i8, float f32, uint64_t u64, struct values *out, void *pointer, uint8_t u8,
    int16_t i16, int64_t i64, uint16_t u16, int32_t i32, uint32_t u32)
{
    entries++;
    NUMBERS(STORE)
}

static void structures(struct pair pair, struct triple triple, struct wire_time time, struct floats floats, struct values *out,
    struct wire_time time2, struct triple triple2)
{
    entries++;
    STRUCTURES(STORE)
}

static void structures_mixed(struct values *out, struct floats floats, struct wire_time time, struct triple triple,
    struct wire_time time2, struct triple triple2, struct pair pair)
{
    entries++;
    STRUCTURES(STORE)
}

#define DEFINE_RETURN(type, name) static type return_##name(const struct values *in) { entries++; return in->name; }
NUMBERS(DEFINE_RETURN)
STRUCTURES(DEFINE_RETURN)

/* The upper bits of a narrow argument mean nothing in this calling convention, so a receiver has to widen by itself. */
static void widen(int64_t *wide, int8_t i8, uint8_t u8, int16_t i16, uint16_t u16, int32_t i32, uint32_t u32)
{
    wide[0] = i8;
    wide[1] = u8;
    wide[2] = i16;
    wide[3] = u16;
    wide[4] = i32;
    wide[5] = u32;
}

/* The same is true for the caller of a function with a narrow result. */
static void widen_results(int64_t *wide, const struct narrow_results *from, const uint64_t *filled)
{
    wide[0] = from->i8(filled);
    wide[1] = from->u8(filled);
    wide[2] = from->i16(filled);
    wide[3] = from->u16(filled);
    wide[4] = from->i32(filled);
    wide[5] = from->u32(filled);
}

static uint64_t nest(const struct calls *self, const struct calls *other, uint32_t depth, uint64_t value)
{
    entries++;
    return depth ? other->nest(other, self, depth - 1, value * 3 + depth) + depth : value;
}

/* Keeps more values over the call than there are registers that a callee must keep. The last member of each array is read
   after the call, which could have changed it. So a compiler cannot combine the values before the call. */
static uint64_t hold(const uint64_t *n, const double *f, void (*callback)(void), double *sum)
{
    uint64_t a = n[0], b = n[1], c = n[2], d = n[3], e = n[4], g = n[5], h = n[6], i = n[7], j = n[8], k = n[9];
    double p = f[0], q = f[1], r = f[2], s = f[3], t = f[4], u = f[5], v = f[6], w = f[7], x = f[8], y = f[9], z = f[10];

    uint64_t m;
    double o;

    callback();
    m = n[10];
    o = f[11];
    *sum = (((((((((p * o + q) * o + r) * o + s) * o + t) * o + u) * o + v) * o + w) * o + x) * o + y) * o + z;
    return ((((((((a * m ^ b) * m ^ c) * m ^ d) * m ^ e) * m ^ g) * m ^ h) * m ^ i) * m ^ j) * m ^ k;
}

static void variadic(struct values *out, int32_t count, ...)
{
    va_list list;

    va_start(list, count);
    out->i32 = va_arg(list, int32_t);
    out->f64 = va_arg(list, double);
    out->i64 = va_arg(list, int64_t);
    out->f32 = (float)va_arg(list, double);
    out->pointer = va_arg(list, void *);
    out->u64 = va_arg(list, uint64_t);
    out->u32 = va_arg(list, uint32_t);
    va_end(list);
}

static void send_variadic(const struct calls *other, const struct values *in, struct values *out)
{
    other->variadic(out, 7, in->i32, in->f64, in->i64, (double)in->f32, in->pointer, in->u64, in->u32);
}

static void send(const struct calls *other, const struct values *in, struct values *out)
{
    other->numbers(&out[0], in->i8, in->u8, in->i16, in->u16, in->i32, in->u32, in->i64, in->u64, in->f32, in->f64, in->pointer);
    other->numbers_mixed(in->f64, in->i8, in->f32, in->u64, &out[1], in->pointer, in->u8, in->i16, in->i64, in->u16, in->i32, in->u32);
    other->structures(in->pair, in->triple, in->time, in->floats, &out[2], in->time2, in->triple2);
    other->structures_mixed(&out[3], in->floats, in->time, in->triple, in->time2, in->triple2, in->pair);
#define RECEIVE(type, name) out[4].name = other->return_##name(in);
    NUMBERS(RECEIVE)
    STRUCTURES(RECEIVE)
}

#define ENTRY(type, name) .return_##name = return_##name,
const struct calls CALLS = {
    .size_of_long = sizeof(long),
#ifdef __clang__
    .clang = 1,
#endif
    .entered = entered,
    .numbers = numbers, .numbers_mixed = numbers_mixed, .structures = structures, .structures_mixed = structures_mixed,
    NUMBERS(ENTRY) STRUCTURES(ENTRY)
    .widen = widen, .widen_results = widen_results, .nest = nest, .hold = hold, .variadic = variadic, .send = send,
    .send_variadic = send_variadic
};
