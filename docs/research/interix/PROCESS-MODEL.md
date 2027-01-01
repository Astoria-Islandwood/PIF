# Process model of SUA

M1 study. It answers how a program talks to the subsystem server (Q8), how `fork()` works (Q12), and how [signals](#signals),
[`exec`](#exec), [exit and wait](#exit-and-wait), and [sessions and terminals](#sessions-and-terminals) work, and what happens at a
[launch from Windows](#launch-from-windows).

**Q8.** Programs use classic LPC ports and share one memory section each with the server. The Windows 8 kernel implements these ports as
ALPC ports. The two session managers call ALPC directly.

**Q12.** Yes. `fork()` calls `RtlCloneUserProcess`, between two requests to the server. `vfork()` creates no NT process.

**In one sentence.** The server decides everything about signals, process IDs, parents and sessions, and NT only provides
processes, threads and exit codes.

## Sources

| Source | Detail |
| --- | --- |
| Static | `psxdll.dll` and `psxss.exe` for x64, read at both ends with IDA Pro 9.1. The x86 client was not read. [Hashes](COMPONENTS.md#sha-256) |
| Dynamic | [`tests/compat/sua-fork`](../../../tests/compat/sua-fork/README.md) on the reference VM, 2026-12-29: `failures=0` on x64 and x86, from inside programs and from outside. Corrected after [Codex's review](../../reviews/M1-RESPONSE.md#step-2-messages-and-fork) |
| Dynamic | [`tests/compat/sua-process-life`](../../../tests/compat/sua-process-life/README.md) on the reference VM, 2026-12-31: `failures=0` on x64 and x86, for signals, `exec`, exit and sessions |
| Dynamic | [`tests/compat/sua-launch`](../../../tests/compat/sua-launch/README.md) on the reference VM, 2026-12-31: `failures=0` on x64 and x86, for the start from Windows |

"Static" means OBSERVED in the code of this one build. "Tested" means that a program or the outside view showed it too.

## Messages between a program and the server

```mermaid
sequenceDiagram
    participant P as Program (psxdll.dll)
    participant S as psxss.exe
    P->>P: create a section of 128 KiB, map it, make a heap in it
    P->>S: connect to \PSXSS\ApiPort, passing the section handle.<br/>The server must run as SYSTEM, if ntdll.dll can check it
    S->>S: find or create the process record, duplicate and map the section
    S-->>P: accept. The reply holds the process and thread state
    loop each call that needs the server
        P->>S: request (up to 280 bytes)
        S->>S: any worker thread takes it and runs the operation
        S-->>P: reply in the same message: result, errno, pending signal
        P->>P: run the signal handler, if one is pending
    end
```

| Property | Finding | Evidence |
| --- | --- | --- |
| Named ports | `ApiPort` for programs, `TTYPORT` and `RUNPORT` for the session managers, `DBGMSGPORT` for debuggers, `SbApiPort` for the Session Manager, all below `\PSXSS` | Static. Their existence and the object type `ALPC Port` are tested: a missing port fails the job |
| Connecting | The client looks up `NtSecureConnectPort` in `ntdll.dll` when it starts. **Only if that fails, it uses `NtConnectPort`** | Static. The 64-bit `ntdll.dll` of the VM exports the first one, so the fallback is not expected there (INFERRED) |
| Other calls | Client: `NtRequestWaitReplyPort`. Server: `NtCreatePort`, `NtReplyWaitReceivePort`, `NtAcceptConnectPort`, `NtCompleteConnectPort`, `NtReplyPort` | Static, both ends |
| Session managers | `posix.exe` and `psxrun.exe` connect with `NtAlpcConnectPort`. The server creates their two ports with `NtAlpcCreatePort` | Static |
| Connections | One port handle in each process | Tested, in all 41 processes |
| Shared memory | One section of 128 KiB for each process. The program and the server have handles to the same section object. No two processes have the same section | Tested: 41 processes, 41 different sections. Each process also has one mapped region of that size. That it is a view of this section is static |
| Identity of the server | With `NtSecureConnectPort`, the client passes the SYSTEM account as the required owner of the server. **The fallback drops this check** | Static |
| Identity of the client | The server finds the process by the process and thread ID that the kernel puts into the message | Static |
| Faults and exits | The port is also the exception port of POSIX processes, so faults arrive at the same place as requests | Static |

**Small and large data.** This applies to `read` and `write` through the server. Below 2048 bytes, the client copies the data
through the shared section, and the server checks that the address lies inside it. From 2048 bytes on, the server reads or
writes the program's memory with `NtReadVirtualMemory` and `NtWriteVirtualMemory` (static). Programs cannot see the
difference: an invalid buffer gives `EFAULT` on both sides of the limit, and on the direct path (tested).

**A blocked `read` on a pipe holds no server thread.** The server stores the request, frees its worker thread and sends the
reply later (static). The test agrees: 40 processes were waiting for the reply to an LPC request in each of 10 samples over
two seconds, and the number of server threads did not change. It was 17 or 18, depending on the run. In one earlier run it
went from 18 to 19. The server adds a worker when none is free (static). Other blocking calls were not tested.

**Signals travel with replies.** Each reply can name a handler to run and a new signal mask. So a system call is a point
where signals are delivered (static). [Signals](#signals) describes how one reaches a program that makes no call.

## `fork()`

```mermaid
sequenceDiagram
    participant P as Parent
    participant S as psxss.exe
    participant C as Child
    P->>P: run the pthread_atfork "prepare" handlers, take internal locks
    P->>S: request 1: may I fork?
    S-->>P: yes, or EINTR if a signal has to be handled first
    P->>C: RtlCloneUserProcess: suspended, inheriting handles
    P->>S: request 2: here are the process and thread handles
    S->>S: check the child, copy the parent's record,<br/>queue a timer, store request 2 without a reply
    S->>C: resume the first thread
    Note over S: a separate thread arms the queued timer
    alt the child connects in time
        C->>S: connect, with a new section and a new signal thread
        S-->>C: accept
        par
            S-->>P: reply to request 2: the child's process ID
            P->>P: run the "parent" handlers, return the ID
        and
            C->>C: run the "child" handlers, return 0
        end
    else the child is not connected when the timeout handler checks it
        S->>C: terminate
        S-->>P: reply to request 2: EAGAIN
    end
```

This is the default path, without `ForkWait`. After the connection, parent and child run independently, so their handlers have
no fixed order between the two processes. The timer is armed by another thread, so it can start before or after the child does.
All of this is static.

| Step | Finding | Evidence |
| --- | --- | --- |
| Memory | The kernel clones the address space. Changes in the child do not reach the parent | Tested |
| Files | The child inherits the parent's file and driver handles. Parent, child and server refer to the same file object, so a seek in the child moves the parent's offset | Tested, in all 40 children |
| Threads | Only the calling thread continues in the child. Each process of an ordinary program also has one hidden signal thread | Tested: two threads seen from outside in all 41 processes |
| `pthread_atfork` | "Prepare" handlers run in reverse order, "parent" and "child" handlers in order of registration | Tested |
| Checks by the server | The new process must be a child of the caller for NT too, must still be running, and its thread must not be known already | Static |
| Timeout | The default is 250 ms, counted from the moment the timer is armed. **When it expires, a handler checks the child. Only if the child is still not connected, the server ends it and `fork` returns `EAGAIN`** | Static, not tested |
| `ForkWait` | A registry value below `HKLM\SOFTWARE\Microsoft\SUA`, in milliseconds, at most 2000. If it is not 0, a connection does not release the parent. The parent then always waits for the timer. It does not exist on this VM, which means 0 | Static; its absence was observed |

So `fork` can fail on a slow or busy system, even if the clone succeeded (INFERRED).

**`vfork()`.** The server creates a process record with its own ID, but NT sees no new process. The child runs in the
parent's NT process, so its changes to memory are visible to the parent. Both were tested. Replacing `vfork` by `fork` in the
same test added one NT process.

**Mixed-mode programs**, which use both Win32 and POSIX, take extra steps in `fork`: the server copies data sections from the
parent into the child (static). They were not studied further.

## Signals

The server keeps all signal state: the handlers of each process, the mask of each thread, and what is pending for the process and
for each thread. In each of these sets, a signal number has room for one record, so signals do not queue (static). How it delivers a
signal depends on what the chosen thread is doing:

| The thread | How the signal arrives | Evidence |
| --- | --- | --- |
| Is in a request that the server is working on | The reply names the handler. Nothing is interrupted | Static. Tested with `kill` to the own process: the handler ran before `kill` returned |
| Waits in the server, for example in `read` on a pipe | The server ends the wait with `EINTR`, or arranges a restart, and the reply names the handler | Static. Counted below |
| Runs its own code, or waits in NT without the server | The server uses the hidden signal thread, see below | Static. Counted below |
| Any of these, for `SIGKILL` | The server ends the NT process. The program takes no part. A `vfork` child is an exception | Static. The result is tested for a waiting process |

The [test](../../../tests/compat/sua-process-life/README.md) sent 100 signals in each of four states, one after the other, and
all were handled. These are the numbers of times that the hidden thread started to run, in total for 100 signals:

| State of the program | x64 | x86 | Wait seen by NT |
| --- | --- | --- | --- |
| Computes | 302 to 312 | 403 to 408 | None, the thread is ready to run |
| Waits in NT (`pthread_cond_wait`) | 400 | 400 to 403 | Reason 6, `UserRequest` |
| Waits in the server (`read` on a pipe) | 0 | 0 | Reason 17, `WrLpcReply` |
| Sends the signals to itself | 0 | 0 | Reason 17 while it waits for the start and after the end |

The totals come from seven passing runs on 2026-12-31, one of them made by Codex. The waits come from the last four.

"Wait seen by NT" is what NT reported for the program's own thread just before the first and after the last signal. During the signals the
state is INFERRED from the code of the program and its pauses.
The totals show whether the hidden thread takes part. They do not show single steps. The following sequence is static:

```mermaid
sequenceDiagram
    participant S as psxss.exe
    participant H as Hidden signal thread
    participant T as Thread that computes
    S->>T: NtSuspendThread
    S->>H: NtQueueApcThread
    Note over H: it always waits, and the wait is alertable
    H->>T: save its registers, set the instruction pointer to a routine in psxdll.dll
    H->>T: NtAlertThread, NtResumeThread
    T->>S: empty request 65
    S-->>T: reply: signal, handler, new mask
    T->>T: run the handler
    T->>S: restore the mask, ask for more signals
    T->>T: NtContinue with the saved registers
```

So **even an asynchronous signal ends as a reply to a request**. The program runs all handlers in the same way. For x86
programs the server uses the WOW64 forms of the suspend and APC calls (static). Default actions of a running program take
the same way, except `SIGKILL` and signals that write a core file (static).

| Property | Finding | Evidence |
| --- | --- | --- |
| Critical parts of the client | While it holds internal heap locks, the client defers delivery with a mark in the thread, except for `SIGSEGV`, and sends the empty request afterwards | Static |
| Order | The server keeps one set of pending signals for the process and one for each thread. `SIGKILL`, the internal signal 32 and `SIGSTOP` come first, then **the set of the process, then the set of the thread. In each set, the highest number comes first**. A signal that was already chosen for a thread can go before these | Static. Tested: 14, 1, 16 and 15 sent to the process arrive as 16, 15, 14, 1. With 16 sent to the thread and 14 to the process, 14 comes first |
| Pending more than once | Three signals of one kind sent while blocked run the handler once | Tested |
| Mask in a handler | The signal is blocked while its handler runs, but not with `SA_RESETHAND`. That flag also restores the default action first | Tested |
| `SA_RESTART` | The interrupted `read` continues. Without the flag it gives `EINTR` | Tested |
| Signal 32 | Used inside SUA for thread cancellation, and to end the other threads for `exec` and exit. `kill` with 32 succeeds and does nothing, 33 gives `EINVAL` | First part static, `kill` tested |
| Faults | First the program's own exception handling can act, then the fault arrives at the server's port and becomes a signal. Access violation gives 11, arithmetic error 8, illegal instruction 4, breakpoint 5, misalignment 10, other exceptions 7 | Static. 11 and 8 tested |
| Core file | On x64 the server writes a minidump named `core.dmp`. The wait status has the core flag | File static, flag tested |
| Timers | `alarm`, `setitimer` and `sleep` use NT timers in the server | Static |
| Permission for `kill` | A matching real, effective or saved user, the same session for `SIGCONT`, or a Windows privilege | Static |

**Win32 processes are included.** POSIX process IDs are odd. An even ID given to `kill` means the Win32 process with that ID
(static). Such a process has no handlers: signals 2, 3, 9 and 15 end it, stop and continue signals suspend and resume
it, and others fail (static). `SIGTERM` for a `ping.exe` that a program had started with `exec` was tested.

## `exec`

A process keeps its POSIX process ID but gets a **new NT process**.

```mermaid
sequenceDiagram
    participant P as Program (old NT process)
    participant S as psxss.exe
    participant N as New NT process
    P->>P: open the file, check set-id bits, read its subsystem
    P->>S: request 191: exec follows
    P->>N: RtlCreateUserProcess, suspended
    P->>S: request 2: arguments, process and thread handles
    S->>S: end the other threads, reset caught signals,<br/>close descriptors marked close-on-exec
    S->>P: NtTerminateProcess with exit code 0
    S->>N: resume
    N->>S: connect, with a new section and a new signal thread
```

| Property | Finding | Evidence |
| --- | --- | --- |
| Who creates the process | For an ordinary POSIX program: the calling program itself. For set-id files, files it may not read, and Win32 programs: the server | Static. The ordinary case and a Win32 program are tested |
| Kept | Process ID, parent, ignored signals, mask, pending signals, alarm, other descriptors and their offsets | Tested |
| Reset | Caught signals become default. Descriptors with `FD_CLOEXEC` are closed | Tested |
| Limits | Arguments and environment together at most 1 MiB, otherwise `E2BIG` | Static |
| Scripts | The client reads the first 254 bytes, splits the `#!` line at blanks into the interpreter and its arguments, and adds the path of the script. A file without `#!` gives `ENOEXEC` | Path and `ENOEXEC` tested, the rest static |
| Win32 programs | The server starts them with the program's token, and with pipes or files as standard handles. In a console session, `posix.exe` starts them. The process ID stays in use, and a server thread waits for the end | Static. Start by the server tested, in a session without a console |

## Exit and wait

`_exit` is a request that gets no answer. The server closes the descriptors, ends the NT process and keeps the record until
the parent has waited for it.

| Property | Finding | Evidence |
| --- | --- | --- |
| NT exit code | **The exit status, or the number of the signal.** For NT, `exit(15)` and `SIGTERM` look the same | Static. Tested for `exit(15)`, a normal exit after `exec`, signals 9 and 15, and a fault |
| POSIX process ended by NT | If another program ends the process, the server sees the lost connection and records signal 9. The NT exit code is ignored | Tested with exit code 77 |
| Win32 program started from SUA | If a signal ends it, the server uses exit code `0x4099FF00` plus the signal number, and turns this pattern into the wait status. Otherwise the low eight bits of the NT exit code are the exit status. **A program that itself exits with such a code looks like one ended by a signal** | Static. Tested with `SIGTERM` and with the exit codes 7, 263, 300 and `0x4099FF0F` |
| Other Win32 process ended by `kill` | NT exit code 1 | Static |
| `SIGCHLD` ignored | The record is removed at once and a later wait gives `ECHILD`. **But a parent that is already waiting still gets the process ID** | Tested |
| Orphans | Their parent ID becomes 1 | Tested |
| `waitpid` options | Only `WNOHANG` and `WUNTRACED`. Others give `EINVAL`. A continued process is not reported | Static. `EINVAL` tested for the value 4 |
| Stopped process | The server suspends the threads. A signal such as `SIGTERM` stays pending until `SIGCONT` | Suspension static, effect tested |

## Sessions and terminals

A session and a process group exist only as numbers in the server's records. They are not NT sessions, and no NT job object was found in this code
(static).

| Property | Finding | Evidence |
| --- | --- | --- |
| `setsid`, `setpgid` | `setsid` fails for the leader of a group. `setpgid` fails for a session leader, for a child after `exec`, and for a child or group in another session | Static. Tested, `setsid` only for a leader of both a group and a session |
| Controlling terminal | The first terminal that a session leader without one opens. Its group becomes the foreground group | Tested with `/dev/ptmx` and `/dev/ttyp0` |
| Control-C | Sends `SIGINT` to the foreground group. For a pseudoterminal, SUA itself interprets the character | Tested |
| Background read | Stops the reader with `SIGTTIN` | Tested |
| End of the session leader | The foreground group gets `SIGHUP` | Tested |
| Orphaned group | If it has a stopped member when it becomes orphaned, it gets `SIGHUP` and `SIGCONT`. The handler for `SIGCONT` ran first | Tested |
| `SIGTSTP`, `SIGTTIN`, `SIGTTOU` in an orphaned group | Dropped if the default action would stop the process. **For the leader of an orphaned group they are dropped even if it has a handler**, whether or not it leads the session. Other members, and the leader of a group that is not orphaned, run their handler | Static for all three. Tested for `SIGTSTP`: a session leader, another leader of an orphaned group, a leader whose group is not orphaned, and an ordinary member |

**Two programs connect a session to Windows** (static, and the exit codes were tested):

- **`posix.exe`** serves one console. It draws the output, reads the keyboard, and turns Windows console events into signals:
  Control-C becomes `SIGINT`. Control-Break also does, if the terminal has the setting for that, and otherwise becomes input or
  is ignored. Signals go to the server together with the foreground group. When the session ends, `posix.exe` exits with the exit
  status of the leader. A leader that a signal ended gives 0.
- **`psxrun.exe`** starts a program without a console and then exits with 0, without waiting. So its caller never learns the
  result. If it runs as a service, it stays, and sends `SIGTERM` when the service is stopped.

## Launch from Windows

A Windows program starts a SUA program like any other, with `CreateProcess`. What it gets is not that program.

```mermaid
sequenceDiagram
    participant W as Windows program
    participant C as posix.exe
    participant S as psxss.exe
    participant L as loginenv
    participant P as POSIX program
    W->>W: CreateProcess finds subsystem 7 in the image
    W->>C: starts posix.exe /P path /C command
    Note over W: the caller holds this process
    C->>S: connect to TTYPORT, new session,<br/>first command is /bin/loginenv
    S->>L: create the first NT process of the session
    L->>P: exec: new NT process, same POSIX process ID
    P->>S: exit or death by a signal
    S-->>C: session has ended, with the exit status
    C-->>W: posix.exe exits
```

| Property | `CreateProcess` with the program | `psxrun.exe` | Evidence |
| --- | --- | --- | --- |
| Process that the caller gets | `posix.exe` | `psxrun.exe` | Tested |
| How long it runs | Until the session leader ends | Until the program has started | Rule static. Tested: `posix.exe` still ran two seconds after the program had reported, and ended after the program. `psxrun.exe` had ended while the program still ran |
| Exit code after `exit(7)` | 7 | 0 | Tested |
| Exit code after `SIGTERM` | **0, the same as success** | Not tested. Always 0 | Tested, `psxrun.exe` static |
| NT exit code of the program itself | 7, or 15 for `SIGTERM` | 7 | Tested |
| First command | `/bin/loginenv`. It becomes the program with `exec` (INFERRED) | The program | Static, except `exec`. The recorded NT parent agrees: it has ended in the first case, and is `psxrun.exe` in the second (tested). It does not show who created the process |
| Standard input is a terminal | Yes, even if the caller has no console window | No | Tested |
| POSIX parent ID, process group | 1, leader of its own group | The same | Tested |
| Current directory, arguments with spaces | Passed on | Passed on | Tested |

- **The server creates the process, not the caller.** It uses `RtlCreateUserProcess`, accepts only images with subsystem 7 for x64 or
  x86, and makes the API port the exception port. All of this is static. It names the session manager as the NT parent (static, and the
  recorded parent was tested for `psxrun.exe`).
- **An unknown process can also join.** If a process that the server did not create connects to the API port, the server accepts it as
  a mixed-mode program and tells its client DLL to start `posix.exe` for the console (static, not tested). This is the path during start that
  [RUNTIME.md](RUNTIME.md#layers) mentions.
- The start of the server itself is in [DEPENDENCIES.md](DEPENDENCIES.md#session-manager-and-start).

## What this means for PIF

- **A Windows caller cannot tell death by a signal from success.** A PIF launcher can do better, but then differs from SUA. That is a
  decision for the compatibility baseline.
- **The server owns the relationships.** Process IDs, parents, signal state and open files of all processes are records in
  `psxss.exe`. NT provides memory, threads, handles and files. The same split fits a design with a server (candidate C).
- **Cloning the address space depends on one undocumented call.** Whether it works on Windows 11 for a process outside a
  subsystem is a question for M2. The function being exported there proves nothing.
- **The clone is not all of `fork`.** The child's record, descriptors and signal state are copied, the server becomes the
  exception port of the child, and the child makes a new section, a new connection and a new signal thread. PIF needs an
  answer for each of them.
- **Replacing the transport is a HYPOTHESIS.** Documented interfaces exist for local requests, shared memory and handle
  duplication. That together they preserve the identity of the calling thread, the delivery of faults, and native subsystem
  integration is not shown. See [DEPENDENCIES.md](DEPENDENCIES.md#messages-and-process-creation).
- **Interrupting a running thread needs its own study.** SUA suspends it, changes its registers and alerts it, from a helper
  thread in the same process. Whether a process outside a subsystem can do this safely on Windows 11, also with
  control-flow protection, is a question for M2. See [DEPENDENCIES.md](DEPENDENCIES.md#signals-exec-and-exit) and the
  [first tests](../windows11/SUBSYSTEM-ENTRY.md#tested-interruption-of-a-thread-that-computes).
- **The exception port needs a privilege on Windows 11** that LocalSystem normally has. The tested ordinary account does not. Whether it still works for such a server is
  not tested. See the [fault test](../windows11/SUBSYSTEM-ENTRY.md#tested-faults).
- **A program that waits in the server does not need that.** It gets the signal with the reply. How often programs are in this
  state was not measured. A design without a server (candidate B) has to find another way to interrupt such a wait (INFERRED).
- **The exit code of NT is not enough.** It cannot tell an exit status from a signal, and it is ignored after an outside kill. The wait status needs
  a record outside the process (INFERRED).
- **`exec` replaces the NT process.** Anything that Windows binds to the process ID or handle, such as a debugger or a waiting
  Win32 parent, sees the program end. A PIF runtime has the same problem if it creates a new process (INFERRED).
- **`vfork` and `posix_spawn` style creation avoid the clone.** They could be a first step if cloning turns out to be
  impossible (INFERRED).

## Limits

- One build of one release. Interix and SFU were not examined.
- The messages themselves were not captured. The match of both ends rests on the code, the port names, and the shared
  section objects seen from outside.
- Not tested: which connect call ran, the timeout and its `EAGAIN`, `ForkWait`, `fork` while a signal is pending, mixed-mode programs.
- The hidden thread was counted, not traced.
- Not tested for signals and sessions: programs with several threads, timers other than `alarm`, permissions between users, set-id
  programs, keys and output in a console with `posix.exe`, and `psxrun.exe` as a service.
