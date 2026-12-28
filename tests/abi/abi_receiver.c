/* Receiving side of the variadic test in abi_probe.c. */
#include <stdarg.h>
#include "abi_receiver.h"

int count_matches(void *object, ...)
{
    va_list arguments;
    struct pair pair;
    int matches;

    va_start(arguments, object);
    matches = va_arg(arguments, int) == -2;
    matches += va_arg(arguments, double) == 2.5;
    matches += va_arg(arguments, long) == LONG_LOWEST;
    matches += va_arg(arguments, void *) == object;
    matches += va_arg(arguments, long long) == LONG_LONG_BIT_40;
    matches += va_arg(arguments, double) == -0.25;
    pair = va_arg(arguments, struct pair);
    matches += pair.first == 7 && pair.second == 9;
    matches += va_arg(arguments, unsigned long) == ULONG_HIGHEST;
    va_end(arguments);
    return matches;
}
