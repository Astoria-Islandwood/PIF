/* One Windows program with three roles, each in its own process:
     test     starts the server and the launchers, and checks what they did
     server   waits at a named pipe and starts programs with subsystem 7
     launch   asks the server for one program and passes on its exit code
   All processes are in a job that ends with the test. */
#include <windows.h>
#include <winternl.h>
#include <bcrypt.h>
#include <stdio.h>
#include "handoff.h"

#define PROGRAM_LIMIT_MS 3000           /* the server ends a program after this time */
#define OUTPUT_LIMIT_MS 1000            /* after the end of the program, its output has to be closed within this time */
#define LAUNCHER_LIMIT_MS 10000
#define PIPE_BYTES 65536                /* more than any message, so writing never waits for the reader */
#define ROUNDS 20
#define STOPPED 1000                    /* exit code of a program that the server ended */

/* Exit codes of the launcher for its own failures. A program of this test ends with 1 to 0x1FF. */
enum { NO_SERVER = 1001, NOT_STARTED, NO_REPLY, WRONG_REPLY, WRONG_OUTPUT };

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

NTSYSAPI NTSTATUS NTAPI RtlCreateProcessParameters(PVOID *parameters, PUNICODE_STRING image, PUNICODE_STRING dll_path,
    PUNICODE_STRING directory, PUNICODE_STRING command, PVOID environment, PUNICODE_STRING title, PUNICODE_STRING desktop,
    PUNICODE_STRING shell, PUNICODE_STRING runtime);
NTSYSAPI NTSTATUS NTAPI RtlDestroyProcessParameters(PVOID parameters);
NTSYSAPI NTSTATUS NTAPI RtlCreateUserProcess(PUNICODE_STRING image, ULONG not_used, PVOID parameters, PVOID process_security,
    PVOID thread_security, HANDLE parent, BOOLEAN inherit, HANDLE debug, HANDLE token, CREATED *created);

static __declspec(noreturn) void die(const char *what)
{
    printf("%s failed: %lu\n", what, GetLastError());
    ExitProcess(2);
}

/* ---- server ---- */

/* Creates the process, suspended. It inherits the two handles that are marked for it, and names them at the end of its command. */
static NTSTATUS create_program(const WCHAR *path, HANDLE input, HANDLE output, CREATED *created)
{
    WCHAR native[MAX_PATH + 8], line[MAX_PATH + 64];
    UNICODE_STRING image, dos_image, command;
    PVOID parameters;
    NTSTATUS status;

    swprintf_s(native, ARRAYSIZE(native), L"\\??\\%ls", path);
    swprintf_s(line, ARRAYSIZE(line), L"\"%ls\" %016llx %016llx", path, (ULONGLONG)(ULONG_PTR)input, (ULONGLONG)(ULONG_PTR)output);
    RtlInitUnicodeString(&image, native);
    RtlInitUnicodeString(&dos_image, path);
    RtlInitUnicodeString(&command, line);
    status = RtlCreateProcessParameters(&parameters, &dos_image, NULL, NULL, &command, NULL, NULL, NULL, NULL, NULL);
    if (status >= 0) {
        status = RtlCreateUserProcess(&image, 0, parameters, NULL, NULL, NULL, TRUE, NULL, NULL, created);
        RtlDestroyProcessParameters(parameters);
    }
    return status;
}

/* Gives the launcher a writing end too. It stands for another process that still has the output of a program after its end.
   It is closed when the launcher ends. */
static void copy_to_launcher(HANDLE pipe, HANDLE output)
{
    HANDLE launcher, copy;
    ULONG process_id;

    if (!GetNamedPipeClientProcessId(pipe, &process_id) || !(launcher = OpenProcess(PROCESS_DUP_HANDLE, FALSE, process_id)) ||
        !DuplicateHandle(GetCurrentProcess(), output, launcher, &copy, 0, FALSE, DUPLICATE_SAME_ACCESS))
        die("server: copy for the launcher");
    CloseHandle(launcher);
}

/* Reads until every writing end is closed. A complete reply is not enough, and neither is any other error. */
static DWORD read_output(HANDLE from_output, ANSWER *answer)
{
    ULONGLONG end = GetTickCount64() + OUTPUT_LIMIT_MS;
    DWORD waiting, bytes;

    for (;;) {
        if (!PeekNamedPipe(from_output, NULL, 0, NULL, &waiting, NULL))
            return GetLastError() == ERROR_BROKEN_PIPE ? OUTPUT_CLOSED : OUTPUT_UNREADABLE;
        if (waiting > sizeof answer->reply - answer->length)
            return OUTPUT_TOO_LONG;
        if (waiting > 0) {
            if (!ReadFile(from_output, (BYTE *)&answer->reply + answer->length, waiting, &bytes, NULL))
                return OUTPUT_UNREADABLE;
            answer->length += bytes;
        } else if (GetTickCount64() >= end) {
            return OUTPUT_STILL_OPEN;
        } else {
            Sleep(1);
        }
    }
}

