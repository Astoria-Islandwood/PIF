/* The program with subsystem 7. It uses only ntdll.dll and no C runtime.
   It takes requests from the test. For each, it copies itself with the call that SUA uses for fork, and both processes report what they see. */
#include <windows.h>
#include <winternl.h>
#include "fork.h"

extern IMAGE_DOS_HEADER __ImageBase;

/* Windows wants a cookie, because the linker writes subsystem version 19.90. See ../subsystem7-launch. */
UINT_PTR __security_cookie = 0x00002B992DDFA232;
const IMAGE_LOAD_CONFIG_DIRECTORY64 _load_config_used = {
    .Size = sizeof(IMAGE_LOAD_CONFIG_DIRECTORY64),
    .SecurityCookie = (ULONGLONG)&__security_cookie
};

/* Not documented. The form was read in ntdll.dll of build 26300: the two flags that SUA uses too, then security for the process and
   the thread, a debug port, and the result. Only the status for the new process is documented, as STATUS_PROCESS_CLONED in ntstatus.h. */
#define CLONE_SUSPENDED 1
#define CLONE_INHERIT_HANDLES 2
#define IN_THE_NEW_PROCESS ((NTSTATUS)0x129)
NTSYSAPI NTSTATUS NTAPI RtlCloneUserProcess(ULONG flags, PVOID process_security, PVOID thread_security, HANDLE debug, CREATED *created);

/* Documented for drivers, some of them with Zw in place of Nt. */
NTSYSAPI NTSTATUS NTAPI NtReadFile(HANDLE file, HANDLE event, PIO_APC_ROUTINE apc, PVOID context, PIO_STATUS_BLOCK status,
    PVOID buffer, ULONG length, PLARGE_INTEGER offset, PULONG key);
NTSYSAPI NTSTATUS NTAPI NtWriteFile(HANDLE file, HANDLE event, PIO_APC_ROUTINE apc, PVOID context, PIO_STATUS_BLOCK status,
    PVOID buffer, ULONG length, PLARGE_INTEGER offset, PULONG key);
NTSYSAPI NTSTATUS NTAPI NtTerminateProcess(HANDLE process, NTSTATUS status);
NTSYSAPI NTSTATUS NTAPI NtAllocateVirtualMemory(HANDLE process, PVOID *base, ULONG_PTR zero_bits, PSIZE_T size, ULONG type, ULONG protection);
NTSYSAPI NTSTATUS NTAPI NtMapViewOfSection(HANDLE section, HANDLE process, PVOID *base, ULONG_PTR zero_bits, SIZE_T commit,
    PLARGE_INTEGER offset, PSIZE_T size, ULONG inherit, ULONG type, ULONG protection);
NTSYSAPI NTSTATUS NTAPI NtUnmapViewOfSection(HANDLE process, PVOID base);
NTSYSAPI PVOID NTAPI RtlCreateHeap(ULONG flags, PVOID base, SIZE_T reserve, SIZE_T commit, PVOID lock, PVOID parameters);
NTSYSAPI PVOID NTAPI RtlAllocateHeap(PVOID heap, ULONG flags, SIZE_T size);
NTSYSAPI BOOLEAN NTAPI RtlFreeHeap(PVOID heap, ULONG flags, PVOID block);
#define VIEW_SHARE 1                    /* a new process gets the view too, and shares the memory */

#define THIS_PROCESS ((HANDLE)(LONG_PTR)-1)
#define PIPE_WAS_CLOSED ((NTSTATUS)0xC000014B)

/* Exit codes from 0x100 on are failures of the program itself. */
#define FAIL(code) NtTerminateProcess(THIS_PROCESS, 0x100 + (code))

static HANDLE input, output;
static PVOID heap;
static volatile ULONGLONG static_data;
static volatile ULONGLONG *pages, *on_heap;

/* The command line ends with two handles, each a blank and 16 hexadecimal digits. */
static HANDLE handle_from(const UNICODE_STRING *command, int from_end)
{
    const WCHAR *digit = command->Buffer + command->Length / sizeof(WCHAR) - 17 * from_end + 1;
    ULONG_PTR value = 0;
    int i;

    for (i = 0; i < 16; i++)
        value = value << 4 | (ULONG_PTR)(digit[i] <= L'9' ? digit[i] - L'0' : digit[i] - L'a' + 10);
    return (HANDLE)value;
}

static void read_all(HANDLE from, void *to, ULONG length, int code)
{
    IO_STATUS_BLOCK io;

    if (NtReadFile(from, NULL, NULL, NULL, &io, to, length, NULL, NULL) < 0 || io.Information != length)
        FAIL(code);
}

static void write_all(HANDLE to, const void *from, ULONG length, int code)
{
    IO_STATUS_BLOCK io;

    if (NtWriteFile(to, NULL, NULL, NULL, &io, (PVOID)from, length, NULL, NULL) < 0 || io.Information != length)
        FAIL(code);
}

/* Returns when every writing end is closed. Data or another error is a failure. */
static void wait_until_closed(HANDLE from, int code)
{
    IO_STATUS_BLOCK io;
    BYTE byte;

    if (NtReadFile(from, NULL, NULL, NULL, &io, &byte, 1, NULL, NULL) != PIPE_WAS_CLOSED)
        FAIL(code);
}

static ULONG id_and_exit_code(HANDLE process, ULONG *exit_code)
{
    PROCESS_BASIC_INFORMATION basic;

    if (NtQueryInformationProcess(process, ProcessBasicInformation, &basic, sizeof basic, NULL) < 0)
        FAIL(1);
    *exit_code = (ULONG)(ULONG_PTR)basic.Reserved1;     /* documented as ExitStatus */
    return (ULONG)basic.UniqueProcessId;
}

