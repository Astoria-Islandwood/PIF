/*
 * The backend side and the test. MSVC builds it with the types of Windows, where long has 4 bytes.
 * Use: boundarytest [-variadic] [path of application.dll]. Without a path, it uses the application that is linked into it.
 */
#include "boundary.h"
#include <windows.h>
#include <bcrypt.h>
#include <dbghelp.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <wchar.h>

extern const struct calls backend_calls;
uint32_t check_registers(uint64_t (*hold)(const uint64_t *, const double *, void (*)(void), double *), const uint64_t *numbers,
    const double *floats, void (*callback)(void), double *sum, uint64_t *result);
void destroy(void);
extern uint32_t destroyed;
void call_widen(void (*widen)(int64_t *, int8_t, uint8_t, int16_t, uint16_t, int32_t, uint32_t), int64_t *wide, const uint64_t *filled);
int8_t result_i8(const uint64_t *filled);
uint8_t result_u8(const uint64_t *filled);
int16_t result_i16(const uint64_t *filled);
uint16_t result_u16(const uint64_t *filled);
int32_t result_i32(const uint64_t *filled);
uint32_t result_u32(const uint64_t *filled);

static struct application application;
static int wrong;

static const char *right(int condition)
{
    wrong += !condition;
    return condition ? "right" : "WRONG";
}

static void stop(const char *what)
{
    printf("%s failed: error %lu\n", what, GetLastError());
    exit(1);
}

/* ---- The backend: a status with the types of Windows ---- */

struct backend_status {
    __int64 size;
    struct _timespec64 accessed, modified;
    unsigned long mode;
};
static struct backend_state {
    struct backend_status status;
    struct { __int32 accessed, modified; } old; /* seconds in 32 bits, as SUA had them */
    wchar_t name[64];
    int name_length;
} state;
static uint32_t received; /* how often something came */

static int time_to_wire(const struct _timespec64 *from, struct wire_time *to)
{
    if (from->tv_nsec < 0 || from->tv_nsec > 999999999)
        return RESULT_VALUE;
    to->seconds = from->tv_sec;
    to->nanoseconds = from->tv_nsec;
    to->reserved = 0;
    return RESULT_OK;
}

static int time_from_wire(const struct wire_time *from, struct _timespec64 *to)
{
    if (from->reserved)
        return RESULT_RESERVED;
    if (from->nanoseconds < 0 || from->nanoseconds > 999999999)
        return RESULT_VALUE;
    to->tv_sec = from->seconds;
    to->tv_nsec = from->nanoseconds;
    return RESULT_OK;
}

static int32_t receive_status(const struct wire_status *wire)
{
    struct backend_status status;
    int result;

    received++;
    memset(&status, 0xA5, sizeof status);
    if (wire->version != BOUNDARY_VERSION)
        return RESULT_VERSION;
    if (wire->size > INT64_MAX)
        return RESULT_VALUE;
    status.size = (__int64)wire->size;
    status.mode = wire->mode;
    if ((result = time_from_wire(&wire->accessed, &status.accessed)) || (result = time_from_wire(&wire->modified, &status.modified)))
        return result;
    state.status = status;
    return RESULT_OK;
}

/* Keeps both times in 32 bits. The first can fit while the second does not. */
static int32_t receive_old_times(const struct wire_status *wire)
{
    received++;
    if (wire->accessed.seconds != (__int32)wire->accessed.seconds || wire->modified.seconds != (__int32)wire->modified.seconds)
        return RESULT_VALUE;
    state.old.accessed = (__int32)wire->accessed.seconds;
    state.old.modified = (__int32)wire->modified.seconds;
    return RESULT_OK;
}

static int32_t receive_name(const uint8_t *text, uint64_t length)
{
    wchar_t name[64];
    int count;

    received++;
    if (length > sizeof name)
        return RESULT_VALUE;
    if (memchr(text, 0, length))
        return RESULT_TEXT;
    count = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, (const char *)text, (int)length, name, ARRAYSIZE(name));
    if (!count && length)
        return GetLastError() == ERROR_INSUFFICIENT_BUFFER ? RESULT_VALUE : RESULT_TEXT;
    memcpy(state.name, name, count * sizeof *name);
    state.name_length = count;
    return RESULT_OK;
}

static int32_t send_status(const struct backend_status *status)
{
    struct wire_status wire = { .version = BOUNDARY_VERSION, .mode = status->mode, .size = (uint64_t)status->size };
    int result;

    if (status->size < 0)
        return RESULT_VALUE;
    if ((result = time_to_wire(&status->accessed, &wire.accessed)) || (result = time_to_wire(&status->modified, &wire.modified)))
        return result;
    return application.receive_status(&wire);
}