static void run_program(HANDLE pipe, const REQUEST *request, ANSWER *answer)
{
    HANDLE input, to_input, output, from_output;
    CREATED created = { 0 };
    DWORD bytes;

    /* The server has one thread, so no other process can be started while the two ends can be inherited. */
    if (!CreatePipe(&input, &to_input, NULL, PIPE_BYTES) || !CreatePipe(&from_output, &output, NULL, PIPE_BYTES) ||
        !SetHandleInformation(input, HANDLE_FLAG_INHERIT, HANDLE_FLAG_INHERIT) ||
        !SetHandleInformation(output, HANDLE_FLAG_INHERIT, HANDLE_FLAG_INHERIT))
        die("server: pipes");
    if (request->hold)
        copy_to_launcher(pipe, output);
    answer->status = create_program(request->path, input, output, &created);
    CloseHandle(input);
    CloseHandle(output);
    if (answer->status >= 0) {
        answer->subsystem = created.subsystem;
        answer->process_id = GetProcessId(created.process);
        if (!WriteFile(to_input, request->message, request->length, &bytes, NULL) || bytes != request->length)
            die("server: message");
    }
    CloseHandle(to_input);
    if (answer->status >= 0) {
        ResumeThread(created.thread);
        if (WaitForSingleObject(created.process, PROGRAM_LIMIT_MS) != WAIT_OBJECT_0) {
            answer->stopped = 1;
            TerminateProcess(created.process, STOPPED);
            WaitForSingleObject(created.process, INFINITE);
        }
        GetExitCodeProcess(created.process, &answer->exit_code);
        answer->output = read_output(from_output, answer);
        CloseHandle(created.thread);
        CloseHandle(created.process);
    }
    CloseHandle(from_output);
}

static int server(const WCHAR *pipe_name, const WCHAR *ready_name)
{
    static REQUEST request;
    static ANSWER answer;
    DWORD bytes;
    HANDLE one_end, other_end, ready, pipe = CreateNamedPipeW(pipe_name, PIPE_ACCESS_DUPLEX | FILE_FLAG_FIRST_PIPE_INSTANCE,
        PIPE_TYPE_MESSAGE | PIPE_READMODE_MESSAGE | PIPE_REJECT_REMOTE_CLIENTS, 1, sizeof answer, sizeof request, 0, NULL);

    if (pipe == INVALID_HANDLE_VALUE)
        die("server: named pipe");
    /* The test counts the handles of the server from here on. Windows keeps one handle after the first pipe that a process makes, so
       that has to be over. The handle of the event stays open, because the test may count at any time after SetEvent. */
    if (!CreatePipe(&one_end, &other_end, NULL, PIPE_BYTES))
        die("server: first pipe");
    CloseHandle(one_end);
    CloseHandle(other_end);
    ready = OpenEventW(EVENT_MODIFY_STATE, FALSE, ready_name);
    if (!ready || !SetEvent(ready))
        die("server: ready");
    for (;;) {
        if (!ConnectNamedPipe(pipe, NULL) && GetLastError() != ERROR_PIPE_CONNECTED)
            die("server: connection");
        memset(&answer, 0, sizeof answer);
        if (ReadFile(pipe, &request, sizeof request, &bytes, NULL) && bytes == sizeof request &&
            request.length > 0 && request.length < MESSAGE_MAX && request.path[MAX_PATH - 1] == 0) {
            if (request.path[0] == 0)
                return 0;
            run_program(pipe, &request, &answer);
            if (WriteFile(pipe, &answer, sizeof answer, &bytes, NULL))
                FlushFileBuffers(pipe);
        }
        DisconnectNamedPipe(pipe);
    }
}

/* ---- launcher ---- */

