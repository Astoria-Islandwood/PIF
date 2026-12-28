/*
 * PIF ABI probe: data model, type layout, structure layout, literals, variadic
 * arguments and predefined macros of the compiler that builds it.
 *
 * It builds with the SUA compilers and with MSVC on Windows. It is C89 plus
 * "long long", which is itself one of the types under test.
 *
 * Output is one "name=value" record per line and contains nothing specific to
 * a machine or user. Facts that vary between runs go to descriptor 2 as notes.
 * Exit status 0 means only that the probe ran.
 *
 * The probe must stay valid when the compiler and the C library disagree on
 * "long". It therefore passes no "long" to the library and does not use FILE
 * objects, whose size depends on it: "stderr" would be a wrong address.
 * abi_library.c examines the library.
 */
#ifdef _MSC_VER
#define _CRT_SECURE_NO_WARNINGS     /* sprintf */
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
#include <io.h>
#include <stdint.h>
#define write _write
#else
#include <sys/time.h>
#include <inttypes.h>
#include <unistd.h>
#endif
#include "abi_receiver.h"

/* The offset behind one char, under the packing in effect. */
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
    puts("type.blksize_t=not defined");
    puts("type.blkcnt_t=not defined");
    puts("type.suseconds_t=not defined");
#else
    PUT_INTEGER("ssize_t", ssize_t);
    PUT_INTEGER("pid_t", pid_t);
    PUT_INTEGER("mode_t", mode_t);
    PUT_INTEGER("nlink_t", nlink_t);
    PUT_INTEGER("uid_t", uid_t);
    PUT_INTEGER("gid_t", gid_t);
    PUT_INTEGER("blksize_t", blksize_t);
    PUT_INTEGER("blkcnt_t", blkcnt_t);
    PUT_INTEGER("suseconds_t", suseconds_t);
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
#ifdef _WIN32
    puts("stat.st_blksize=not defined");
    puts("stat.st_blocks=not defined");
#else
    PUT_MEMBER(stat, st_blksize);
    PUT_MEMBER(stat, st_blocks);
#endif
    PUT_STRUCT(timespec);
    PUT_MEMBER(timespec, tv_sec);
    PUT_MEMBER(timespec, tv_nsec);
    PUT_STRUCT(timeval);
    PUT_MEMBER(timeval, tv_sec);
    PUT_MEMBER(timeval, tv_usec);
}

/* Shows whether "long" is a full type of the compiler or a source rewrite, and
   whether <limits.h> describes the "long" that the compiler uses. */
static void probe_long(void)
{
    printf("literal.1=size %u\n", (unsigned) sizeof(1));
    printf("literal.1L=size %u\n", (unsigned) sizeof(1L));
    printf("literal.1UL=size %u\n", (unsigned) sizeof(1UL));
    printf("literal.1LL=size %u\n", (unsigned) sizeof(1LL));
    printf("text.long=%s\n", TEXT_OF(long));
    printf("limits.LONG_MIN=size %u\n", (unsigned) sizeof(LONG_MIN));
    printf("limits.ULONG_MAX=size %u\n", (unsigned) sizeof(ULONG_MAX));
    printf("limits.match_long=%s\n",
           sizeof(LONG_MIN) == sizeof(long) && sizeof(ULONG_MAX) == sizeof(unsigned long) ? "yes" : "no");
}

/*
 * Whether an address fits in "long" depends on the address. The record therefore
 * uses an integer with a high bit set, and unsigned arithmetic, which is defined
 * for every width. A real address is only noted.
 */
static void probe_pointer(void)
{
    int object;
    void *pointer = &object;
    uintptr_t address = (uintptr_t) pointer;
    char note[128];
    uintptr_t high_bit = (uintptr_t) 1 << (sizeof(uintptr_t) * CHAR_BIT - 4);

    printf("uintptr_t.high_bit_through_unsigned_long=%s\n",
           (uintptr_t) (unsigned long) high_bit == high_bit ? "kept" : "lost");
    printf("pointer.through_uintptr_t=%s\n", (void *) address == pointer ? "kept" : "lost");
    sprintf(note, "note: a local object's address needs more than 32 bits: %s; through unsigned long: %s\n",
            address >> 16 >> 16 != 0 ? "yes" : "no",
            (uintptr_t) (unsigned long) address == address ? "kept" : "lost");
    write(2, note, (unsigned) strlen(note));
}

/* The receiver is in another file, so the compiler cannot see both sides. */
static void probe_variadic(void)
{
    struct pair pair;
    int object;

    pair.first = 7;
    pair.second = 9;
    printf("variadic.recovered=%d of 8\n",
           count_matches(&object, -2, 2.5, LONG_LOWEST, (void *) &object, LONG_LONG_BIT_40, -0.25, pair,
                         ULONG_HIGHEST));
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
    probe_long();
    probe_pointer();
    probe_variadic();
    probe_macros();
    return 0;
}