static int32_t send_name(const wchar_t *name, int count)
{
    char text[256];
    int length;

    memset(text, '~', sizeof text); /* after the name, see good_names */
    length = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, name, count, text, sizeof text, NULL, NULL);

    if (!length && count)
        stop("WideCharToMultiByte");
    return application.receive_name((const uint8_t *)text, length);
}

static const struct backend backend = {
    .version = BOUNDARY_VERSION, .size = sizeof backend, .calls = &backend_calls,
    .receive_status = receive_status, .receive_name = receive_name
};

/* ---- 1. Fixed calls ---- */

#define SETS 1000
enum { NUMBERS_IN_ORDER, NUMBERS_MIXED, STRUCTURES_IN_ORDER, STRUCTURES_MIXED, RESULTS, ARRIVALS, KINDS };
static const char *const kinds[KINDS] = { "numbers", "numbers in another order", "structures", "structures in another order",
    "results", "number of calls that arrive" };

#define ONE(type, name) + 1
static void compare(const struct calls *from, const struct calls *to, const struct values *in, int bad[KINDS])
{
    /* Each member of struct values comes back from a function of its own, and four more calls take arguments. */
    enum { CALLS_PER_SET = 4 + 0 NUMBERS(ONE) STRUCTURES(ONE) };
    const uint32_t from_entries = from->entered(), to_entries = to->entered();
    struct values out[5];

    memset(out, 0xA5, sizeof out);
    from->send(to, in, out);
#define DIFFERS(type, name) | !!memcmp(&in->name, &out[i].name, sizeof in->name)
    bad[ARRIVALS] += from->entered() != from_entries || to->entered() != to_entries + CALLS_PER_SET;
    for (int i = 0; i < 5; i++) {
        if (i != STRUCTURES_IN_ORDER && i != STRUCTURES_MIXED)
            bad[i] += 0 NUMBERS(DIFFERS);
        if (i != NUMBERS_IN_ORDER && i != NUMBERS_MIXED)
            bad[i] += 0 STRUCTURES(DIFFERS);
    }
}

/* Both sides get narrow values with other bits above them, as arguments and as results. */
static int widens(const struct calls *side, const struct values *in)
{
    static const struct narrow_results results = { result_i8, result_u8, result_i16, result_u16, result_i32, result_u32 };
    const int64_t expected[6] = { in->i8, in->u8, in->i16, in->u16, in->i32, in->u32 };
    const uint64_t other = in->u64;
    const uint64_t filled[6] = { (other & ~0xFFull) | (uint8_t)in->i8, (other & ~0xFFull) | in->u8,
        (other & ~0xFFFFull) | (uint16_t)in->i16, (other & ~0xFFFFull) | in->u16,
        (other & ~0xFFFFFFFFull) | (uint32_t)in->i32, (other & ~0xFFFFFFFFull) | in->u32 };
    int64_t arguments[6], from_results[6];

    memset(arguments, 0xA5, sizeof arguments);
    memset(from_results, 0xA5, sizeof from_results);
    call_widen(side->widen, arguments, filled);
    side->widen_results(from_results, &results, filled);
    return !memcmp(arguments, expected, sizeof expected) && !memcmp(from_results, expected, sizeof expected);
}

static void random_bytes(void *to, ULONG size)
{
    if (BCryptGenRandom(NULL, to, size, BCRYPT_USE_SYSTEM_PREFERRED_RNG))
        stop("BCryptGenRandom");
}

static void fixed_calls(void)
{
    static const struct values lowest = { .i8 = INT8_MIN, .i16 = INT16_MIN, .i32 = INT32_MIN, .i64 = INT64_MIN, .f32 = -0.0f,
        .f64 = -1e300, .pair = { INT32_MIN, -1 }, .floats = { -1.5f, 1e-40f }, .time = { -1, 1, 0 }, .time2 = { 1, -1, 2 }, .triple2 = { { 1, 2, 3 } } };
    static const struct values highest = { INT8_MAX, UINT8_MAX, INT16_MAX, UINT16_MAX, INT32_MAX, UINT32_MAX, INT64_MAX,
        UINT64_MAX, 3e38f, 1e300, (void *)UINTPTR_MAX, { -1, INT32_MAX }, { 3e38f, -3e38f }, { { 255, 254, 253 } },
        { INT64_MAX, INT32_MAX, UINT32_MAX }, { INT64_MIN, INT32_MIN, 0 }, { { 0, 1, 2 } } };
    int to_application[KINDS] = { 0 }, to_backend[KINDS] = { 0 };
    int application_widens = 1, backend_widens = 1;

    for (int i = 0; i < SETS; i++) {
        struct values values;

        random_bytes(&values, sizeof values);
        /* Without this bit, a random number is never an infinity or a NaN. */
        ((unsigned char *)&values.f32)[3] &= ~0x40;
        ((unsigned char *)&values.floats.x)[3] &= ~0x40;
        ((unsigned char *)&values.floats.y)[3] &= ~0x40;
        ((unsigned char *)&values.f64)[7] &= ~0x40;
        if (i == 0)
            values = lowest;
        if (i == 1)
            values = highest;
        compare(&backend_calls, application.calls, &values, to_application);
        compare(application.calls, &backend_calls, &values, to_backend);
        application_widens &= widens(application.calls, &values);
        backend_widens &= widens(&backend_calls, &values);
    }
    for (int i = 0; i < KINDS; i++)
        printf("%s: to the application %s, to the backend %s\n", kinds[i], right(!to_application[i]), right(!to_backend[i]));
    printf("narrow values under other upper bits: widened by the application %s, by the backend %s\n", right(application_widens),
        right(backend_widens));
}