/* The message comes as hexadecimal digits. With the mode "quiet", only a failure prints something. "hold" is explained in handoff.h. */
static int launch(const WCHAR *pipe_name, const WCHAR *path, const WCHAR *mode, const WCHAR *digits)
{
    static const char *const ends[] = { "NOT CHECKED", "closed", "still open", "too long", "unreadable" };
    static REQUEST request;
    static ANSWER answer;
    const WCHAR *name = wcsrchr(path, L'\\') + 1;
    const REPLY *reply = &answer.reply;
    BOOL same_process, same_message;
    DWORD bytes, value;

    wcscpy_s(request.path, MAX_PATH, path);
    request.hold = !wcscmp(mode, L"hold");
    for (request.length = 0; swscanf_s(digits + 2 * request.length, L"%2x", &value) == 1; request.length++)
        request.message[request.length] = (BYTE)value;
    if (!CallNamedPipeW(pipe_name, &request, sizeof request, &answer, sizeof answer, &bytes, 5000) || bytes != sizeof answer) {
        printf("%ls: no answer from the server, error %lu\n", name, GetLastError());
        return NO_SERVER;
    }
    if (answer.status < 0) {
        printf("%ls: not started, status 0x%lX\n", name, (ULONG)answer.status);
        return NOT_STARTED;
    }
    if (answer.length < REPLY_HEAD) {
        printf("%ls: Windows says subsystem %lu, %s, exit code %lu, %lu bytes from the program, output %s\n", name,
            answer.subsystem, answer.stopped ? "stopped by the server" : "ended by itself", answer.exit_code, answer.length, ends[answer.output]);
        return answer.output == OUTPUT_CLOSED ? NO_REPLY : WRONG_OUTPUT;
    }
    same_process = reply->process_id == answer.process_id;
    same_message = answer.length == REPLY_HEAD + request.length && !memcmp(reply->message, request.message, request.length);
    if (wcscmp(mode, L"quiet") || answer.subsystem != 7 || reply->subsystem != 7 || !same_process || !same_message ||
        answer.output != OUTPUT_CLOSED)
        printf("%ls: Windows says subsystem %lu. The program says subsystem %lu, version %lu.%lu, %s process, %s message, output %s\n",
            name, answer.subsystem, reply->subsystem, reply->major, reply->minor, same_process ? "same" : "OTHER",
            same_message ? "same" : "OTHER", ends[answer.output]);
    if (answer.output != OUTPUT_CLOSED)
        return WRONG_OUTPUT;
    return same_process && same_message ? (int)answer.exit_code : WRONG_REPLY;
}

/* ---- test ---- */

static WCHAR self[MAX_PATH], pipe_name[64];
static HANDLE server_process;
static DWORD server_handles, launches, unchanged;       /* handles of the server before the first launch, and launches that left it so */

/* Starts this program again in another role. Only the standard output is passed on to a launcher. */
static HANDLE start_role(const WCHAR *arguments, BOOL output)
{
    static WCHAR line[2 * MAX_PATH + 2 * MESSAGE_MAX + 100];
    STARTUPINFOW start = { sizeof start };
    PROCESS_INFORMATION info;

    if (output) {
        start.dwFlags = STARTF_USESTDHANDLES;
        start.hStdOutput = GetStdHandle(STD_OUTPUT_HANDLE);
        SetHandleInformation(start.hStdOutput, HANDLE_FLAG_INHERIT, HANDLE_FLAG_INHERIT);
    }
    swprintf_s(line, ARRAYSIZE(line), L"\"%ls\" %ls", self, arguments);
    if (!CreateProcessW(self, line, NULL, NULL, output, DETACHED_PROCESS, NULL, NULL, &start, &info))
        die("test: start");
    CloseHandle(info.hThread);
    return info.hProcess;
}

static DWORD handles_of(HANDLE process)
{
    DWORD count;

    if (!GetProcessHandleCount(process, &count))
        die("test: handle count");
    return count;
}

/* Runs one launcher with a new random message. TRUE if it returned the exit code that belongs to the message. */
static BOOL one_launch(const WCHAR *program, DWORD length, const WCHAR *mode)
{
    static WCHAR arguments[MAX_PATH + 2 * MESSAGE_MAX + 100];
    BYTE message[MESSAGE_MAX];
    WCHAR *end;
    HANDLE launcher;
    DWORD i, code = 0;

    if (BCryptGenRandom(NULL, message, length, BCRYPT_USE_SYSTEM_PREFERRED_RNG) < 0)
        die("test: random message");
    if (message[0] == 0)
        message[0] = 1;                 /* an exit code of 0 would say too little */
    end = arguments + swprintf_s(arguments, ARRAYSIZE(arguments), L"launch %ls \"%.*ls%ls.exe\" %ls ", pipe_name,
        (int)(wcsrchr(self, L'\\') + 1 - self), self, program, mode);
    for (i = 0; i < length; i++)
        end += swprintf_s(end, arguments + ARRAYSIZE(arguments) - end, L"%02x", message[i]);
    launcher = start_role(arguments, TRUE);
    if (WaitForSingleObject(launcher, LAUNCHER_LIMIT_MS) != WAIT_OBJECT_0) {
        printf("%ls: launcher did not end\n", program);
        ExitProcess(1);
    }
    GetExitCodeProcess(launcher, &code);
    CloseHandle(launcher);
    /* The server closes everything before it answers, so its number is steady when the launcher has ended. */
    launches++;
    unchanged += handles_of(server_process) == server_handles;
    if (wcscmp(mode, L"quiet") && code == message[0])
        printf("%ls: launcher returned the exit code of the program\n", program);
    else if (code != message[0])
        printf("%ls: launcher returned %lu\n", program, code);
    return code == message[0];
}

