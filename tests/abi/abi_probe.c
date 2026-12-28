/*
 * PIF ABI probe: data model, type layout, structure layout, literals, variadic
 * arguments and predefined macros of the compiler that builds it.
 *
 * It builds with the SUA compilers and with MSVC on Windows. It is C89 plus
 * "long long", which is itself one of the types under test.
 *
 * Output is one "name=value" record per line and contains nothing specific to
 * a machine or user. Exit status 0 means only that the probe ran.
 *
 * abi_calls.c holds the functions for the calling-convention study.
 */
#ifdef _MSC_VER
#define _CRT_SECURE_NO_WARNINGS     /* the probe uses sprintf */
#pragma warning(disable: 4116)      /* unnamed structure in ALIGNMENT */
#endif
#include <sys/types.h>
#include <sys/stat.h>
#include <limits.h>
#include <stdarg.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

#ifdef _WIN32
/* The Windows headers supply timeval, SSIZE_T and intptr_t. They have no
   ssize_t, pid_t or mode_t. */
#include <winsock2.h>
#include <basetsd.h>
#include <stdint.h>
#else
#include <sys/time.h>
#include <inttypes.h>
#endif

#define ALIGNMENT(type) ((unsigned) offsetof(struct { char c; type x; }, x))

#define PUT_TYPE(name, type) \
    printf("type.%s=size %u align %u\n", name, (unsigned) sizeof(type), ALIGNMENT(type))

#define PUT_INTEGER(name, type) \
    printf("type.%s=size %u align %u %s\n", name, (unsigned) sizeof(type), \
           ALIGNMENT(type), (type) -1 < (type) 1 ? "signed" : "unsigned")

#define PUT_MEMBER(type, member) \
    printf("%s.%s=offset %u size %u\n", #type, #member, \
           (unsigned) offsetof(struct type, member), \
           (unsigned) sizeof(((struct type *) 0)->member))

#define PUT_STRUCT(type) \
    printf("struct.%s=size %u align %u\n", #type, (unsigned) sizeof(struct type), \
           ALIGNMENT(struct type))

#define TEXT_OF_ARGUMENT(x) #x
#define TEXT_OF(x) TEXT_OF_ARGUMENT(x)

static const char *data_model(void)
{
    if (sizeof(int) == 4 && sizeof(long) == 4 && sizeof(void *) == 4)
        return "ILP32";
    if (sizeof(int) == 4 && sizeof(long) == 8 && sizeof(void *) == 8)
        return "LP64";
    if (sizeof(int) == 4 && sizeof(long) == 4 && sizeof(void *) == 8)
        return "LLP64";
    return "other";
}

static void probe_types(void)
{
    printf("data_model=%s\n", data_model());
    PUT_INTEGER("char", char);
    PUT_INTEGER("short", short);
    PUT_INTEGER("int", int);
    PUT_INTEGER("long", long);
    PUT_INTEGER("unsigned_long", unsigned long);
    PUT_INTEGER("long_long", long long);
    PUT_INTEGER("wchar_t", wchar_t);
    PUT_TYPE("float", float);
    PUT_TYPE("double", double);
    PUT_TYPE("long_double", long double);
    PUT_TYPE("pointer", void *);
    PUT_TYPE("va_list", va_list);
    PUT_INTEGER("size_t", size_t);
    PUT_INTEGER("ptrdiff_t", ptrdiff_t);
    PUT_INTEGER("intptr_t", intptr_t);
    PUT_INTEGER("off_t", off_t);
    PUT_INTEGER("time_t", time_t);
    PUT_INTEGER("clock_t", clock_t);
    PUT_INTEGER("dev_t", dev_t);
    PUT_INTEGER("ino_t", ino_t);
#ifdef _WIN32
    puts("type.ssize_t=not defined");
    puts("type.pid_t=not defined");
    puts("type.mode_t=not defined");
    puts("type.nlink_t=not defined");
    puts("type.uid_t=not defined");
    puts("type.gid_t=not defined");
#else
    PUT_INTEGER("ssize_t", ssize_t);
    PUT_INTEGER("pid_t", pid_t);
    PUT_INTEGER("mode_t", mode_t);
    PUT_INTEGER("nlink_t", nlink_t);
    PUT_INTEGER("uid_t", uid_t);
    PUT_INTEGER("gid_t", gid_t);
#endif
}

static void probe_structures(void)
{
    PUT_STRUCT(stat);
    PUT_MEMBER(stat, st_dev);
    PUT_MEMBER(stat, st_ino);
    PUT_MEMBER(stat, st_mode);
    PUT_MEMBER(stat, st_nlink);
    PUT_MEMBER(stat, st_uid);
    PUT_MEMBER(stat, st_gid);
    PUT_MEMBER(stat, st_rdev);
    PUT_MEMBER(stat, st_size);
    PUT_MEMBER(stat, st_atime);
    PUT_MEMBER(stat, st_mtime);
    PUT_MEMBER(stat, st_ctime);
    PUT_STRUCT(timespec);
    PUT_MEMBER(timespec, tv_sec);
    PUT_MEMBER(timespec, tv_nsec);
    PUT_STRUCT(timeval);
    PUT_MEMBER(timeval, tv_sec);
    PUT_MEMBER(timeval, tv_usec);
}

#ifdef _WIN32
#define fileno _fileno
#endif