static void nested_calls(void)
{
    uint64_t value, expected, result, sum = 0;
    uint32_t to_application = application.calls->entered(), to_backend = backend_calls.entered();

    random_bytes(&value, sizeof value);
    expected = value;
    for (uint32_t depth = 30; depth; depth--) {
        expected = expected * 3 + depth;
        sum += depth;
    }
    result = application.calls->nest(application.calls, &backend_calls, 30, value);
    to_application = application.calls->entered() - to_application;
    to_backend = backend_calls.entered() - to_backend;
    printf("calls that go back and forth: %u in the application, %u in the backend, %s\n", to_application, to_backend,
        right(result == expected + sum));
}

static void registers(void)
{
    const char *const names[] = { "application", "backend" };
    const struct calls *const sides[] = { application.calls, &backend_calls };
    uint64_t numbers[11], expected = 0, result;
    double floats[12], expected_sum = 0, sum;

    random_bytes(numbers, sizeof numbers);
    numbers[10] = 3;
    floats[11] = 2;
    for (int i = 0; i < 10; i++)
        expected = expected * 3 ^ numbers[i];
    for (int i = 0; i < 11; i++) {
        floats[i] = (double)(numbers[i % 10] & 0xFFFF) + i;
        expected_sum = expected_sum * 2 + floats[i];
    }
    for (int i = 0; i < 2; i++) {
        uint32_t lost, before = destroyed;

        /* Each side has to write both results by itself. */
        result = ~expected;
        sum = expected_sum + 1;
        lost = check_registers(sides[i]->hold, numbers, floats, destroy, &sum, &result);
        printf("registers that a callee keeps: 0x%X lost by the %s. Its values after a call that destroys the others: %s\n",
            lost, names[i], right(!lost && destroyed == before + 1 && result == expected && sum == expected_sum));
    }
}

static DWORD WINAPI on_new_stack(void *result)
{
    *(uint32_t *)result = application.large_frame(41, 0);
    return 0;
}

static void large_frame(void)
{
    uint32_t result = 0;
    HANDLE thread = CreateThread(NULL, 1 << 20, on_new_stack, &result, STACK_SIZE_PARAM_IS_A_RESERVATION, NULL);

    if (!thread || WaitForSingleObject(thread, 10000))
        stop("thread with a large frame");
    CloseHandle(thread);
    printf("a frame of 200000 bytes on a new stack: %s\n", right(result == 42));
}

/* ---- 2. What a debugger can see ---- */

static void *frames[16];
static int frame_count;
static int32_t traced_line;

static __declspec(noinline) void on_trace(int32_t line)
{
    frame_count = CaptureStackBackTrace(0, ARRAYSIZE(frames), frames, NULL);
    traced_line = line;
}

static __declspec(noinline) void call_trace(void)
{
    if (application.trace(on_trace) != traced_line)
        stop("application.trace");
}

