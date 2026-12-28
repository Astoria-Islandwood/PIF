/*
 * Shows whether this compiler and the C library agree on "long" and on
 * struct stat. If they do not, the calls below are undefined and the records
 * only document what one build did. Such a build is an observation, not a test.
 */
#ifdef _MSC_VER
#define _CRT_SECURE_NO_WARNINGS     /* sprintf */
#endif
#include <sys/types.h>
#include <sys/stat.h>
#include <limits.h>
#include <stdio.h>
#include <string.h>

#ifdef _WIN32
#include <io.h>
#define fileno _fileno
#else
#include <unistd.h>
#endif

/*
 * Asks the library to describe a file of known size. The room behind the
 * structure keeps the program safe. Unchanged bytes there do not prove how much
 * the library writes.
 */
static void ask_for_file_size(void)
{
    union {
        struct stat info;
        unsigned char bytes[sizeof(struct stat) + 512];
    } area;
    size_t position;
    FILE *file = tmpfile();

    memset(&area, 0xA5, sizeof(area));
    if (file == NULL || fputs("twenty-one characters", file) == EOF || fflush(file) != 0 ||
        fstat((fileno)(file), &area.info) != 0) {     /* the function, not the macro */
        puts("library.fstat=failed");
        return;
    }
    fclose(file);
    printf("library.fstat.is_regular_file=%s\n",
           (area.info.st_mode & S_IFMT) == S_IFREG ? "yes" : "no");
    printf("library.fstat.size_is_21=%s\n", area.info.st_size == 21 ? "yes" : "no");
#ifdef _WIN32
    puts("library.fstat.size_is_user_id=not applicable");
#else
    /* A 4-byte "long" puts st_size where the x64 library stores st_uid. */
    printf("library.fstat.size_is_user_id=%s\n",
           area.info.st_size == (off_t) getuid() ? "yes" : "no");
#endif
    position = sizeof(struct stat);
    while (position < sizeof(area) && area.bytes[position] == 0xA5)
        ++position;
    printf("library.fstat.bytes_after_structure=%s\n",
           position == sizeof(area) ? "unchanged" : "changed");
}

static void format_long(void)
{
    char text[128];

    sprintf(text, "%ld %d", (long) -3, 5);
    printf("library.printf.negative_long=%s\n", text);

    if (sizeof(LONG_MIN) != sizeof(long) || sizeof(ULONG_MAX) != sizeof(unsigned long)) {
        puts("library.printf.mixed=not run, limits.h does not match long");
        return;
    }
    sprintf(text, "%d %.2f %ld %s %lu %d", -2, 2.5, LONG_MIN, "text", ULONG_MAX, 5);
    printf("library.printf.mixed=%s\n", text);
}

int main(void)
{
#ifndef _WIN32  /* opaque in the Windows headers */
    printf("library.FILE=size %u\n", (unsigned) sizeof(FILE));
#endif
    ask_for_file_size();
    format_long();
    return 0;
}