/*
 * Asks the C library to describe a file of known size. If this compiler and the
 * library disagree on the structure, the size comes back wrong. The room behind
 * the structure keeps the probe safe, and shows writes past its end.
 */
static void probe_library_layout(void)
{
    union {
        struct stat info;
        unsigned char bytes[sizeof(struct stat) + 512];
    } area;
    size_t position;
    FILE *file = tmpfile();

    memset(&area, 0xA5, sizeof(area));
    if (file == NULL || fputs("twenty-one characters", file) == EOF || fflush(file) != 0 ||
        fstat(fileno(file), &area.info) != 0) {
        puts("library.fstat=failed");
        return;
    }
    fclose(file);
    printf("library.fstat.is_regular_file=%s\n",
           (area.info.st_mode & S_IFMT) == S_IFREG ? "yes" : "no");
    printf("library.fstat.size_is_21=%s\n", area.info.st_size == 21 ? "yes" : "no");
    position = sizeof(struct stat);
    while (position < sizeof(area) && area.bytes[position] == 0xA5)
        ++position;
    printf("library.fstat.stays_inside_structure=%s\n",
           position == sizeof(area) ? "yes" : "no");
}

/* Shows whether "long" is a full type of the compiler or a source rewrite. */
static void probe_long(void)
{
    char text[64];
    void *pointer;
    long value;

    printf("literal.1=size %u\n", (unsigned) sizeof(1));
    printf("literal.1L=size %u\n", (unsigned) sizeof(1L));
    printf("literal.1UL=size %u\n", (unsigned) sizeof(1UL));
    printf("literal.1LL=size %u\n", (unsigned) sizeof(1LL));
    printf("text.long=%s\n", TEXT_OF(long));
    printf("LONG_MAX.has_64_bits=%s\n", LONG_MAX > 2147483647 ? "yes" : "no");

    value = 1;
    value <<= sizeof(long) * CHAR_BIT - 2;
    sprintf(text, "%ld", value);
    printf("printf.ld.largest_power=%s\n", text);

    if (sizeof(void *) == 8) {
        /* Never dereferenced: a pointer value that needs more than 32 bits. */
        pointer = (char *) 0 + ((size_t) 1 << (sizeof(void *) * 4 + 4));
        value = (long) (size_t) pointer;
        printf("pointer_through_long=%s\n",
               (void *) (size_t) value == pointer ? "kept" : "truncated");
    } else {
        puts("pointer_through_long=kept");
    }
}

struct pair {
    int first;
    int second;
};

static int variadic_matches(int count, ...)
{
    va_list arguments;
    struct pair pair;
    int matches;

    va_start(arguments, count);
    matches = va_arg(arguments, int) == -2;
    matches += va_arg(arguments, double) == 2.5;
    matches += va_arg(arguments, long) == LONG_MIN;
    matches += va_arg(arguments, void *) == (void *) &variadic_matches;
    matches += va_arg(arguments, long long) == ((long long) 1 << 40);
    matches += va_arg(arguments, double) == -0.25;
    pair = va_arg(arguments, struct pair);
    matches += pair.first == 7 && pair.second == 9;
    matches += va_arg(arguments, unsigned long) == ULONG_MAX;
    va_end(arguments);
    return matches == count;
}

static void probe_variadic(void)
{
    struct pair pair;
    char text[128];

    pair.first = 7;
    pair.second = 9;
    printf("variadic.own_function=%s\n",
           variadic_matches(8, -2, 2.5, LONG_MIN, (void *) &variadic_matches,
                            (long long) 1 << 40, -0.25, pair, ULONG_MAX) ? "match" : "differ");
    sprintf(text, "%d %.2f %ld %s %lu %d", -2, 2.5, LONG_MIN, "text", ULONG_MAX, 5);
    printf("variadic.library=%s\n", text);

    /* A 32-bit variable passed for %ld, then a second value. Correct only if
       the caller and the library agree on the width of long. */
    sprintf(text, "%ld %d", (long) -3, 5);
    printf("variadic.negative_long=%s\n", text);
}

#define PUT_MACRO(name) printf("macro.%s=%s\n", #name, \
    strcmp(#name, TEXT_OF(name)) == 0 ? "not defined" : TEXT_OF(name)[0] ? TEXT_OF(name) : "(empty)")

/* A name that is not defined expands to itself. */
static void probe_macros(void)
{
    PUT_MACRO(_M_IX86);
    PUT_MACRO(_M_X64);
    PUT_MACRO(_M_AMD64);
    PUT_MACRO(_M_IA64);
    PUT_MACRO(_WIN32);
    PUT_MACRO(_WIN64);
    PUT_MACRO(_MSC_VER);
    PUT_MACRO(_INTEGRAL_MAX_BITS);
    PUT_MACRO(__INTERIX);
    PUT_MACRO(__OPENNT);
    PUT_MACRO(__unix);
    PUT_MACRO(__unix__);
    PUT_MACRO(unix);
    PUT_MACRO(lp64);
    PUT_MACRO(_LP64);
    PUT_MACRO(__LP64__);
    PUT_MACRO(_ILP32);
    PUT_MACRO(__i386__);
    PUT_MACRO(__x86_64__);
    PUT_MACRO(__STDC__);
}

int main(void)
{
    probe_types();
    probe_structures();
    probe_library_layout();
    probe_long();
    probe_variadic();
    probe_macros();
    return 0;
}