static void debug_information(void)
{
    static const char *const names[] = { "on_trace", "application_trace", "call_trace" };
    static const char *const files[] = { "boundarytest.c", "application.c", "boundarytest.c" };
    union { SYMBOL_INFO info; char room[sizeof(SYMBOL_INFO) + 256]; } symbol = { .info = { .SizeOfStruct = sizeof(SYMBOL_INFO),
        .MaxNameLen = 256 } };
    HANDLE process = GetCurrentProcess();
    HMODULE module;
    DWORD count = 0;

    SymSetOptions(SYMOPT_LOAD_LINES | SYMOPT_FAIL_CRITICAL_ERRORS);
    if (!SymInitialize(process, NULL, TRUE))
        stop("SymInitialize");
    call_trace();
    for (int i = 0; i < 3; i++) {
        IMAGEHLP_LINE64 line = { .SizeOfStruct = sizeof line };
        DWORD64 address = (DWORD64)frames[i] - 1; /* inside the call */
        DWORD column = 0;
        const char *file;

        if (i >= frame_count || !SymFromAddr(process, address, NULL, &symbol.info)
            || !SymGetLineFromAddr64(process, address, &column, &line)) {
            printf("frame %d: %s, no name and line\n", i, right(0));
            continue;
        }
        file = strrchr(line.FileName, '\\');
        printf("frame %d: %s in %s: %s\n", i, symbol.info.Name, file ? file + 1 : line.FileName,
            right(!strcmp(symbol.info.Name, names[i]) && file && !strcmp(file + 1, files[i])
                && (i != 1 || line.LineNumber == (DWORD)traced_line)));
    }

    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
            (const wchar_t *)application.calls, &module))
        stop("GetModuleHandleEx");
    if (SymGetTypeFromName(process, (DWORD64)module, "application_time", &symbol.info))
        SymGetTypeInfo(process, (DWORD64)module, symbol.info.TypeIndex, TI_GET_CHILDRENCOUNT, &count);
    else
        symbol.info.Size = 0;
    printf("struct application_time: %lu bytes", symbol.info.Size);
    if (count && count < 10) {
        struct { TI_FINDCHILDREN_PARAMS head; ULONG room[10]; } children = { .head = { .Count = count } };

        SymGetTypeInfo(process, (DWORD64)module, symbol.info.TypeIndex, TI_FINDCHILDREN, &children);
        for (DWORD i = 0; i < count; i++) {
            ULONG child = children.head.ChildId[i], type = 0;
            DWORD offset = 0;
            ULONG64 size = 0;
            WCHAR *name = NULL;

            SymGetTypeInfo(process, (DWORD64)module, child, TI_GET_SYMNAME, &name);
            SymGetTypeInfo(process, (DWORD64)module, child, TI_GET_OFFSET, &offset);
            SymGetTypeInfo(process, (DWORD64)module, child, TI_GET_TYPEID, &type);
            SymGetTypeInfo(process, (DWORD64)module, type, TI_GET_LENGTH, &size);
            printf(", %ls %llu at %lu", name ? name : L"?", size, offset);
            LocalFree(name);
        }
    }
    printf("\n");
}

/* ---- 3. Times and sizes ---- */

/* A status in numbers, as in struct application. */
struct numbers {
    int64_t n[5];
    uint32_t mode;
};

static struct numbers of_backend(void)
{
    const struct backend_status *s = &state.status;

    return (struct numbers) { { s->size, s->accessed.tv_sec, s->accessed.tv_nsec, s->modified.tv_sec, s->modified.tv_nsec }, s->mode };
}

static struct numbers of_application(void)
{
    struct numbers numbers;

    memset(&numbers, 0xA5, sizeof numbers);
    application.read_status(numbers.n, &numbers.mode);
    return numbers;
}

static int equal(struct numbers a, struct numbers b)
{
    return !memcmp(a.n, b.n, sizeof a.n) && a.mode == b.mode;
}

static int32_t send_from_application(const struct numbers *from)
{
    return application.send_status(from->n, from->mode);
}

static int32_t send_from_backend(const struct numbers *from)
{
    const int64_t *n = from->n;
    struct backend_status status;

    memset(&status, 0xA5, sizeof status);
    status.size = n[0];
    status.accessed.tv_sec = n[1];
    status.accessed.tv_nsec = (long)n[2];
    status.modified.tv_sec = n[3];
    status.modified.tv_nsec = (long)n[4];
    status.mode = from->mode;
    return send_status(&status);
}

/* Every bit of every member arrives as 0 and as 1, in both directions. */
static void random_statuses(void)
{
    int to_backend = 1, to_application = 1;

    for (int i = 0; i < SETS; i++) {
        struct numbers sent[2];

        random_bytes(sent, sizeof sent);
        for (int j = 0; j < 2; j++) {
            sent[j].n[0] &= INT64_MAX;
            sent[j].n[2] = (int64_t)((uint64_t)sent[j].n[2] % 1000000000);
            sent[j].n[4] = (int64_t)((uint64_t)sent[j].n[4] % 1000000000);
        }
        to_backend &= send_from_application(&sent[0]) == RESULT_OK && equal(sent[0], of_backend());
        to_application &= send_from_backend(&sent[1]) == RESULT_OK && equal(sent[1], of_application());
    }
    printf("%d statuses of random values: to the backend %s, to the application %s\n", SETS, right(to_backend), right(to_application));
}

