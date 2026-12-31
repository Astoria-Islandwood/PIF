# Dependencies of SUA on the system below it

M1 study, in progress. It covers the [kernel driver](#kernel-driver-psxdrvsys), and the native calls behind
[messages and process creation](#messages-and-process-creation) and [signals, `exec` and exit](#signals-exec-and-exit). Other
services follow.

## Kernel driver `psxdrv.sys`

**Role of the driver (Q3).** The driver keeps a small record for each open file or directory: three times and some
flags. It updates the times and interprets the write flag, so it implements a part of what `read` and `write` do. The data
itself never passes through it. This lets programs read and write files directly through NT, without asking the server,
while all processes that share the file still see the same state. This study found no requirement for a driver in PIF
([details](#what-this-means-for-pif)). The list of operations that depend on it is not claimed to be complete.

### Sources

| Source | Detail |
| --- | --- |
| Static | `psxdrv.sys`, `psxss.exe`, `psxdll.dll` and `psxdllsvr.dll` for x64, read with REA and IDA Pro 9.1. For the x86 client DLLs, only the use of the same control codes was checked. [Hashes](COMPONENTS.md#sha-256) |
| Dynamic | [`tests/compat/sua-open-file-state`](../../../tests/compat/sua-open-file-state/README.md), run on the reference VM on 2026-12-29: `failures=0` on x64 and x86, and the runner's own fault tests passed. The rights of the driver handles come from [`tests/compat/sua-fork`](../../../tests/compat/sua-fork/README.md) |

"Static" below means OBSERVED in the code of this one build. "Tested" means that a program also showed the effect.

### What the driver contains

The driver has nine functions of its own. It creates one device, `\Device\PsxDrv`, and handles only these requests:

| Request | Effect |
| --- | --- |
| Open by name | Creates a new record |
| Open with an empty name, relative to an open handle | Creates a new handle that shares the record of that handle |
| Read with a null buffer | Sets the access time to the current system time |
| Read with any other buffer address | Sets the modification and change times, if this open is marked for writing |
| Eight control codes | Get or set the values in the tables below |
| Close | Frees the record when its last handle closes |

The clients always send reads of length 0. The driver does not check the length and transfers no data. It has no code for files, processes,
signals, terminals or memory mapping. It accepts reads and control codes only through the I/O manager's fast path.

State kept once per file:

| Value | Set by | Used by |
| --- | --- | --- |
| Access, modification and change time | Client reads and writes, server | Server, for `stat` and `fstat` |
| "A write must clear set-id bits" | Server, on open, `chmod` and `chown` | Client, before each `write` |
| "Removed" | Server, when an open file or directory is deleted | Client, before it lists a directory |

State kept once per open: a 32-bit set of file status flags. Bit value 2 marks an open for writing and 8 is `O_APPEND`.

| Control code | Meaning | Access that the code demands |
| --- | --- | --- |
| `0x404004` / `0x40C000` | Get / set the three times. A zero time is left unchanged | Read / read and write |
| `0x40400C` / `0x40C008` | Get / set "removed" | Read / read and write |
| `0x404014` / `0x40C010` | Get / set the flags of this open. The result has bit `0x10000` if set-id bits must be cleared | Read / read and write |
| `0x40C018` | Set times, set-id mark and flags together | Read and write |
| `0x40C01C` | Set the set-id mark | Read and write |

### Who uses it

```mermaid
sequenceDiagram
    participant A as Program with psxdll.dll
    participant S as psxss.exe
    participant D as psxdrv.sys
    participant N as NT file system
    A->>S: open (port request)
    S->>N: open the file
    S->>D: open a record, set times and flags
    S-->>A: tries to put both handles into the program's table
    Note over A,N: if both handles arrived, the server is not involved from here on
    A->>D: read flags
    A->>N: write data
    A->>D: mark modification and change times
```

- **The server owns the device.** `psxss.exe` loads the driver itself while it starts, and does not finish starting if
  that fails (static). The device admits only the SYSTEM account (static). An administrator's program was refused with
  `STATUS_ACCESS_DENIED` (tested).
- **The server tries to give the client two handles.** For descriptors 0 to 255 on regular files and directories, it
  duplicates the file handle and the driver handle into a table in the program's memory. Either duplication can fail
  (static).
- **`read`, `write`, `lseek` and reading a directory then bypass the server** (static). `fstat` and `fcntl` always ask it.
- **The server is still used** when the table holds no file handle: for descriptors from 256 on, for other kinds of file, or
  after a failed duplication. It is also used when the call is being traced, and for a `write` while the set-id mark is
  present (static).

Operations differ in how much they depend on the driver. All of this is static. It was not tested, because removing the
driver would mean changing the installation.

| Dependence | Operations |
| --- | --- |
| Needs the driver | Starting the server. `open` of a regular file or directory, which fails if the record cannot be opened |
| Needs the driver handle once the table holds a file handle | Direct `read`, `write` and reading a directory. Without it, a transfer of at least one byte fails with `EBADF` and does not fall back to the server. A length of 0 can return 0 first |
| Uses the record if there is one, and works without it | In the server: `read`, `write`, `pread`, `pwrite`, reading a directory, `stat`, `fstat`, `utime`, `link`, `chmod`, `chown`, `F_SETFL` and removal |
| Does not use it | `lseek` |

**Rights of the client's driver handle.** The handle that `open` supplies can only read values. It cannot use the "set"
codes. This is not a strict boundary in this build: `fcntl(F_DUPFD)` on a descriptor open for writing supplies a handle with
read and write access. The [test](../../../tests/compat/sua-fork/README.md) shows both: 30 children that kept only the
descriptor from `open` had access 1, and 10 that kept only the one from `F_DUPFD` had access 3. The server's `read`, `write`,
`lseek` and directory requests also supply such a handle when they fill an empty table entry (static). The
first process of the test had one more driver handle, with access `12019f`, which includes both rights. In a control with
`fork` in place of `vfork` it was absent (both OBSERVED). It probably comes from such a request: the first write of the `vfork`
child to the inherited standard output (INFERRED). By the access rules above, a handle with both rights could change the
protected values (INFERRED, not tried).

### Observable effects

All rows were tested on x64 and x86 with the same result.

| ID | Behaviour |
| --- | --- |
| OFS-ATIME | After a child reads through an inherited descriptor, the parent sees the new access time at once. **After the last close the old access time is back.** The driver's times are not written to the disk, and NTFS access-time updates are disabled on this VM, the value `NtfsDisableLastAccessUpdate` being 1 |
| OFS-APPEND | `O_APPEND` set by a child applies to the parent's next write. A separate `open` of the same file is not affected |
| OFS-MTIME | A write changes the modification time at once |
| OFS-MTIME-BUG | **After `fcntl(F_SETFL)` sets `O_APPEND`, a write no longer changes the visible modification time until the file is closed** |
| OFS-SETID | A write clears set-user-ID and set-group-ID bits, even if they were set after the `open` |
| OFS-REMOVED | A directory that was open when it was removed lists no entries and gives no error. A removed file stays readable, with link count 0 |

The reason for OFS-MTIME-BUG is visible in the server. When it adds `O_APPEND`, it replaces the flags instead of adding
to them, so the mark for writing is lost and the driver ignores the client's update. Opening with `O_APPEND`, or calling
`F_SETFL` without it, does not have this effect. Both controls were tested.

### Cost of the server path

Elapsed time per one-byte call in µs, 100,000 calls per round, one program on the VM (OBSERVED). The table covers all 18
rounds of all six complete runs with this number of calls, made on 2026-12-29. Nothing was left out. Each cell is the median,
with the lowest and highest round in brackets. The clock advances in steps of about 15 ms, which is 0.15 µs per call. Both descriptors belong to the same open file. That the low one goes directly to NT and descriptor 256 goes
through the server is INFERRED from the code. The route itself was not traced.

| Call | x64, below 256 | x64, 256 | x86, below 256 | x86, 256 |
| --- | --- | --- | --- | --- |
| `write` | 3.20 (2.97–3.44) | 4.98 (4.83–5.15) | 3.44 (3.28–3.74) | 5.16 (4.99–5.61) |
| `read` | 2.89 (2.79–2.98) | 4.84 (4.67–5.01) | 3.20 (**1.26**–3.91) | 5.15 (4.99–5.92) |

| Ratio of 256 to below 256, by round | x64 | x86 |
| --- | --- | --- |
| `write` | 1.53 (1.45–1.68) | 1.50 (1.39–1.62) |
| `read` | 1.70 (1.57–1.78) | 1.61 (1.35–**4.46**) |

Two rounds are far outside the rest: x86 `read` below 256 took 1.71 and 1.26 µs, which gives ratios of 3.47 and 4.46. Both were
the first `read` round of their run. The cause is UNKNOWN. Without these two, the highest ratio is 1.80. An earlier version of
this table used only two runs and gave 1.4 to 1.7. The table says nothing about large transfers or several programs at once.

### What this means for PIF

| Property used by SUA | Another way without a driver | Class |
| --- | --- | --- |
| Memory shared by all processes that share an open file | An unnamed shared memory section, whose handle is inherited or duplicated together with the file handle | INFERRED |
| Automatic release, even after a crash | The kernel frees such a section after its last handle and mapping are gone | INFERRED |
| One record per file for separate opens | A server hands out the same section for the same file. Without a server, a naming rule and its races need study | INFERRED |
| The server alone decides protected values: the set-id mark and "removed" | Two sections: the server keeps write access to one with the protected values and gives programs a read-only view. Programs can write only to the other, with the times | INFERRED |

None of this was built or tested. These points stay open:

- **Protection.** A single section that programs can write would let them change the set-id mark and "removed". Holding the
  real file handle does not by itself show that this is safe. Even with two sections, a program could store false times.
- **Crashes.** A program that dies while it updates the shared times could leave them half written. The driver does each
  update under a lock in the kernel.
- **Sending every update to the server** would keep SUA's protection without shared writes. Its cost is UNKNOWN. The table
  above compares two complete `read` and `write` paths, not a request that only updates times.

For the design of PIF:

- This study found **no requirement for a new kernel driver**. The decision itself is deferred. The study gives no reason to
  choose between candidates A, B and C.
- A design in one process only (candidate B) must still share this state between related processes.
- The two surprising results, OFS-ATIME after close and OFS-MTIME-BUG, are part of the recorded reference. Whether PIF
  copies them is a later decision.

### Limits

- One build of one release. Interix, SFU 3.0 and SFU 3.5 were not examined.
- That the times are never saved is tested for the access time after an ordinary close, on a volume with access-time
  updates disabled. For the server, it rests on finding no code that writes them.
- Not tested: a missing driver, a failed handle duplication, changing values through a client's driver handle,
  network and FAT volumes, more than one writer at a time.

## Messages and process creation

[PROCESS-MODEL.md](PROCESS-MODEL.md) describes how SUA uses these calls. A documented interface for applications is not the
same as an equivalent for a subsystem, so the last column names what remains open. None of the alternatives was tested.
"Not found" means that a search of Microsoft Learn on 2026-12-29 gave no page for the call.

| Need | Native call in SUA | Documented interface for applications | Open for PIF |
| --- | --- | --- | --- |
| Request and reply | `NtSecureConnectPort` or `NtConnectPort`, `NtRequestWaitReplyPort`, `NtReplyWaitReceivePort` and related calls | Not these. Microsoft advises against using LPC or ALPC directly and names [local RPC](https://learn.microsoft.com/security-updates/securitybulletins/2013/ms13-102) as the supported way | A server that answers later, without a thread for each blocked call. Use by a native subsystem, before or without Win32 |
| Caller's identity | Process and thread ID in each message, `NtImpersonateClientOfPort` | The process ID, for [local RPC](https://learn.microsoft.com/windows/win32/api/rpcasync/ns-rpcasync-rpc_call_attributes_v2_w) and for [named pipes](https://learn.microsoft.com/windows/win32/api/winbase/nf-winbase-getnamedpipeclientprocessid) | **The calling thread.** These pages name no thread ID. SUA needs it to block, interrupt and signal the right thread |
| Identity of the server | Required account in `NtSecureConnectPort` | Not looked up | How a program recognizes the real server |
| Shared memory | `NtCreateSection`, `NtMapViewOfSection` | [File mapping objects](https://learn.microsoft.com/windows/win32/memory/creating-named-shared-memory) | Nothing found so far |
| Passing handles | `NtDuplicateObject` | [`DuplicateHandle`](https://learn.microsoft.com/windows/win32/api/handleapi/nf-handleapi-duplicatehandle) | Which rights the server needs on each program |
| Access to a program's memory | `NtReadVirtualMemory`, `NtWriteVirtualMemory` | [`ReadProcessMemory`](https://learn.microsoft.com/windows/win32/api/memoryapi/nf-memoryapi-readprocessmemory), [`WriteProcessMemory`](https://learn.microsoft.com/windows/win32/api/memoryapi/nf-memoryapi-writeprocessmemory) | The same rights |
| `fork` | `RtlCloneUserProcess` | Not found | The clone itself, and rebuilding the connection and the signal thread in the child |
| Faults as signals | The server's port as exception port of the process | Not found. The documented [order of handlers](https://learn.microsoft.com/windows/win32/debug/exception-dispatching) names only a debugger outside the process | **Delivery to the server.** A handler inside the process is a HYPOTHESIS, not an equivalent: it runs in the process that failed |
| Subsystem integration | Start by the Session Manager, `\PSXSS\SbApiPort` | Not studied yet | Everything. No row above says anything about it |

Classic LPC calls still work on Windows 8 because the kernel provides them on top of ALPC. Microsoft's debugger
documentation [says the same](https://learn.microsoft.com/windows-hardware/drivers/debuggercmds/-lpc), and the ports of SUA
have the type `ALPC Port` (tested).

## Signals, `exec` and exit

The same rules as above apply. The calls come from the code (static), and the documentation was searched on 2026-12-31. None of
the alternatives was tested.

| Need | Native call in SUA | Documented interface for applications | Open for PIF |
| --- | --- | --- | --- |
| Interrupt a thread that computes | `NtSuspendThread`, `NtQueueApcThread` to the hidden thread, `NtGetContextThread`, `NtSetContextThread`, `NtResumeThread` | [`SuspendThread`](https://learn.microsoft.com/windows/win32/api/processthreadsapi/nf-processthreadsapi-suspendthread) and [`SetThreadContext`](https://learn.microsoft.com/windows/win32/api/processthreadsapi/nf-processthreadsapi-setthreadcontext), the first designed for debuggers. From Windows 11 on, [`QueueUserAPC2`](https://learn.microsoft.com/windows/win32/api/processthreadsapi/nf-processthreadsapi-queueuserapc2) with the flag `QUEUE_USER_APC_FLAGS_SPECIAL_USER_APC` (a special APC) interrupts running user code | Locks that the interrupted code holds. Special APCs do not work under WOW64, and a thread cannot block them. Control-flow protection |
| End a wait in NT | `NtAlertThread`, for alertable waits | [`CancelSynchronousIo`](https://learn.microsoft.com/windows/win32/api/ioapiset/nf-ioapiset-cancelsynchronousio) for file and device operations. [`QueueUserAPC`](https://learn.microsoft.com/windows/win32/api/processthreadsapi/nf-processthreadsapi-queueuserapc) for alertable waits. A special APC interrupts these too | Races: the wait can end just before it is interrupted. During a system call or a wait that is not alertable, a special APC is delayed until that ends |
| Return from a handler | `NtContinue` | [`SetThreadContext`](https://learn.microsoft.com/windows/win32/api/processthreadsapi/nf-processthreadsapi-setthreadcontext), but only for a suspended thread | Not looked up further |
| `exec` | `RtlCreateUserProcess`, suspended, for an image with subsystem 7 | [`CreateProcess`](https://learn.microsoft.com/windows/win32/procthread/creating-processes) for Windows programs | Q9 decides whether Windows 11 can start an image with subsystem 7 |
| Exit code | `NtTerminateProcess` | [`GetExitCodeProcess`](https://learn.microsoft.com/windows/win32/api/processthreadsapi/nf-processthreadsapi-getexitcodeprocess) to read it | The code cannot tell an exit status from a signal, so a separate record is needed |
| Stop and continue a Win32 process | `NtSuspendProcess`, `NtResumeProcess` | Not looked up | Everything |
