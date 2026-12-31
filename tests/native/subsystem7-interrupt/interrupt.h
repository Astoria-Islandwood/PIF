/* What the test and the program send to each other. It is not a proposal for the protocol of PIF. */

/* The registers that the test compares. A function on x64 has to preserve them, and also rsp, which is not here. wait.asm uses this layout. */
typedef struct {
    ULONGLONG general[8];               /* rbx, rbp, rsi, rdi, r12 to r15 */
    ULONGLONG xmm[10][2];               /* xmm6 to xmm15 */
} REGISTERS;

/* From the test to the program. */
enum { WAIT = 1, END };
typedef struct {
    ULONG kind;
    ULONG alertable;                    /* for WAIT */
    ULONG exit_code;                    /* for END */
    ULONG unused;
    REGISTERS put;                      /* for WAIT: what the registers hold during the wait */
} REQUEST;

/* From the program to the test. A thread is named by the address of its TEB. */
enum { READY = 1, HANDLER, WAIT_ENDED };
typedef struct {
    ULONG kind;
    ULONG subsystem, major, minor;      /* READY: from the header of the program */
    PVOID thread;                       /* the thread that writes this */
    PVOID helper_thread;                /* READY, and HANDLER if the helper took part */
    HANDLE helper;                      /* READY: handle of the helper thread */
    PVOID helper_routine, direct_routine;       /* READY: what the test queues to the helper or to the waiting thread */
    ULONGLONG number;                   /* HANDLER: what came with the interruption */
    ULONGLONG saved_result;             /* HANDLER, if the helper took part: the result register (rax) in the saved registers */
    LONG status;                        /* WAIT_ENDED: what the wait returned */
    ULONG handled;                      /* WAIT_ENDED: how often a handler ran since the request */
    REGISTERS found;                    /* WAIT_ENDED: the registers after the wait */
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