static void times_and_sizes(void)
{
    static const int64_t cases[][5] = {
        { 4294967297, -1, 1, 2147483648, 999999999 },
        { 6000000000, 2147483648, 999999999, -1, 1 },
        { 0, 0, 0, 1, 0 },
        { INT64_MAX, INT64_MIN, 0, INT64_MAX, 999999999 },
    };
    struct _timespec64 time;
    int64_t numbers[2] = { 0 };

    random_statuses();
    for (int i = 0; i < ARRAYSIZE(cases); i++) {
        struct numbers sent = { .mode = i % 2 ? 0xAAAAAAAAu : 0x55555555u };
        int to_backend, to_application;

        memcpy(sent.n, cases[i], sizeof sent.n);
        to_backend = send_from_application(&sent) == RESULT_OK && equal(sent, of_backend());
        sent.mode = ~sent.mode;
        to_application = send_from_backend(&sent) == RESULT_OK && equal(sent, of_application());
        printf("%lld bytes, %lld s %lld ns, %lld s %lld ns: to the backend %s, to the application %s\n", sent.n[0], sent.n[1],
            sent.n[2], sent.n[3], sent.n[4], right(to_backend), right(to_application));
    }

    memset(&time, 0xA5, sizeof time);
    time.tv_sec = -1;
    time.tv_nsec = 1;
    application.copy_bytes(&time, numbers);
    printf("the 16 bytes of the time -1 s 1 ns copied without conversion: %lld s 0x%llX ns\n", numbers[0], numbers[1]);
}

/* ---- 4. Refusals ---- */

static unsigned char application_before[256], backend_before[sizeof state];
static uint32_t received_before;

static void remember(void)
{
    if (application.state_size > sizeof application_before)
        stop("state of the application");
    memcpy(application_before, application.state, application.state_size);
    memcpy(backend_before, &state, sizeof state);
    received_before = received + *application.received;
}

static int nothing_changed(void)
{
    return !memcmp(application_before, application.state, application.state_size) && !memcmp(backend_before, &state, sizeof state);
}

static void refused(const char *what, int32_t result)
{
    static const char *const reasons[] = { "NOT REFUSED", "unknown version", "value", "reserved member", "text" };

    printf("  %s: %s, %s, %s\n", what, result >= 0 && result < ARRAYSIZE(reasons) ? reasons[result] : "?",
        received + *application.received == received_before ? "stopped by the sender" : "refused by the receiver",
        nothing_changed() ? "nothing changed" : "CHANGED");
    remember();
}

static void already_there(void)
{
    puts("stopped: a value that has to be refused is already there, so a change of it could not be seen");
    exit(1);
}

/* A change is only seen if the refused data differ from what the receiver already has, in every member. */
static void must_differ(struct numbers refused, struct numbers present)
{
    for (int i = 0; i < 5; i++)
        if (refused.n[i] == present.n[i])
            already_there();
    if (refused.mode == present.mode)
        already_there();
}

/* Data that a receiver has to refuse. They are sent as they are, past the checks of the sender. */
#define WIRE(version, size, first_ns, first_reserved, second_ns, second_reserved) \
    { version, 11, size, { 13, first_ns, first_reserved }, { 15, second_ns, second_reserved } }
static const struct { const char *what; struct wire_status wire; } bad_wires[] = {
    { "version 0", WIRE(0, 12, 14, 0, 16, 0) },
    { "version 2", WIRE(2, 12, 14, 0, 16, 0) },
    { "size 9223372036854775808", WIRE(1, 9223372036854775808u, 14, 0, 16, 0) },
    { "size 18446744073709551615", WIRE(1, UINT64_MAX, 14, 0, 16, 0) },
    { "-1 ns in the first time", WIRE(1, 12, -1, 0, 16, 0) },
    { "-1 ns in the second time", WIRE(1, 12, 14, 0, -1, 0) },
    { "1000000000 ns in the first time", WIRE(1, 12, 1000000000, 0, 16, 0) },
    { "1000000000 ns in the second time", WIRE(1, 12, 14, 0, 1000000000, 0) },
    { "a reserved member of the first time", WIRE(1, 12, 14, 1, 16, 0) },
    { "a reserved member of the second time", WIRE(1, 12, 14, 0, 16, 0x80000000u) },
};
static const struct wire_status good_wire = WIRE(1, 12, 14, 0, 16, 0);

/* One wrong bit in a number with one right value, or a bit that makes the nanoseconds too large or negative. */
static int refuses_each_bit(int32_t (*send)(const struct wire_status *))
{
    static const struct { size_t member; int first_bit; int32_t result; } parts[] = {
        { offsetof(struct wire_status, version), 0, RESULT_VERSION },
        { offsetof(struct wire_status, accessed.reserved), 0, RESULT_RESERVED },
        { offsetof(struct wire_status, modified.reserved), 0, RESULT_RESERVED },
        { offsetof(struct wire_status, accessed.nanoseconds), 30, RESULT_VALUE },
        { offsetof(struct wire_status, modified.nanoseconds), 30, RESULT_VALUE },
    };
    int all = 1;

    for (int i = 0; i < ARRAYSIZE(parts); i++)
        for (int bit = parts[i].first_bit; bit < 32; bit++) {
            struct wire_status wire = good_wire;

            *(uint32_t *)((char *)&wire + parts[i].member) ^= 1u << bit;
            all &= send(&wire) == parts[i].result && nothing_changed();
        }
    remember();
    return all;
}

