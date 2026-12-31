/* What the test and the program send to each other. It is not a proposal for the protocol of PIF. */

/* The kinds of memory that are looked at. SHARED is the opposite case: both processes have to see every change in it. */
enum { STATIC_DATA, ON_STACK, PAGES, ON_HEAP, SHARED, MEMORY_KINDS };

/* The program changes the value V in every kind of memory: the caller of fork to V ^ PARENT_MARK, the new process likewise with CHILD_MARK. */
#define PARENT_MARK 0x00000000FFFFFFFFull
#define CHILD_MARK 0xFFFFFFFF00000000ull

/* What the program has to do. */
enum {
    FORK = 1,           /* the new process ends after its report, and the caller waits for it */
    FORK_AND_STAY,      /* the new process takes requests itself until END, while the caller waits for it */
    FORK_AND_LEAVE,     /* the caller ends at once. The new process reports, waits for a new number from the test, and returns it */
    END
};

/* From the test to the program. The handles are already open in the program, and a new process may inherit them. */
typedef struct {
    ULONG kind;
    ULONG exit_code;                    /* for END: of the process itself. For FORK_AND_LEAVE: not used. Else: of the new process */
    ULONGLONG value;                    /* what the memory holds before the fork */
    ULONGLONG message;                  /* the caller sends it to the new process after the fork */
    HANDLE read_down, write_down;       /* pipe from the caller to the new process */
    HANDLE read_up, write_up;           /* pipe from the new process to the caller */
    HANDLE memory;                      /* section for SHARED */
} REQUEST;

/* The exit code that belongs to a number. After FORK_AND_LEAVE, the new process works it out itself. */
#define CODE_FROM(number) (1 + (ULONG)((number) % 255))

/* From the program to the test. */
enum { READY = 1, FORKED, FROM_CHILD, FROM_PARENT, FROM_ORPHAN };
typedef struct {
    ULONG kind;
    ULONG process_id;                   /* of the process that writes this */
    LONG status;                        /* what the call returned in this process */
    ULONG subsystem, major, minor;      /* READY: from the header of the program. FORKED: subsystem of the new process, from Windows */
    HANDLE process, thread;             /* FORKED: the new process, still suspended */
    ULONGLONG before[MEMORY_KINDS];     /* FROM_CHILD: what it found */
    ULONGLONG after[MEMORY_KINDS];      /* when both processes have made their change */
    ULONGLONG message;                  /* FROM_CHILD: what arrived from the caller. FROM_ORPHAN: the new number */
    ULONG child_exit_code;              /* FROM_PARENT: what Windows told the caller */
} REPORT;

/* What RtlCreateUserProcess and RtlCloneUserProcess fill in. See ../subsystem7-launch/launch.c. */
typedef struct {
    ULONG length;
    HANDLE process;
    HANDLE thread;
    BYTE not_used[16 + 32];
    ULONG subsystem;
    BYTE rest[28];
} CREATED;
C_ASSERT(sizeof(CREATED) == 104);
