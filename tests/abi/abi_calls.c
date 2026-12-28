/*
 * Functions for the calling-convention study. This file is compiled to an
 * object and disassembled with "dumpbin /disasm"; it is never linked or run.
 *
 * Each argument has a different role, so the listing shows where the compiler
 * puts it. The external functions keep the calls from being optimized away.
 */
struct eight { int first; int second; };
struct sixteen { long long first; long long second; };

extern int variadic(const char *format, ...);
extern int fixed(int a, double b, long c, void *d, int e, double f);

int receive_fixed(int a, double b, long c, void *d, int e, double f)
{
    return a + (int) b + (int) c + (d != 0) + e + (int) f;
}

int call_fixed(void)
{
    return fixed(0x11, 2.0, 0x33, (void *) 0, 0x55, 6.0);
}

int call_variadic(void)
{
    return variadic("", 0x11, 2.0, (long) 0x33, 0x44);
}

struct eight return_eight(void)
{
    struct eight result;

    result.first = 0x11;
    result.second = 0x22;
    return result;
}

struct sixteen return_sixteen(void)
{
    struct sixteen result;

    result.first = 0x11;
    result.second = 0x22;
    return result;
}