static void refused_by_receiver(int32_t (*send)(const struct wire_status *), struct numbers (*receiver)(void))
{
    static const struct numbers good = { { 12, 13, 14, 15, 16 }, 11 };

    for (int i = 0; i < ARRAYSIZE(bad_wires); i++) {
        const struct wire_status *w = &bad_wires[i].wire;
        const struct numbers numbers = { { (int64_t)w->size, w->accessed.seconds, w->accessed.nanoseconds, w->modified.seconds,
            w->modified.nanoseconds }, w->mode };

        must_differ(numbers, receiver());
        refused(bad_wires[i].what, send(w));
    }
    must_differ(good, receiver());
    printf("  each wrong bit in a version, a reserved member or the nanoseconds: %s\n", right(refuses_each_bit(send)));
    printf("  the same without an error: %s\n", right(send(&good_wire) == RESULT_OK && equal(good, receiver())));
    remember();
}

/* Data that a sender has to stop, because they have no meaning or do not fit. */
static const struct { const char *what; int index; int64_t value; int only_application; } bad_numbers[] = {
    { "size -1", 0, -1, 0 },
    { "size -9223372036854775808", 0, INT64_MIN, 0 },
    { "-1 ns in the first time", 2, -1, 0 },
    { "-1 ns in the second time", 4, -1, 0 },
    { "1000000000 ns in the first time", 2, 1000000000, 0 },
    { "1000000000 ns in the second time", 4, 1000000000, 0 },
    /* These two do not fit the long of the backend. Cut to 32 bits, both would be 1 ns. */
    { "4294967297 ns in the first time", 2, 4294967297, 1 },
    { "4294967297 ns in the second time", 4, 4294967297, 1 },
};

static void stopped_by_sender(int32_t (*send)(const struct numbers *), struct numbers (*receiver)(void), int base)
{
    const struct numbers good = { { base, base + 1, base + 2, base + 3, base + 4 }, base + 5 };

    for (int i = 0; i < ARRAYSIZE(bad_numbers); i++) {
        struct numbers bad = good;

        if (bad_numbers[i].only_application && send != send_from_application)
            continue;
        bad.n[bad_numbers[i].index] = bad_numbers[i].value;
        must_differ(bad, receiver());
        refused(bad_numbers[i].what, send(&bad));
    }
    printf("  the same without an error: %s\n", right(send(&good) == RESULT_OK && equal(good, receiver())));
    remember();
}

/* ---- Names ---- */

static const wchar_t *const backend_names[] = { L"0123456789012345678901234567890123456789012345678901234567890123",
    L"Gr\u00FC\u00DFe \u65E5\u672C \U0001F600", L"" };
static const char *const application_names[] = { "0123456789012345678901234567890123456789012345678901234567890123",
    "Gr\xC3\xBC\xC3\x9F" "e \xE6\x97\xA5\xE6\x9C\xAC \xF0\x9F\x98\x80", "" };
static const char *const name_titles[] = { "of 64 bytes", "with letters beyond ASCII", "of 0 bytes" };

/* Compares the name, its length and the rest of the room, which has to stay as it was. Each name is followed by "~", which
   is in none of them. */
static int name_to_backend(const char *name, size_t bytes, const wchar_t *same, size_t units)
{
    const struct backend_state *before = (const struct backend_state *)backend_before;
    uint8_t text[80];

    remember();
    memset(text, '~', sizeof text);
    memcpy(text, name, bytes);
    return application.send_name(text, bytes) == RESULT_OK && state.name_length == (int)units
        && !memcmp(state.name, same, units * sizeof *same)
        && !memcmp(state.name + units, before->name + units, sizeof state.name - units * sizeof *same);
}

static int name_to_application(const char *same, size_t bytes, const wchar_t *name, size_t units)
{
    const uint8_t *before = application_before + (application.name - (const uint8_t *)application.state);

    remember();
    return send_name(name, (int)units) == RESULT_OK && application.name_length() == bytes
        && !memcmp(application.name, same, bytes) && !memcmp(application.name + bytes, before + bytes, 64 - bytes);
}

