/* Shared by abi_probe.c and abi_receiver.c, which are compiled separately. */
#include <limits.h>

struct pair {
    int first;
    int second;
};

/*
 * The extreme values, computed in the type itself. LONG_MIN and ULONG_MAX cannot
 * be used: in SUA they have 8 bytes even in a build whose "long" has 4, and
 * reading an 8-byte argument as a 4-byte type is undefined.
 */
#define LONG_HALF ((long) 1 << (sizeof(long) * CHAR_BIT - 2))
#define LONG_LOWEST (-LONG_HALF - LONG_HALF)
#define ULONG_HIGHEST (~(unsigned long) 0)
#define LONG_LONG_BIT_40 ((long long) 1 << 40)

/* Expects int, double, long, void *, long long, double, struct pair and unsigned
   long, with the values used by probe_variadic. Returns how many arrived intact. */
extern int count_matches(void *object, ...);
