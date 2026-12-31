# Can a Windows program exchange data with a POSIX program through a server?

A launcher, a test server and a program with subsystem 7 work together, each in its own process. The launcher sends a new random message. The
server starts the program and passes the message on. The program returns it, and the launcher ends with the program's exit code.

**This is a test, not a part of PIF.** The messages and the server are not a proposal for a design. The server is not registered as a
subsystem, and the caller has to use the launcher. The [study](../../../docs/research/windows11/SUBSYSTEM-ENTRY.md#tested-handoff) explains the
results.

**State:** passed on the Windows 11 host, build 26300, x64, on 2026-12-31.

## Roles

| Role | File | Kind of program | Role in SUA |
| --- | --- | --- | --- |
| Test | `handoff.c` | Windows | None. It starts the server and the launchers, and checks them |
| Server | `handoff.c` | Windows | `psxss.exe` |
| Launcher | `handoff.c` | Windows | `posix.exe` |
| Program | `child.c` | **Subsystem 7, only `ntdll.dll`** | A SUA program |

The launcher is not related to the server. It knows only the name of a named pipe, which is random in each run.

## What a pass shows

| Statement | How the test sees it |
| --- | --- |
| The program is a POSIX image | Windows and the program itself both say subsystem 7 |
| The answer comes from the process that the server started | The program reports its own process number, and it is the one that the server got |
| The message went both ways | 32 new random bytes come back unchanged. 20 more rounds use 1 to 951 bytes |
| The exit code reaches the caller | It depends on the message. The launcher ends with the same code |
| No writing end of a pipe stays open | The program and the server both read until Windows says that the pipe is closed. No other end counts as good |
| The server notices a bad end of the output | One program writes too much. In one launch, another process keeps a writing end open although the reply is complete |
| The server returns to its first number of handles | The test counts them when the server is ready, before the first launch, and again after each of the 27 launches |
| The server survives failures | A missing program, one that writes nothing, one that never ends, and the two cases above. After them, a normal start still works |
| No process is left | The job of the test counts them |

## Where the expected values come from

They were written down before the first complete run, and it passed. Then the exit code was added to the lines about a program that writes nothing. Without it,
a crash would have looked like a normal end.

The first review found two gaps: a handle that stayed open at the first launch was not noticed, and every failed read counted as a closed pipe. The lines for
the present form were again written down before its first run, and it passed.

Before the server is ready, it makes one pipe and closes it. A separate measurement showed why: Windows keeps one handle open after the first pipe
that a process makes. Later pipes and the start of a program left none (OBSERVED on this build).

## Run

```powershell
.\Invoke-HandoffTest.ps1 -WorkDirectory $env:TEMP\pif-handoff
```

It needs Visual Studio 2026 with the C++ tools and a Windows SDK. Administrator rights are not needed. Only `PASSED` and exit code 0 are a pass. The test
changes no setting, touches only processes that it created, and opens no window.

### Check of the test itself

```powershell
.\Test-HandoffRunner.ps1 -WorkDirectory $env:TEMP\pif-handoff-runner
```

This needs PowerShell 7 and takes about a minute. It runs the test unchanged and in twelve broken copies. Each has to fail for the right reason:

- another message, another exit code, an answer from another process, or subsystem 1 in place of 7;
- a handle that stays open at every launch, or only at the first;
- an input or an output that stays open;
- a server that stops after the first read, and either says so or claims that the pipe was closed;
- a read that fails for another reason;
- a missing line in `expected.txt`.

## Limits

- One computer, one build, x64 only. One user, without administrator rights. The server and the program run with the same rights.
- One launch at a time. A launcher that ends early, and several launchers at once, were not tested.
- Messages are smaller than the buffer of a pipe, and the server passes output on only after the program ended. So this is not a terminal.
- The number of handles is compared, not which handles they are. One that is closed by mistake could hide one that stays open.
- The server marks two handles for the program. That the program gets no other handle was not checked.
- The native calls are not documented. See [`subsystem7-launch`](../subsystem7-launch/README.md#limits).