/* The first name fills the whole room, so that anything written after a shorter name changes what is there. */
static void good_names(void)
{
    int to_backend, to_application;

    for (int i = 0; i < ARRAYSIZE(name_titles); i++) {
        const size_t units = wcslen(backend_names[i]), bytes = strlen(application_names[i]);

        to_backend = name_to_backend(application_names[i], bytes, backend_names[i], units);
        to_application = name_to_application(application_names[i], bytes, backend_names[i], units);
        printf("a name %s: to the backend %s, to the application %s\n", name_titles[i], right(to_backend), right(to_application));
    }
    to_backend = to_application = 1;
    for (size_t length = 64; length; length--) {
        char name[64];
        wchar_t wide[64];

        for (size_t i = 0; i < length; i++)
            wide[i] = name[i] = (char)('A' + (i + length) % 26);
        to_backend &= name_to_backend(name, length, wide, length);
        to_application &= name_to_application(name, length, wide, length);
    }
    printf("names of each length from 64 to 1 bytes: to the backend %s, to the application %s\n", right(to_backend), right(to_application));
}

/* Each of these names differs from the name before in its first byte and its length. */
static void bad_names(int32_t (*send)(const uint8_t *, uint64_t), int checks_utf8)
{
    static const uint8_t many[66] = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    int all = 1;

    refused("a name with a zero byte", send((const uint8_t *)"ab\0cd", 5));
    refused("a name that ends with a zero byte", send((const uint8_t *)"ab", 3));
    refused("a name that starts with a zero byte", send((const uint8_t *)"\0ab", 3));
    if (checks_utf8)
        refused("a name that is not UTF-8", send((const uint8_t *)"ab\xFF", 3));
    refused("a name of 65 bytes", send(many, 65));
    refused("a name of 4294967298 bytes", send(many, 4294967298));
    for (int bit = 7; bit < 64; bit++)
        all &= send(many, 2 + (1ull << bit)) == RESULT_VALUE && nothing_changed();
    printf("  names of 2 bytes with one more bit in the length: %s\n", right(all));
    remember();
}

/* Sends two times to receive_old_times. */
static int32_t send_old(int64_t first, int64_t second)
{
    const struct numbers numbers = { { 41, first, 43, second, 45 }, 46 };

    if (first == state.old.accessed || second == state.old.modified)
        already_there();
    return send_from_application(&numbers);
}

/* In a small time, these bits are all 0 if it is positive and all 1 if it is negative. So each wrong one makes it too large. */
static int old_refuses_each_bit(void)
{
    static const int64_t good[][2] = { { 52, 53 }, { -52, -53 } };
    int all = 1;

    for (int i = 0; i < 4; i++)
        for (int bit = 31; all && bit < 64; bit++) {
            int64_t times[2] = { good[i / 2][0], good[i / 2][1] };

            times[i % 2] = (int64_t)((uint64_t)times[i % 2] ^ 1ull << bit);
            all = send_old(times[0], times[1]) == RESULT_VALUE && nothing_changed();
        }
    return all;
}

/* Before the call, every bit of both times is wrong. */
static int old_arrives(int32_t first, int32_t second)
{
    state.old.accessed = ~first;
    state.old.modified = ~second;
    return send_old(first, second) == RESULT_OK && state.old.accessed == first && state.old.modified == second;
}

static int32_t try_open(application_open_function *open, uint32_t version, const struct backend *from)
{
    struct application table, untouched;
    int32_t result;

    memset(&table, 0xA5, sizeof table);
    untouched = table;
    result = open(version, from, &table);
    return memcmp(&table, &untouched, sizeof table) ? -1 : result;
}

static int open_refuses_each_bit(application_open_function *open)
{
    int all = 1;

    for (int i = 0; i < 3; i++)
        for (int bit = 0; bit < 32; bit++) {
            struct backend other = backend;
            uint32_t version = BOUNDARY_VERSION;

            *(i == 0 ? &version : i == 1 ? &other.version : &other.size) ^= 1u << bit;
            all &= try_open(open, version, &other) == RESULT_VERSION && nothing_changed();
        }
    remember();
    return all;
}

