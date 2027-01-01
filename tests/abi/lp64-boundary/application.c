/*
 * The application side. Clang builds it for a target whose long has 8 bytes. It uses no Windows header and no C library,
 * and keeps its data in types of its own, as a POSIX program would.
 */
#include "boundary.h"

struct application_time {
    long seconds;
    long nanoseconds;
};
struct application_status {
    long size;
    struct application_time accessed, modified;
    unsigned int mode;
};
static struct {
    const struct backend *backend;
    struct application_status status;
    unsigned char name[64];
    unsigned long name_length;
} state;
static uint32_t received;

extern const struct calls application_calls;

/* Padding that is not zero, so that a wrong copy is seen. */
static void fill(void *memory, unsigned long size)
{
    for (unsigned char *byte = memory; size; size--)
        *byte++ = 0xA5;
}

static int time_to_wire(const struct application_time *from, struct wire_time *to)
{
    if (from->nanoseconds < 0 || from->nanoseconds > 999999999)
        return RESULT_VALUE;
    to->seconds = from->seconds;
    to->nanoseconds = (int32_t)from->nanoseconds;
    to->reserved = 0;
    return RESULT_OK;
}

static int time_from_wire(const struct wire_time *from, struct application_time *to)
{
    if (from->reserved)
        return RESULT_RESERVED;
    if (from->nanoseconds < 0 || from->nanoseconds > 999999999)
        return RESULT_VALUE;
    to->seconds = from->seconds;
    to->nanoseconds = from->nanoseconds;
    return RESULT_OK;
}

static int32_t send_status(const int64_t numbers[5], uint32_t mode)
{
    struct application_status status;
    struct wire_status wire;
    int result;

    fill(&status, sizeof status);
    status.size = numbers[0];
    status.accessed.seconds = numbers[1];
    status.accessed.nanoseconds = numbers[2];
    status.modified.seconds = numbers[3];
    status.modified.nanoseconds = numbers[4];
    status.mode = mode;

    if (status.size < 0)
        return RESULT_VALUE;
    wire.version = BOUNDARY_VERSION;
    wire.mode = status.mode;
    wire.size = (uint64_t)status.size;
    if ((result = time_to_wire(&status.accessed, &wire.accessed)) || (result = time_to_wire(&status.modified, &wire.modified)))
        return result;
    return state.backend->receive_status(&wire);
}

static int32_t pass_status(const struct wire_status *wire)
{
    return state.backend->receive_status(wire);
}

static int32_t receive_status(const struct wire_status *wire)
{
    struct application_status status;
    int result;

    received++;
    fill(&status, sizeof status);
    if (wire->version != BOUNDARY_VERSION)
        return RESULT_VERSION;
    if (wire->size > (uint64_t)(~0UL >> 1))
        return RESULT_VALUE;
    status.size = (long)wire->size;
    status.mode = wire->mode;
    if ((result = time_from_wire(&wire->accessed, &status.accessed)) || (result = time_from_wire(&wire->modified, &status.modified)))
        return result;
    state.status = status;
    return RESULT_OK;
}

static int32_t send_name(const uint8_t *text, uint64_t length)
{
    return state.backend->receive_name(text, length);
}

static int32_t receive_name(const uint8_t *text, uint64_t length)
{
    received++;
    if (length > sizeof state.name)
        return RESULT_VALUE;
    for (unsigned long i = 0; i < length; i++)
        if (!text[i])
            return RESULT_TEXT;
    for (unsigned long i = 0; i < length; i++)
        state.name[i] = text[i];
    state.name_length = length;
    return RESULT_OK;
}

static uint64_t name_length(void)
{
    return state.name_length;
}

static void sizes(int32_t sizes[5])
{
    sizes[0] = sizeof(long);
    sizes[1] = sizeof(void *);
    sizes[2] = sizeof(size_t);
    sizes[3] = sizeof state.status.accessed.seconds;
    sizes[4] = sizeof state.status.size;
}

static void read_status(int64_t numbers[5], uint32_t *mode)
{
    numbers[0] = state.status.size;
    numbers[1] = state.status.accessed.seconds;
    numbers[2] = state.status.accessed.nanoseconds;
    numbers[3] = state.status.modified.seconds;
    numbers[4] = state.status.modified.nanoseconds;
    *mode = state.status.mode;
}

static void copy_bytes(const void *time, int64_t numbers[2])
{
    struct application_time copy;

    for (unsigned long i = 0; i < sizeof copy; i++)
        ((unsigned char *)&copy)[i] = ((const unsigned char *)time)[i];
    numbers[0] = copy.seconds;
    numbers[1] = copy.nanoseconds;
}

/* With index 0, the first access is at the far end, so it needs the stack probe that the compiler calls for frames above
   4 KiB. The index is a parameter because Clang removes an array with constant indexes. */
static uint32_t large_frame(uint32_t value, uint32_t index)
{
    volatile uint32_t frame[50000];

    frame[index] = value;
    frame[49999 - index] = 1;
    return frame[index] + frame[49999 - index];
}

static int32_t application_trace(void (*callback)(int32_t line))
{
    volatile int32_t line = __LINE__ + 1;
    callback(line);
    return line;
}

int32_t application_open(uint32_t version, const struct backend *from, struct application *out)
{
    if (version != BOUNDARY_VERSION || from->version != BOUNDARY_VERSION || from->size != sizeof *from)
        return RESULT_VERSION;
    state.backend = from;
    *out = (struct application) {
        .version = BOUNDARY_VERSION, .size = sizeof *out, .calls = &application_calls,
        .receive_status = receive_status, .receive_name = receive_name, .sizes = sizes, .send_status = send_status,
        .pass_status = pass_status, .send_name = send_name, .name_length = name_length, .read_status = read_status, .copy_bytes = copy_bytes, .large_frame = large_frame,
        .trace = application_trace, .received = &received, .name = state.name, .state = &state, .state_size = sizeof state
    };
    return RESULT_OK;
}
