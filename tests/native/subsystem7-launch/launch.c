/* Starts the programs built from child.c in two ways and prints what happens, one line for each start.
   It touches only processes that it created. Every one is in a job that ends with this program. */
#include <windows.h>
#include <winternl.h>
#include <stdio.h>

#define LIMIT_MS 5000

/* What RtlCreateUserProcess fills in. Only the fields used here have names. The size, the handles and the start of the image
   information were checked in the ntdll.dll of build 26300, the place of the subsystem number in its kernel. */
typedef struct {
    ULONG length;
    HANDLE process;
    HANDLE thread;
    BYTE not_used[16 + 32];
    ULONG subsystem;
    BYTE rest[28];
} CREATED;
C_ASSERT(sizeof(CREATED) == 104);
C_ASSERT(FIELD_OFFSET(CREATED, subsystem) == 40 + 32);

/* Undocumented exports of ntdll.dll. The number of arguments was checked in build 26300. */
NTSYSAPI NTSTATUS NTAPI RtlCreateProcessParameters(PVOID *parameters, PUNICODE_STRING image, PUNICODE_STRING dll_path,
    PUNICODE_STRING directory, PUNICODE_STRING command, PVOID environment, PUNICODE_STRING title, PUNICODE_STRING desktop,
    PUNICODE_STRING shell, PUNICODE_STRING runtime);
NTSYSAPI NTSTATUS NTAPI RtlDestroyProcessParameters(PVOID parameters);
NTSYSAPI NTSTATUS NTAPI RtlCreateUserProcess(PUNICODE_STRING image, ULONG not_used, PVOID parameters, PVOID process_security,
    PVOID thread_security, HANDLE parent, BOOLEAN inherit, HANDLE debug, HANDLE token, CREATED *created);

static HANDLE job;

/* How many processes were ever created in the job. A child belongs to it from its creation on. */
static DWORD created_so_far(void)
{
    JOBOBJECT_BASIC_ACCOUNTING_INFORMATION info;

    if (!QueryInformationJobObject(job, JobObjectBasicAccountingInformation, &info, sizeof info, NULL)) {
        printf("job query failed: %lu\n", GetLastError());
        exit(2);
    }
    return info.TotalProcesses;
}

static void finish(HANDLE process, HANDLE thread)
{
    DWORD code = 0;

    if (ResumeThread(thread) != 1) {
        printf("not suspended once\n");
        TerminateProcess(process, 1);
    } else if (WaitForSingleObject(process, LIMIT_MS) != WAIT_OBJECT_0) {
        printf("no end after %u ms\n", LIMIT_MS);
        TerminateProcess(process, 1);
    } else if (!GetExitCodeProcess(process, &code)) {
        printf("no exit code: %lu\n", GetLastError());
    } else {
        printf("exit code 0x%lX\n", code);
    }
    CloseHandle(thread);
    CloseHandle(process);
}

static void by_create_process(const wchar_t *name, const wchar_t *path)
{
    STARTUPINFOW start = { sizeof start };
    PROCESS_INFORMATION info;
    DWORD before = created_so_far(), error = 0;

    if (!CreateProcessW(path, NULL, NULL, NULL, FALSE, CREATE_SUSPENDED | DETACHED_PROCESS, NULL, NULL, &start, &info))
        error = GetLastError();
    printf("%ls, CreateProcess: %lu created, ", name, created_so_far() - before);
    if (error)
        printf("error %lu\n", error);
    else
        finish(info.hProcess, info.hThread);
}

static void by_native_call(const wchar_t *name, wchar_t *path)
{
    wchar_t native[MAX_PATH + 8];
    UNICODE_STRING image, dos_image;
    PVOID parameters = NULL;
    CREATED created = { 0 };
    DWORD before = created_so_far();
    NTSTATUS status;

    swprintf_s(native, ARRAYSIZE(native), L"\\??\\%ls", path);
    RtlInitUnicodeString(&image, native);
    RtlInitUnicodeString(&dos_image, path);
    status = RtlCreateProcessParameters(&parameters, &dos_image, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL);
    if (status >= 0) {
        /* No console, as with DETACHED_PROCESS. Without this, Windows opens a terminal for the console program. The first of
           the reserved fields holds the console, and -1 stands for none (checked in the KernelBase.dll of build 26300). */
        ((PRTL_USER_PROCESS_PARAMETERS)parameters)->Reserved2[0] = (PVOID)(LONG_PTR)-1;
        status = RtlCreateUserProcess(&image, 0, parameters, NULL, NULL, NULL, FALSE, NULL, NULL, &created);
        RtlDestroyProcessParameters(parameters);
    }
    printf("%ls, native call: %lu created, ", name, created_so_far() - before);
    if (status < 0) {
        printf("status 0x%lX\n", (ULONG)status);
    } else {
        printf("subsystem %lu, ", created.subsystem);
        finish(created.process, created.thread);
    }
}

int main(void)
{
    static const wchar_t *const names[] = { L"console", L"console-10.0", L"native", L"posix", L"posix-6.2", L"posix-6.2-empty",
        L"posix-6.2-cookie", L"posix-6.3", L"posix-6.3-empty", L"posix-6.3-cookie",
        L"posix-default", L"posix-default-cookie", L"missing" };
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits = { 0 };
    wchar_t path[MAX_PATH], *end;
    int i;

    setvbuf(stdout, NULL, _IONBF, 0);
    /* No message boxes, neither here nor in the children. */
    SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX | SEM_NOOPENFILEERRORBOX);
    job = CreateJobObjectW(NULL, NULL);
    limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE | JOB_OBJECT_LIMIT_ACTIVE_PROCESS;
    limits.BasicLimitInformation.ActiveProcessLimit = 3;
    if (!job || !SetInformationJobObject(job, JobObjectExtendedLimitInformation, &limits, sizeof limits) ||
        !AssignProcessToJobObject(job, GetCurrentProcess()) || !GetModuleFileNameW(NULL, path, MAX_PATH)) {
        printf("setup failed: %lu\n", GetLastError());
        return 2;
    }
    end = wcsrchr(path, L'\\') + 1;
    for (i = 0; i < (int)ARRAYSIZE(names); i++) {
        if (swprintf_s(end, path + MAX_PATH - end, L"%ls.exe", names[i]) < 0)
            return 2;
        by_create_process(names[i], path);
        by_native_call(names[i], path);
    }
    printf("done\n");
    return 0;
}