static void refusals(application_open_function *open)
{
    static const wchar_t zero[] = L"ab\0cd";
    struct application table;
    struct backend other = backend;
    int all = 1;

    good_names();
    remember();

    puts("the application is opened with");
    /* Another address, so that a change of the backend is seen too. */
    refused("version 0", try_open(open, 0, &other));
    refused("version 2", try_open(open, 2, &other));
    other.version = 2;
    refused("a backend of version 2", try_open(open, 1, &other));
    other.version = 1;
    other.size -= 8;
    refused("a backend with a smaller table", try_open(open, 1, &other));
    printf("  each wrong bit in a version or in the size of the table: %s\n", right(open_refuses_each_bit(open)));

    puts("from the application to the backend, passed as they are:");
    refused_by_receiver(application.pass_status, of_backend);
    bad_names(application.send_name, 1);
    puts("from the backend to the application, passed as they are:");
    refused_by_receiver(application.receive_status, of_application);
    bad_names(application.receive_name, 0);
    refused("a name of the backend with a zero character", send_name(zero, 5));
    puts("from the application to the backend, as numbers of the application:");
    stopped_by_sender(send_from_application, of_backend, 21);
    puts("from the backend to the application, as numbers of the backend:");
    stopped_by_sender(send_from_backend, of_application, 31);

    puts("from the application to a backend that keeps seconds in 32 bits:");
    other = backend;
    other.receive_status = receive_old_times;
    if (open(1, &other, &table))
        stop("application_open with the other backend");
    remember();
    refused("2147483648 s in the first time", send_old(2147483648, 43));
    refused("2147483648 s in the second time", send_old(42, 2147483648));
    refused("-2147483649 s in the first time", send_old(-2147483649LL, 43));
    refused("-2147483649 s in the second time", send_old(42, -2147483649LL));
    printf("  each wrong bit from 31 to 63 in one of the times: %s\n", right(old_refuses_each_bit()));
    printf("  2147483647 s and -2147483648 s: %s\n", right(old_arrives(INT32_MAX, INT32_MIN)));
    printf("  -2147483648 s and 2147483647 s: %s\n", right(old_arrives(INT32_MIN, INT32_MAX)));
    printf("  42 s and 43 s: %s\n", right(old_arrives(42, 43)));
    for (int i = 0; i < SETS; i++) {
        int32_t times[2];

        random_bytes(times, sizeof times);
        all &= old_arrives(times[0], times[1]);
    }
    printf("  %d pairs of random times in 32 bits: %s\n", SETS, right(all));
    remember();
}

/* ---- Diagnostic: variadic calls ---- */

static void variadic(const char *what, const struct calls *from, const struct calls *to)
{
    struct values in = { 0 }, out;

    random_bytes(&in.i32, sizeof in.i32);
    random_bytes(&in.u32, sizeof in.u32);
    random_bytes(&in.i64, sizeof in.i64);
    random_bytes(&in.u64, sizeof in.u64);
    random_bytes(&in.pointer, sizeof in.pointer);
    in.f32 = (float)in.i32;
    in.f64 = (double)in.i64;
    memset(&out, 0xA5, sizeof out);
    from->send_variadic(to, &in, &out);
    printf("variadic call from %s:", what);
#define REPORT(name) printf(" " #name " %s", memcmp(&in.name, &out.name, sizeof in.name) ? "WRONG" : "right");
    REPORT(i32) REPORT(f64) REPORT(i64) REPORT(f32) REPORT(pointer) REPORT(u64) REPORT(u32)
    printf("\n");
}

int main(int count, char **arguments)
{
    int diagnostic = count > 1 && !strcmp(arguments[1], "-variadic");
    const char *path = count > 1 + diagnostic ? arguments[1 + diagnostic] : NULL;
    application_open_function *open = application_open;
    int32_t sizes[5];
    char file[MAX_PATH];
    HMODULE module;

    setvbuf(stdout, NULL, _IONBF, 0);
    SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX);
    if (path) {
        if (!(module = LoadLibraryA(path)) || !(open = (application_open_function *)GetProcAddress(module, "application_open")))
            stop(path);
    }
    if (open(BOUNDARY_VERSION, &backend, &application) || application.version != BOUNDARY_VERSION || application.size != sizeof application)
        stop("application_open");

    if (diagnostic) {
        variadic("backend to application", &backend_calls, application.calls);
        variadic("application to backend", application.calls, &backend_calls);
        variadic("application to application", application.calls, application.calls);
        return 0;
    }

    if (!GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
            (const char *)application.trace, &module) || !GetModuleFileNameA(module, file, sizeof file))
        stop("module of the application");
    printf("the application is in %s\n", strrchr(file, '\\') + 1);
    application.sizes(sizes);
    printf("application: long %d, pointer %d, size_t %d, time %d, file size %d\n", sizes[0], sizes[1], sizes[2], sizes[3], sizes[4]);
    printf("backend: long %zu, pointer %zu, size_t %zu, time %zu, file size %zu\n", sizeof(long), sizeof(void *), sizeof(size_t),
        sizeof state.status.accessed.tv_sec, sizeof state.status.size);

    printf("shared calls: long %d, %s in the application; long %d, %s in the backend\n", application.calls->size_of_long,
        application.calls->clang ? "Clang" : "MSVC", backend_calls.size_of_long, backend_calls.clang ? "Clang" : "MSVC");

    printf("\n1. fixed calls, %d sets of values\n", SETS);
    fixed_calls();
    nested_calls();
    registers();
    large_frame();
    puts("\n2. what a debugger can see");
    debug_information();
    puts("\n3. times and sizes, with filled padding");
    times_and_sizes();
    puts("\n4. refusals");
    refusals(open);
    puts("\ndone");
    return wrong ? 2 : 0;
}
