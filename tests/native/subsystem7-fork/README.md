# Can a program with subsystem 7 fork on Windows 11?

A tiny program with subsystem 7 copies itself with `RtlCloneUserProcess`, the call that [SUA uses for `fork`](../../../docs/research/interix/PROCESS-MODEL.md#fork).
Both processes go on after the call, each with its own memory, and exchange data through inherited pipes.

**This is a test, not a part of PIF.** It shows what one build of Windows does. It is not an implementation of `fork`. The
[study](../../../docs/research/windows11/SUBSYSTEM-ENTRY.md#tested-fork) explains the results.

**State:** passed on the Windows 11 host, build 26300, x64, on 2026-12-31.

## Parts

| File | Kind of program | Role in SUA |
| --- | --- | --- |
| `forktest.c` | Windows | The server: it resumes each new process and sees its exit code. It also checks everything |
| `program.c` | **Subsystem 7, only `ntdll.dll`** | A SUA program that calls `fork` |

As in SUA, the new process starts suspended and inherits the handles, and another process resumes it.

## What a pass shows

| Statement | How the test sees it |
| --- | --- |
| The call returns in both processes | 0 in the parent. In the child 0x129, which `ntstatus.h` calls `STATUS_PROCESS_CLONED` |
| The child is a real process | It has its own process number. Windows names the caller as its parent, and says subsystem 7 |
| The child has the memory of the parent | It finds a random number that the parent wrote before the call: in static data, on the stack, in pages and on a heap |
| Later changes stay separate | Both change the number, and each reads it again after both changes. Each sees only its own |
| The test can tell shared memory from separate memory | One block is shared on purpose. There, both see both changes |
| Both can use inherited pipes | The parent sends a random message to the child. Both report through the same pipe |
| The end of a pipe is seen | Each closes its unused ends, and then reads until Windows says that the pipe is closed |
| The exit code reaches parent and test | It depends on the message |
| It works repeatedly | 19 more forks by the same program. After each, it has as many handles as before the first |
| The child can fork too | Three generations |
| The child can go on without its parent | The test first sees that the parent has ended and that the child is still running. Only then it sends a new random number. The child returns it and ends with an exit code from it |

The program only reports the numbers that it found. The test compares them.

## Where the expected values come from

`expected.txt` was written before the first run, and the first complete run passed.

The first review found that the last case proved too little. The child went on when the parent closed its pipe, so a parent that ended after the child also passed.
The lines for the present form were again written down before its first run, and it passed.

## Run

```powershell
.\Invoke-ForkTest.ps1 -WorkDirectory $env:TEMP\pif-fork
```

It needs Visual Studio 2026 with the C++ tools and a Windows SDK. Administrator rights are not needed. Only `PASSED` and exit code 0 are a pass. The test
changes no setting, touches only processes that it created, and opens no window. All of them are in a job that ends with the test.

### Check of the test itself

```powershell
.\Test-ForkRunner.ps1 -WorkDirectory $env:TEMP\pif-fork-runner
```

This needs PowerShell 7 and takes about a minute. It runs the test unchanged and in thirteen broken copies. Each has to fail for the right reason:

- pages that both processes share, or a child that changes nothing;
- a pipe that the child does not inherit, another message, or another exit code;
- a child that is not suspended;
- a parent that waits for the child, a child that ends first, or a child without a parent that returns another number;
- a handle that stays open, a wrong parent, subsystem 1 in place of 7, or a missing line in `expected.txt`.

## Limits

- One computer, one build, x64 only.
- **The program has one thread and uses only `ntdll.dll`.** Other threads, locks that they hold, a C library, and other DLLs were not tested.
- No server keeps a record of the processes. The connection of a child to a server, its process number in POSIX, and signals are not part of this test.
- Files, their shared position, and handles that must not be inherited were not tested.
- The program is built with `/GS-`, and without control-flow protection or support for shadow stacks.
- `RtlCloneUserProcess` is not documented for this use. Its form was read in the code of this build and can change.
