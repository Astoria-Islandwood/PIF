/* The program with subsystem 7. It uses only ntdll.dll and no C runtime.
   It reads its input to the end, writes a REPLY with the same message, and ends with the first byte of the message as exit code.
   With "silent" defined, it ends with 99 and touches neither pipe. With "endless", it never ends.
   With "wordy", it writes more than a REPLY can hold, and ends with 98. */
#include <windows.h>
#include <winternl.h>
#include "handoff.h"

extern IMAGE_DOS_HEADER __ImageBase;

/* Windows wants a cookie, because the linker writes subsystem version 19.90. See ../subsystem7-launch. */
UINT_PTR __security_cookie = 0x00002B992DDFA232;
const IMAGE_LOAD_CONFIG_DIRECTORY64 _load_config_used = {
    .Size = sizeof(IMAGE_LOAD_CONFIG_DIRECTORY64),
    .SecurityCookie = (ULONGLONG)&__security_cookie
};

/* Documented for drivers as ZwReadFile, ZwWriteFile and ZwTerminateProcess. */
NTSYSAPI NTSTATUS NTAPI NtReadFile(HANDLE file, HANDLE event, PIO_APC_ROUTINE apc, PVOID context, PIO_STATUS_BLOCK status,
    PVOID buffer, ULONG length, PLARGE_INTEGER offset, PULONG key);
NTSYSAPI NTSTATUS NTAPI NtWriteFile(HANDLE file, HANDLE event, PIO_APC_ROUTINE apc, PVOID context, PIO_STATUS_BLOCK status,
    PVOID buffer, ULONG length, PLARGE_INTEGER offset, PULONG key);
NTSYSAPI NTSTATUS NTAPI NtTerminateProcess(HANDLE process, NTSTATUS status);

#define THIS_PROCESS ((HANDLE)(LONG_PTR)-1)
#define PIPE_WAS_CLOSED ((NTSTATUS)0xC000014B)

/* Exit codes above 255 are failures of the program itself. */
#define FAIL(code) NtTerminateProcess(THIS_PROCESS, 0x100 + (code))

static REPLY reply;
#ifdef wordy
static BYTE too_much[sizeof(REPLY) + 1];
#endif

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

void entry(void)
{
    const IMAGE_NT_HEADERS *header = (const IMAGE_NT_HEADERS *)((const char *)&__ImageBase + __ImageBase.e_lfanew);
    const UNICODE_STRING *command = &NtCurrentTeb()->ProcessEnvironmentBlock->ProcessParameters->CommandLine;
    HANDLE input, output;
    PROCESS_BASIC_INFORMATION self;
    IO_STATUS_BLOCK io;
    NTSTATUS status;
    ULONG length = 0;

#ifdef silent
    NtTerminateProcess(THIS_PROCESS, 99);
#endif
#ifdef endless
    while (*(volatile ULONG *)&length == 0)
        YieldProcessor();
#endif
    if (command->Length < 34 * sizeof(WCHAR))
        FAIL(1);
    input = handle_from(command, 2);
    output = handle_from(command, 1);

    /* Only a closed pipe is a good end of the input. It shows that no writing end was left open anywhere. */
    while ((status = NtReadFile(input, NULL, NULL, NULL, &io, reply.message + length, MESSAGE_MAX - length, NULL, NULL)) >= 0) {
        length += (ULONG)io.Information;
        if (length == MESSAGE_MAX)
            FAIL(2);
    }
    if (status != PIPE_WAS_CLOSED || length == 0)
        FAIL(3);
    if (NtQueryInformationProcess(THIS_PROCESS, ProcessBasicInformation, &self, sizeof self, NULL) < 0)
        FAIL(4);
    reply.subsystem = header->OptionalHeader.Subsystem;
    reply.major = header->OptionalHeader.MajorSubsystemVersion;
    reply.minor = header->OptionalHeader.MinorSubsystemVersion;
    reply.process_id = (DWORD)self.UniqueProcessId;
#ifdef wordy
    NtWriteFile(output, NULL, NULL, NULL, &io, too_much, sizeof too_much, NULL, NULL);
    NtTerminateProcess(THIS_PROCESS, 98);
#endif
    if (NtWriteFile(output, NULL, NULL, NULL, &io, &reply, REPLY_HEAD + length, NULL, NULL) < 0 ||
        io.Information != REPLY_HEAD + length)
        FAIL(5);
    NtTerminateProcess(THIS_PROCESS, reply.message[0]);
}
