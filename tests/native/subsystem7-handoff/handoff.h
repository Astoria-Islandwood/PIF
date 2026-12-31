/* What the parts of this test send to each other. It is not a proposal for the protocol of PIF. */
#define MESSAGE_MAX 1000

/* From the program to the server. The length of the message follows from the number of bytes that arrive. */
typedef struct {
    DWORD subsystem, major, minor;      /* from the header of the program itself */
    DWORD process_id;                   /* its own number */
    BYTE message[MESSAGE_MAX];
} REPLY;
#define REPLY_HEAD ((DWORD)FIELD_OFFSET(REPLY, message))

/* From the launcher to the server. An empty path asks the server to end. */
typedef struct {
    WCHAR path[MAX_PATH];
    DWORD hold;                         /* 1: a copy of the program's output stays open in the launcher */
    DWORD length;
    BYTE message[MESSAGE_MAX];
} REQUEST;

/* How the output of the program ended. Only OUTPUT_CLOSED is good: every writing end was closed, and nothing was left to read. */
enum { OUTPUT_NOT_CHECKED, OUTPUT_CLOSED, OUTPUT_STILL_OPEN, OUTPUT_TOO_LONG, OUTPUT_UNREADABLE };

/* From the server to the launcher. */
typedef struct {
    LONG status;                        /* of the start */
    DWORD subsystem;                    /* what Windows says about the new process */
    DWORD process_id;
    DWORD stopped;                      /* 1 if the server had to end it */
    DWORD exit_code;
    DWORD output;                       /* how it ended, see above */
    DWORD length;                       /* bytes that the program wrote */
    REPLY reply;
} ANSWER;
