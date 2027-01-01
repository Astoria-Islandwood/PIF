/* What Clang expects from a C library even in freestanding code. Only application.dll needs it: in the other form, the
   C library of MSVC supplies both. */
#include <stddef.h>

void *memset(void *to, int value, size_t size)
{
    for (unsigned char *byte = to; size; size--)
        *byte++ = (unsigned char)value;
    return to;
}

void *memcpy(void *restrict to, const void *restrict from, size_t size)
{
    const unsigned char *source = from;

    for (unsigned char *byte = to; size; size--)
        *byte++ = *source++;
    return to;
}