static void take_requests(void);

static void do_fork(const REQUEST *request)
{
    volatile ULONGLONG on_stack = request->value;
    volatile ULONGLONG *where[MEMORY_KINDS];
    REPORT report;
    CREATED created;
    PVOID shared = NULL, block;
    SIZE_T size = 0;
    ULONG not_used;
    BYTE byte = 0;
    int i;

    if (NtMapViewOfSection(request->memory, THIS_PROCESS, &shared, 0, 0, NULL, &size, VIEW_SHARE, 0, PAGE_READWRITE) < 0)
        FAIL(2);
    where[STATIC_DATA] = &static_data;
    where[ON_STACK] = &on_stack;
    where[PAGES] = pages;
    where[ON_HEAP] = on_heap;
    where[SHARED] = shared;
    for (i = 0; i < MEMORY_KINDS; i++)
        *where[i] = request->value;
    for (i = 0; i < sizeof report; i++)
        ((volatile BYTE *)&report)[i] = 0;

    report.status = RtlCloneUserProcess(CLONE_SUSPENDED | CLONE_INHERIT_HANDLES, NULL, NULL, NULL, &created);

    if (report.status == IN_THE_NEW_PROCESS) {
        NtClose(request->write_down);
        NtClose(request->read_up);
        for (i = 0; i < MEMORY_KINDS; i++) {
            report.before[i] = *where[i];
            *where[i] ^= CHILD_MARK;
        }
        write_all(request->write_up, &byte, 1, 3);      /* the changes are made */
        read_all(request->read_down, &report.message, sizeof report.message, 4);
        wait_until_closed(request->read_down, 5);
        for (i = 0; i < MEMORY_KINDS; i++)
            report.after[i] = *where[i];
        block = RtlAllocateHeap(heap, 0, 100000);       /* the heap still works */
        if (!block || !RtlFreeHeap(heap, 0, block))
            FAIL(6);
        report.kind = FROM_CHILD;
        report.process_id = id_and_exit_code(THIS_PROCESS, &not_used);
        write_all(output, &report, sizeof report, 7);
        if (request->kind == FORK_AND_STAY)
            take_requests();
        if (request->kind == FORK_AND_LEAVE) {
            read_all(input, &report.message, sizeof report.message, 19);
            report.kind = FROM_ORPHAN;
            write_all(output, &report, sizeof report, 20);
            NtTerminateProcess(THIS_PROCESS, CODE_FROM(report.message));
        }
        NtTerminateProcess(THIS_PROCESS, request->exit_code);
    }

    /* Here the new process is suspended. The test resumes it after the first report, as the server of SUA does. */
    for (i = 0; i < MEMORY_KINDS; i++)
        *where[i] ^= PARENT_MARK;
    report.kind = FORKED;
    report.process_id = id_and_exit_code(THIS_PROCESS, &not_used);
    if (report.status >= 0) {
        report.subsystem = created.subsystem;
        report.process = created.process;
        report.thread = created.thread;
    }
    write_all(output, &report, sizeof report, 8);
    if (report.status < 0)
        FAIL(9);
    NtClose(request->read_down);
    NtClose(request->write_up);
    read_all(request->read_up, &byte, 1, 10);           /* the new process has made its changes */
    for (i = 0; i < MEMORY_KINDS; i++)
        report.after[i] = *where[i];
    write_all(request->write_down, &request->message, sizeof request->message, 11);
    if (request->kind == FORK_AND_LEAVE)
        NtTerminateProcess(THIS_PROCESS, 0);
    NtClose(request->write_down);
    wait_until_closed(request->read_up, 12);
    NtWaitForSingleObject(created.process, FALSE, NULL);
    id_and_exit_code(created.process, &report.child_exit_code);
    NtClose(request->read_up);
    NtClose(request->memory);
    NtClose(created.process);
    NtClose(created.thread);
    NtUnmapViewOfSection(THIS_PROCESS, shared);
    report.kind = FROM_PARENT;
    write_all(output, &report, sizeof report, 13);
}

static void take_requests(void)
{
    REQUEST request;

    for (;;) {
        read_all(input, &request, sizeof request, 14);
        if (request.kind == END)
            NtTerminateProcess(THIS_PROCESS, request.exit_code);
        do_fork(&request);
    }
}

void entry(void)
{
    const IMAGE_NT_HEADERS *header = (const IMAGE_NT_HEADERS *)((const char *)&__ImageBase + __ImageBase.e_lfanew);
    const UNICODE_STRING *command = &NtCurrentTeb()->ProcessEnvironmentBlock->ProcessParameters->CommandLine;
    static REPORT ready;
    PVOID base = NULL;
    SIZE_T size = 0x10000;
    ULONG not_used;

    if (command->Length < 34 * sizeof(WCHAR))
        FAIL(15);
    input = handle_from(command, 2);
    output = handle_from(command, 1);
    if (NtAllocateVirtualMemory(THIS_PROCESS, &base, 0, &size, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE) < 0)
        FAIL(16);
    pages = base;
    heap = RtlCreateHeap(HEAP_GROWABLE, NULL, 0, 0, NULL, NULL);
    if (!heap || (on_heap = RtlAllocateHeap(heap, 0, sizeof *on_heap)) == NULL)
        FAIL(17);
    ready.kind = READY;
    ready.process_id = id_and_exit_code(THIS_PROCESS, &not_used);
    ready.subsystem = header->OptionalHeader.Subsystem;
    ready.major = header->OptionalHeader.MajorSubsystemVersion;
    ready.minor = header->OptionalHeader.MinorSubsystemVersion;
    write_all(output, &ready, sizeof ready, 18);
    take_requests();
}
