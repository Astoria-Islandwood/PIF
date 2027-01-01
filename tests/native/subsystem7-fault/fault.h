/* What the test and the program send to each other. It is not a proposal for the protocol of PIF. */

/* What the registers hold at the fault. fault.asm uses this layout. rcx is not here, because it belongs to the faults. */
typedef struct {
    ULONGLONG general[14];              /* rax, rdx, rbx, rbp, rsi, rdi, r8 to r15, in the order of CONTEXT */
    ULONGLONG xmm[16][2];
    ULONGLONG stack_moved;              /* rsp after the fault minus rsp before it */
    ULONGLONG unused;
} REGISTERS;
C_ASSERT(sizeof(REGISTERS) == 384);

enum { ACCESS, DIVIDE, INSTRUCTION, BROKEN_STACK, KINDS };      /* BROKEN_STACK is a division by zero while rsp is not valid */

/* From the test to the program. */
enum { FAULT = 1, END };
enum { NOBODY, ASK_SERVER, ITSELF };    /* what the handler in the program does with the fault */
typedef struct {
    ULONG kind;
    ULONG fault, handling;              /* for FAULT */
    ULONG exit_code;                    /* for END */
    ULONGLONG address;                  /* for ACCESS: where nothing is */
    ULONGLONG unused;
    REGISTERS put;                      /* for FAULT */
} REQUEST;

/* The answer, if the program asks. */
typedef struct {
    ULONGLONG number;
} ANSWER;

/* From the program to the test. The program reports what it finds, and the test decides what is right. A thread is named by the address of its TEB. */
enum { READY = 1, ASKED, HANDLER, WENT_ON };
typedef struct {
    ULONG kind;
    ULONG subsystem, major, minor;      /* READY: from the header of the program */
    PVOID thread;                       /* the thread that writes this */
    PVOID at[KINDS];                    /* READY: the instructions that fail */
    PVOID redirected_handler;           /* READY: what the test uses as debugger */
    CONTEXT *saved;
    ULONGLONG *number_for_handler;
    BYTE *other_stack;                  /* READY: the top of another stack */
    ULONGLONG *own_stack;               /* READY: where the program keeps rsp before it fails */
    EXCEPTION_RECORD fault;             /* ASKED */
    ULONGLONG number;                   /* HANDLER: what came from the test */
    ULONG handled, by_itself;           /* WENT_ON: how often a handler ran for the test, and how often the program did it itself */
    ULONGLONG cell;                     /* WENT_ON, after ACCESS: what the repeated instruction has written */
    REGISTERS found;                    /* WENT_ON */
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
