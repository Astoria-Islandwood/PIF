# Process model of SUA

M1 study, in progress. This part answers how a program talks to the subsystem server (Q8) and how `fork()` works (Q12).
`exec`, exit, signals and sessions follow.

**Q8.** Programs use classic LPC ports and share one memory section each with the server. The Windows 8 kernel implements these ports as
ALPC ports. The two session managers call ALPC directly.

**Q12.** Yes. `fork()` calls `RtlCloneUserProcess`, between two requests to the server. `vfork()` creates no NT process.

## Sources

| Source | Detail |
| --- | --- |
| Static | `psxdll.dll` and `psxss.exe` for x64, read at both ends with IDA Pro 9.1. The x86 client was not read. [Hashes](COMPONENTS.md#sha-256) |
| Dynamic | [`tests/compat/sua-fork`](../../../tests/compat/sua-fork/README.md) on the reference VM, 2026-12-29: `failures=0` on x64 and x86, from inside programs and from outside. Corrected after [Codex's review](../../reviews/M1-RESPONSE.md#step-2-messages-and-fork) |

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
where signals are delivered (static). How a signal reaches a program that makes no call is part of a later step.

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

## What this means for PIF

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
- **`vfork` and `posix_spawn` style creation avoid the clone.** They could be a first step if cloning turns out to be
  impossible (INFERRED).

## Limits

- One build of one release. Interix and SFU were not examined.
- The messages themselves were not captured. The match of both ends rests on the code, the port names, and the shared
  section objects seen from outside.
- Not tested: which connect call ran, the timeout and its `EAGAIN`, `ForkWait`, `fork` while a signal is pending, mixed-mode programs.
