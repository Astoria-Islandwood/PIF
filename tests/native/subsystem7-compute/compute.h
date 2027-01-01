/* What the test and the program send to each other. It is not a proposal for the protocol of PIF. */

/* What the registers hold during the computation. compute.asm uses this layout. The loop changes rax, rdx, r8 and the carry flag in each step,
   and rcx holds its stop mark. The other registers stay as they are. */
typedef struct {
    ULONGLONG a, d;                     /* rax, rdx */
    ULONGLONG steps;                    /* r8 */
    ULONGLONG carry;                    /* the carry flag, 0 or 1 */
    ULONGLONG fixed[11];                /* rbx, rbp, rsi, rdi, r9 to r15 */
    ULONGLONG stack_moved;              /* rsp after the loop minus rsp before it */
    ULONGLONG control;                  /* mxcsr */
    ULONGLONG vector[16][4];            /* ymm0 to ymm15. The first two parts are xmm0 to xmm15 */
} REGISTERS;
C_ASSERT(sizeof(REGISTERS) == 17 * 8 + 512);

/* From the test to the program. */
enum { COMPUTE = 1, CALLS, WAIT, END };
typedef struct {
    ULONG kind;
    ULONG exit_code;                    /* for END */
    REGISTERS put;                      /* for COMPUTE */
} REQUEST;

/* The calls with a wrong result so far. Everything is 0 if there is none. */
typedef struct {
    ULONGLONG count;
    ULONGLONG last;                     /* how many calls came before the last wrong one */
    LONG result;                        /* what the last wrong one returned */
    ULONG unused;
} WRONG_CALLS;

/* From the program to the test. The program reports what it finds, and the test decides what is right. A thread is named by the address of its TEB. */
enum { READY = 1, HANDLER, ENDED };
typedef struct {
    ULONG kind;
    ULONG subsystem, major, minor;      /* READY: from the header of the program */
    PVOID thread;                       /* the thread that writes this */
    PVOID helper_thread;                /* READY, and HANDLER if the helper took part */
    HANDLE helper;                      /* READY: handle of the helper thread */
    PVOID helper_routine, direct_routine;       /* READY: what the test queues to the helper or to the first thread */
    volatile LONG *stop;                /* READY: the test sets this to end a computation */
    volatile ULONGLONG *progress;       /* READY: how many steps the first thread has done. 0 before and after the work */
    ULONGLONG number;                   /* HANDLER: what came with the interruption */
    ULONGLONG at;                       /* HANDLER: the progress at this time */
    ULONGLONG saved_rip, saved_rax;     /* HANDLER, if the helper took part: where it found the thread, and the result register there */
    ULONG handled;                      /* ENDED: how often a handler ran since the request */
    LONG status;                        /* ENDED, after WAIT: what the wait returned */
    ULONGLONG calls;                    /* ENDED, after CALLS */
    WRONG_CALLS wrong;                  /* HANDLER and ENDED, for CALLS */
    REGISTERS found;                    /* ENDED, after COMPUTE */
} REPORT;

/* What RtlCreateUserProcess fills in. See ../subsystem7-launch/launch.c. */
typedef struct {
    ULONG length;
    HANDLE process;
    HANDLE thread;
    BYTE not_used[16 + 32];
    ULONG subsystem;
    BYTE rest[28];
} CREATED;
C_ASSERT(sizeof(CREATED) == 104);