static int test(void)
{
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits = { 0 };
    JOBOBJECT_BASIC_ACCOUNTING_INFORMATION in_job;
    static REQUEST stop = { .length = 1 };
    static ANSWER answer;
    HANDLE job = CreateJobObjectW(NULL, NULL), wait_for[2];
    WCHAR arguments[150], ready_name[64];
    ULONGLONG number;
    DWORD i, right = 0, bytes, code = 0;

    limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE | JOB_OBJECT_LIMIT_ACTIVE_PROCESS;
    limits.BasicLimitInformation.ActiveProcessLimit = 4;
    if (!job || !SetInformationJobObject(job, JobObjectExtendedLimitInformation, &limits, sizeof limits) ||
        !AssignProcessToJobObject(job, GetCurrentProcess()))
        die("test: job");
    if (BCryptGenRandom(NULL, (BYTE *)&number, sizeof number, BCRYPT_USE_SYSTEM_PREFERRED_RNG) < 0)
        die("test: random name");
    swprintf_s(pipe_name, ARRAYSIZE(pipe_name), L"\\\\.\\pipe\\pif-test-%016llx", number);
    swprintf_s(ready_name, ARRAYSIZE(ready_name), L"Local\\pif-test-%016llx", number);
    wait_for[0] = CreateEventW(NULL, TRUE, FALSE, ready_name);
    if (!wait_for[0])
        die("test: event");
    swprintf_s(arguments, ARRAYSIZE(arguments), L"server %ls %ls", pipe_name, ready_name);
    wait_for[1] = server_process = start_role(arguments, FALSE);
    if (WaitForMultipleObjects(2, wait_for, FALSE, 10000) != WAIT_OBJECT_0)
        die("test: server");
    server_handles = handles_of(server_process);

    one_launch(L"posix", 32, L"show");
    for (i = 0; i < ROUNDS; i++)
        right += one_launch(L"posix", 1 + i * 50, L"quiet");
    printf("%u rounds with new messages of 1 to %u bytes: %lu right\n", ROUNDS, 1 + (ROUNDS - 1) * 50, right);
    one_launch(L"missing", 32, L"show");
    one_launch(L"silent", 32, L"show");
    one_launch(L"endless", 32, L"show");
    one_launch(L"wordy", 32, L"show");
    one_launch(L"posix", 32, L"hold");
    one_launch(L"posix", 32, L"show");
    printf("server: as many handles as before the first launch after %lu of %lu launches, %ld more at the end\n", unchanged, launches,
        (long)(handles_of(server_process) - server_handles));

    CallNamedPipeW(pipe_name, &stop, sizeof stop, &answer, sizeof answer, &bytes, 5000);
    if (WaitForSingleObject(server_process, 5000) != WAIT_OBJECT_0)
        die("test: end of the server");
    GetExitCodeProcess(server_process, &code);
    CloseHandle(server_process);
    if (!QueryInformationJobObject(job, JobObjectBasicAccountingInformation, &in_job, sizeof in_job, NULL))
        die("test: job query");
    printf("server: ended with %lu\n", code);
    printf("%lu processes created, %lu left besides the test\n", in_job.TotalProcesses - 1, in_job.ActiveProcesses - 1);
    printf("done\n");
    return 0;
}

int wmain(int count, WCHAR **argument)
{
    setvbuf(stdout, NULL, _IONBF, 0);
    /* No message boxes, neither here nor in the processes started from here. */
    SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX | SEM_NOOPENFILEERRORBOX);
    if (!GetModuleFileNameW(NULL, self, MAX_PATH))
        return 2;
    if (count == 4 && !wcscmp(argument[1], L"server"))
        return server(argument[2], argument[3]);
    if (count == 6 && !wcscmp(argument[1], L"launch"))
        return launch(argument[2], argument[3], argument[4], argument[5]);
    return count == 1 ? test() : 2;
}
