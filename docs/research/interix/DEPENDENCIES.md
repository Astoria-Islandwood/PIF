# Dependencies of SUA on the system below it

M1 study. It lists what SUA needs from Windows, and which of it has a supported interface today:

| Section | Subject |
| --- | --- |
| [Unsupported dependencies](#dependencies-without-a-supported-interface) | The short list for all of SUA |
| [Kernel driver](#kernel-driver-psxdrvsys) | `psxdrv.sys` and the state of open files |
| [Messages and process creation](#messages-and-process-creation) | Ports, shared memory, `fork` |
| [Signals, `exec` and exit](#signals-exec-and-exit) | Interrupting threads, new images, exit codes |
| [Session Manager and start](#session-manager-and-start) | Registration, start on demand, launch of a program, licence |
| [Files](#files) | Names, modes, links, special files, removal |
| [Users and security](#users-and-security) | IDs, tokens, set-id programs, privileges |
| [Other services](#other-services) | Memory, sockets, terminals, time, debugging |

## Dependencies without a supported interface

"Supported" means documented by Microsoft for applications or services. The list comes from the tables below. It says nothing
about whether an undocumented call still works on Windows 11. That is a question for M2.

| Need | What SUA uses | State of the documentation | Effect on PIF |
| --- | --- | --- | --- |
| **Being an environment subsystem** | Start by the Session Manager, registration for image type 7 with `RtlConnectToSm` | A value, two lists and a security policy are described. The registration call is not. [Windows 11 drops the entry `Posix`](#windows-11-compared-with-windows-8) | Decides candidate A (Q9) |
| **Starting a subsystem program from Windows** | `CreateProcess` recognizes the image type and starts `posix.exe` | No general interface found to add such a handler, only [candidates by name, not tested](../windows11/SUBSYSTEM-ENTRY.md#ways-to-start-a-posix-program). The code for POSIX is gone in Windows 11 | Programs need a launcher, or an ordinary Windows image type |
| **`fork`** | `RtlCloneUserProcess` | None found | The largest single gap for candidates B and C. The call [works on Windows 11](../windows11/SUBSYSTEM-ENTRY.md#tested-fork), build 26300 |
| **Faults delivered to a server** | Exception port of the process | None found. Only debuggers are documented | **Tested on Windows 11:** an ordinary user may not set the port. A handler inside the process and a debugger [work, with limits](../windows11/SUBSYSTEM-ENTRY.md#tested-faults) |
| **A token for any user without a password** | `NtCreateToken` | None found. `LsaLogonUser` has S4U logons with conditions | Set-id programs, `setuid`, `cron` |
| **Reading the user database directly** | `samlib.dll` | None found for the DLL. Documented functions cover common queries | Replaceable in part (INFERRED) |
| **Replacing the token and the ports of a running process** | `NtSetInformationProcess` | None found for these classes | Only a service that creates the process itself can choose the token |
| **Reading and changing one extended attribute of a file** | `NtSetEaFile`, `NtQueryEaFile` | Driver documentation only. For applications, `BackupRead` and `BackupWrite` have a [stream with extended attributes](https://learn.microsoft.com/windows/win32/api/winbase/ns-winbase-win32_stream_id) | Whether the backup functions can change one attribute and keep the others, as SUA does, is open |
| **Server and thread identity in one message** | LPC port messages | LPC is not for direct use. Local RPC and named pipes give the process, not the thread | The protocol must carry the thread and prove it |

Interrupting a thread for a signal is not in this list. SUA itself ends only alertable waits, and [documented functions](#signals-exec-and-exit)
exist for that and for running code. They have limits, and whether they are enough together is not shown.

Everything else that this study found has a documented counterpart, at least for common cases. None of the counterparts was
tested in M1. M2 tested [one of them](../windows11/SUBSYSTEM-ENTRY.md#tested-interruption-of-a-thread-that-computes), the special APC. An equivalent for one call is not an equivalent for the whole: the main property of SUA is that **one trusted
server owns all relationships**, and that Windows starts it and trusts it as part of the system.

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
| Identity of the server | Required account in `NtSecureConnectPort` | Local RPC can demand a server account with [`RPC_SECURITY_QOS_V3`](https://learn.microsoft.com/windows/win32/api/rpcdce/ns-rpcdce-rpc_security_qos_v3_w). A named pipe gives only the [process ID of the server](https://learn.microsoft.com/windows/win32/api/winbase/nf-winbase-getnamedpipeserverprocessid) | Not tested. SUA drops its check in the [fallback](PROCESS-MODEL.md#messages-between-a-program-and-the-server) |
| Shared memory | `NtCreateSection`, `NtMapViewOfSection` | [File mapping objects](https://learn.microsoft.com/windows/win32/memory/creating-named-shared-memory) | Nothing found so far |
| Passing handles | `NtDuplicateObject` | [`DuplicateHandle`](https://learn.microsoft.com/windows/win32/api/handleapi/nf-handleapi-duplicatehandle) | Which rights the server needs on each program |
| Access to a program's memory | `NtReadVirtualMemory`, `NtWriteVirtualMemory` | [`ReadProcessMemory`](https://learn.microsoft.com/windows/win32/api/memoryapi/nf-memoryapi-readprocessmemory), [`WriteProcessMemory`](https://learn.microsoft.com/windows/win32/api/memoryapi/nf-memoryapi-writeprocessmemory) | The same rights |
| `fork` | `RtlCloneUserProcess` | Not found | The clone itself, and rebuilding the connection and the signal thread in the child |
| Faults as signals | The server's port as exception port of the process | Not found. The documented [order of handlers](https://learn.microsoft.com/windows/win32/debug/exception-dispatching) names only a debugger outside the process | **Delivery to the server.** A handler inside the process is not an equivalent: it runs in the process that failed, and [does not reach the server if the stack pointer is broken](../windows11/SUBSYSTEM-ENTRY.md#tested-faults) (tested on Windows 11) |
| Subsystem integration | Start by the Session Manager, `\PSXSS\SbApiPort` | See [Session Manager and start](#session-manager-and-start) | Everything. No row above says anything about it |

Classic LPC calls still work on Windows 8 because the kernel provides them on top of ALPC. Microsoft's debugger
documentation [says the same](https://learn.microsoft.com/windows-hardware/drivers/debuggercmds/-lpc), and the ports of SUA
have the type `ALPC Port` (tested).

## Signals, `exec` and exit

The same rules as above apply. The calls come from the code (static), and the documentation was searched on 2026-12-31. The
functions in the third column were not tested.

| Need | Native call in SUA | Documented interface for applications | Open for PIF |
| --- | --- | --- | --- |
| Interrupt a thread that computes ([tested](../windows11/SUBSYSTEM-ENTRY.md#tested-interruption-of-a-thread-that-computes) on Windows 11) | `NtSuspendThread`, `NtQueueApcThread` to the hidden thread, `NtGetContextThread`, `NtSetContextThread`, `NtResumeThread` | [`SuspendThread`](https://learn.microsoft.com/windows/win32/api/processthreadsapi/nf-processthreadsapi-suspendthread) and [`SetThreadContext`](https://learn.microsoft.com/windows/win32/api/processthreadsapi/nf-processthreadsapi-setthreadcontext), the first designed for debuggers. From Windows 11 on, [`QueueUserAPC2`](https://learn.microsoft.com/windows/win32/api/processthreadsapi/nf-processthreadsapi-queueuserapc2) with the flag `QUEUE_USER_APC_FLAGS_SPECIAL_USER_APC` (a special APC) interrupts running user code | Locks that the interrupted code holds. Special APCs do not work under WOW64, and a thread cannot block them. Control-flow protection |
| End a wait in NT ([tested](../windows11/SUBSYSTEM-ENTRY.md#tested-interruption) on Windows 11) | `NtAlertThread`, for alertable waits | [`CancelSynchronousIo`](https://learn.microsoft.com/windows/win32/api/ioapiset/nf-ioapiset-cancelsynchronousio) for file and device operations. [`QueueUserAPC`](https://learn.microsoft.com/windows/win32/api/processthreadsapi/nf-processthreadsapi-queueuserapc) for alertable waits. A special APC interrupts these too | Races: the wait can end just before it is interrupted. During a system call or a wait that is not alertable, a special APC is delayed until that ends |
| Return from a handler | `NtContinue` | [`SetThreadContext`](https://learn.microsoft.com/windows/win32/api/processthreadsapi/nf-processthreadsapi-setthreadcontext), but only for a suspended thread | Not looked up further |
| `exec` | `RtlCreateUserProcess`, suspended, for an image with subsystem 7 | [`CreateProcess`](https://learn.microsoft.com/windows/win32/procthread/creating-processes) for Windows programs | Q9 decides whether Windows 11 can start an image with subsystem 7 |
| Exit code | `NtTerminateProcess` | [`GetExitCodeProcess`](https://learn.microsoft.com/windows/win32/api/processthreadsapi/nf-processthreadsapi-getexitcodeprocess) to read it | The code cannot tell an exit status from a signal, so a separate record is needed |
| Stop and continue a Win32 process | `NtSuspendProcess`, `NtResumeProcess` | Not found for a whole process. `SuspendThread` works on one thread and is designed for debuggers | Threads that start in between |

## Session Manager and start

Sources: `psxss.exe`, `posix.exe`, `psxrun.exe`, `psxdll.dll`, `smss.exe` and `KernelBase.dll` of Windows 8 x64 (static, with
[hashes](COMPONENTS.md#sha-256)), the registry and process list of the VM, and the test
[`sua-launch`](../../../tests/compat/sua-launch/README.md). For Windows 11, two files of the host were read (static).

### Registration and start of the server

```mermaid
sequenceDiagram
    participant M as smss.exe
    participant S as psxss.exe
    participant W as Windows licensing
    participant I as Server's own children
    M->>S: start, from the value "Posix" (tested)
    S->>S: create the object directory \PSXSS and the port SbApiPort
    S->>M: RtlConnectToSm: "SbApiPort serves image type 7"
    Note over S: the result is not checked
    M->>S: requests at SbApiPort are answered, but nothing is done
    S->>W: is SUA licensed?
    S->>S: find the POSIX root, load psxdrv.sys, create threads,<br/>terminal table, mounts and the ports for programs
    S->>I: start psxrun.exe -u /usr/sbin/init
```

| Property | Finding | Evidence |
| --- | --- | --- |
| Registration in the registry | `Session Manager\SubSystems`: `Posix` names the program, `Required` and `Optional` decide when it starts, `PosixSingleInstance` is 1 | [OBSERVED](COMPONENTS.md#startup) |
| Registration at run time | The server tells the Session Manager that its port `SbApiPort` serves images with subsystem 7. It ignores the result | Static |
| Who can register | **The Session Manager looks for the caller among the subsystems that it started itself.** One process of each session, known to the Session Manager, is an exception. A connection of any other process does not register an image type, and the connection itself can fail. On the ordinary path, a second server for the same image type in the same session is refused | Static, `smss.exe` |
| `SbApiPort` | Only SYSTEM can open it. The thread behind it accepts connections, answers message numbers from 4 on and leaves lower ones unanswered. **It carries out nothing** | Static, checked in the assembly code |
| Start on demand | Still present in `posix.exe`, `psxrun.exe` and `psxdll.dll`. If the server's objects are missing, they ask the Session Manager by message number 4 to start the subsystem named `POSIX`, and try again up to 60 times. For an ordinary program, the Session Manager searches only the subsystems that wait for such a request | Static, both ends. Not used on this VM, where the server starts at boot |
| Licence | The server needs one of two Windows licence values, `sua-EnableSUA` or `suaCore-EnableSUACore`. Without one, it waits for a change of the licensing policy and later gives up | Static. Tested: on the VM the first value is 1 and the second does not exist |
| Safe mode | The server does not run | Static |
| Order of start | The port for programs is created after the driver is loaded and the mounts are made. **A failure before that leaves SUA without any port for programs** | Static |

### Launch of a program

`CreateProcess` itself knows POSIX programs. If the new image has subsystem 7, `KernelBase.dll` starts `posix.exe` in its place and
passes the original command (static and tested). It reads the path of the starter from the registry and uses `posix.exe` in the Windows
directory or `system32` if there is none (static, see the [comparison](../windows11/SUBSYSTEM-ENTRY.md#where-createprocess-starts-something-else)). The caller gets the process of `posix.exe`, never that of the program.
[PROCESS-MODEL.md](PROCESS-MODEL.md#launch-from-windows) shows the steps.

### Windows 11 compared with Windows 8

This compares the code of two files. **No setting was changed.** Only the row on `CreateProcess` was also tested, later. The host is build 26300, its `smss.exe` has
version 10.0.26100.10248, like its `KernelBase.dll`. Only the 64-bit files were read, so the row on `CreateProcess` holds for the 64-bit
code only.

For `C:\Windows\System32\smss.exe`, the PowerShell property `(Get-Item FILE).VersionInfo.FileVersion` shows 10.0.26100.1 instead. The language
file `en-US\smss.exe.mui` beside it carries that number. A copy of `smss.exe` without the language file has the same hash and shows
10.0.26100.10248. The properties `FileMajorPart` to `FilePrivatePart` give 10.0.26100.10248 for both (OBSERVED).

| Host file | SHA-256 |
| --- | --- |
| `System32\smss.exe` | `5c1ef0d648e7c8dba05c261f3e45727938712b23afa2b830a3ed51be36ca6e36` |
| `System32\KernelBase.dll` | `fdc5194a65b53456e86d50a1d287f2f3687ba3ccda787bd6d4344cf5c479a1e5` |

| Subject | Windows 8 | Windows 11 host | Evidence |
| --- | --- | --- | --- |
| Entry `Posix` in the registry | Starts the server | **Read and thrown away.** The Session Manager compares the stored name of each entry with `Posix` and drops an exact match, whether it is in `Required` or in `Optional`. Upper and lower case count | Static, checked in the assembly code |
| Entries with other names | Kept | Not dropped, but the code does not keep their server: it ends one from `Optional` after the registration, and starts one from `Required` only as a protected process. No test has shown it. See the [M2 study](../windows11/SUBSYSTEM-ENTRY.md#registration) | Static |
| `PosixSingleInstance` | Read | The name does not appear | Static |
| Registration of an image type, message number 4 | Present | Present. The [M2 study](../windows11/SUBSYSTEM-ENTRY.md#registration) gives the conditions | Static |
| `CreateProcess` with subsystem 7 | Starts `posix.exe` | **No such case.** An image that reaches the check with a subsystem other than 2 or 3 leads to error 129. An earlier failure could give another result | [Tested](../windows11/SUBSYSTEM-ENTRY.md#tested-start) for 7 on 2026-12-31, and checked in the assembly code |
| Registry | `Posix` in both lists | `Required` is `Debug, Windows`, `Optional` is empty | OBSERVED |

So files and registry entries alone could not bring the original subsystem back on this Windows 11 build (INFERRED). The code that drops
`Posix` is written for that name only. Why it was added, and in which release, is UNKNOWN. **This is the most important input for
candidate A.** It needs a test in M2 before a decision.

### Documented parts

| Part | Documentation |
| --- | --- |
| Image type 7 | The [linker option](https://learn.microsoft.com/cpp/build/reference/subsystem-specify-subsystem) `/SUBSYSTEM:POSIX` is still in the current documentation of MSVC |
| Value `Posix` | A [security bulletin of 2004](https://learn.microsoft.com/security-updates/securitybulletins/2004/ms04-020) gives name, type and content, for Windows NT 4.0 and 2000 |
| List `Optional` | The policy ["System settings: Optional subsystems"](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/system-settings-optional-subsystems), in the archived documentation of Windows 10. It names SFU 3.0 as a user of this list |
| Case-sensitive names | The policy ["Require case insensitivity for non-Windows subsystems"](https://learn.microsoft.com/windows/client-management/mdm/policy-csp-localpoliciessecurityoptions), documented for Windows 11 too. It says that the kernel supports case sensitivity for other subsystems |
| Registration call, message to start a subsystem, protocol of `SbApiPort` | Nothing found on 2026-12-31 |

These pages show that Microsoft described how a POSIX subsystem is switched on and off. **They do not show that Windows 11 can
still run one.**

## Files

The server opens almost every file itself with `Nt` calls and keeps the POSIX view. All rows are static unless marked. The effects
on `stat` are in [SUA-X64-STAT-LAYOUT.md](SUA-X64-STAT-LAYOUT.md).

| Need | What SUA does | Documented interface | Open for PIF |
| --- | --- | --- | --- |
| Case-sensitive names | Opens without the flag for case-insensitive names. **Windows obeys this only if the policy above is off** (documented). On the VM it is off, on the Windows 11 host it is on | [`FILE_FLAG_POSIX_SEMANTICS`](https://learn.microsoft.com/windows/win32/api/fileapi/nf-fileapi-createfilew), under the same policy. Since Windows 10, a [flag for each directory](https://learn.microsoft.com/windows-hardware/drivers/ddi/ntifs/ns-ntifs-_file_case_sensitive_information) | The policy is a setting for the whole machine. Which way fits is a question for M4 |
| Owner, group and mode | Builds an access control list for owner, group and others | [`SetSecurityInfo`](https://learn.microsoft.com/windows/win32/api/aclapi/nf-aclapi-setsecurityinfo) | The exact list that SUA builds was not studied |
| Set-id and sticky bits | Extended attribute `SETFILEBITS` | [`ZwSetEaFile`](https://learn.microsoft.com/windows-hardware/drivers/ddi/ntifs/nf-ntifs-zwseteafile) for drivers. The [backup functions](https://learn.microsoft.com/windows/win32/api/winbase/ns-winbase-win32_stream_id) carry extended attributes as a stream | Another place for the bits, or this call |
| Hard links | NTFS links | [`CreateHardLink`](https://learn.microsoft.com/windows/win32/api/winbase/nf-winbase-createhardlinkw) | None found |
| Symbolic links | **Its own format:** a file with the system attribute that begins with `IntxLNK`. Windows programs see an ordinary small file | [`CreateSymbolicLink`](https://learn.microsoft.com/windows/win32/api/winbase/nf-winbase-createsymboliclinkw) makes NTFS links, which Windows follows | Reading old links. NTFS links tell files from directories, POSIX links do not |
| Device files and FIFOs | Files with the system attribute. Devices begin with `IntxCHR` or `IntxBLK` | None needed. The meaning exists only in the server | Reading old files |
| Removal of an open file | Marks the file for deletion. If it is still open, it is first moved to a directory `$$psxjunk` in the root of the drive, which the server empties at its next start | [`FILE_DISPOSITION_POSIX_SEMANTICS`](https://learn.microsoft.com/windows-hardware/drivers/ddi/ntddk/ns-ntddk-_file_disposition_information_ex) removes the name at once and keeps the data for open handles | **Better than in 2012.** Mapped files are an exception in the documentation |
| Replacing an open file by `rename` | Not studied further | [`FILE_RENAME_POSIX_SEMANTICS`](https://learn.microsoft.com/windows-hardware/drivers/ddi/ntifs/ns-ntifs-_file_rename_information) | Its exact limits |
| Sharing | Opens with all sharing rights | `CreateFile` with all sharing rights | Files that a Windows program opened without sharing still fail |
| Network drives | Windows network functions, and special attributes for NFS | Windows network functions | NFS administration is outside the scope of PIF |

## Users and security

All rows are static. The server runs as SYSTEM and uses rights that an ordinary program never has.

| Need | What SUA does | Documented interface | Open for PIF |
| --- | --- | --- | --- |
| User and group IDs | Translates security identifiers to numbers, with an offset for each domain. Can ask LDAP or a user mapping server | A [rule for POSIX IDs](https://learn.microsoft.com/windows/win32/secmgmt/mapping-posix-identifiers) is documented. **This build follows it only in part:** the offsets `0x20000` (built-in) and `0x30000` (local accounts) agree. For the primary domain the page says `0x40000`, but the server uses bit 52 of a 64-bit number, and `0x40000` for security packages | Programs see 32-bit IDs. How the server shortens its numbers was not studied |
| `getpwnam` and similar | `samlib.dll` and the local security authority | [`NetUserEnum`](https://learn.microsoft.com/windows/win32/api/lmaccess/nf-lmaccess-netuserenum) and related functions, [`LsaLookupSids2`](https://learn.microsoft.com/windows/win32/api/ntsecapi/nf-ntsecapi-lsalookupsids2) | Fields such as shell and home directory |
| Login with a password | `LogonUserW`, `LoadUserProfileW` | [`LogonUser`](https://learn.microsoft.com/windows/win32/api/winbase/nf-winbase-logonuserw) | None found |
| `setuid`, set-id programs | **`NtCreateToken`:** the server composes a token for any user, without a password | Not found. [`LsaLogonUser`](https://learn.microsoft.com/windows/win32/api/ntsecapi/nf-ntsecapi-lsalogonuser) has S4U logons, for which the page names conditions such as a domain account | Local accounts, and which privileges the server needs. SYSTEM is a supported account for a [service](https://learn.microsoft.com/windows/win32/services/about-services) |
| Switch for set-id programs | The registry value `EnableSetuidBinaries`, and a signature of the file in the extended attribute `CRYPTSIGNATURE` | Ordinary cryptography functions | Whether PIF wants set-id programs at all |
| Token of a new process | `NtSetInformationProcess`, after the process exists | [`CreateProcessAsUser`](https://learn.microsoft.com/windows/win32/api/processthreadsapi/nf-processthreadsapi-createprocessasuserw), at creation | `fork` followed by `setuid`: the token of a running process |
| Special rights | Own privilege names, such as `SeInterixSetIdsPrivilege` and `SeInterixAccessAllFilesPrivilege`, and Windows backup and restore rights | [Windows privileges](https://learn.microsoft.com/windows/win32/secauthz/privilege-constants) | Where PIF keeps such rights |

## Other services

All rows are static.

| Need | What SUA does | Documented interface | Open for PIF |
| --- | --- | --- | --- |
| System V shared memory | The server creates a section and maps it into the program, whose address space it can change | [`MapViewOfFile3`](https://learn.microsoft.com/windows/win32/api/memoryapi/nf-memoryapi-mapviewoffile3) maps into another process, from Windows 10 on | Lifetime: such memory exists until it is removed, so somebody must hold it |
| Internet sockets | The server owns all Winsock sockets. A hidden window receives their events | [`WSAEventSelect`](https://learn.microsoft.com/windows/win32/api/winsock2/nf-winsock2-wsaeventselect) works without a window | Sharing one socket after `fork` |
| Local sockets | The server's own code. Windows takes no part | No page found for `AF_UNIX` in Winsock | M5 |
| Console | `posix.exe`, one for each session, with Windows console functions | [Pseudoconsoles](https://learn.microsoft.com/windows/console/createpseudoconsole) let a program take the place of the console window | A pseudoconsole knows no process groups, foreground group or `SIGTTIN`. That state stays with PIF |
| Pseudoterminals | `posix.exe` in a special mode, started by the server | The same | The same |
| Timers | `NtCreateTimer` with a thread in the server | [Waitable timers](https://learn.microsoft.com/windows/win32/api/synchapi/nf-synchapi-createwaitabletimerexw) | None found |
| Setting the clock | `NtSetSystemTime` | [`SetSystemTime`](https://learn.microsoft.com/windows/win32/api/sysinfoapi/nf-sysinfoapi-setsystemtime) | None found |
| Core files | `MiniDumpWriteDump` | [The same](https://learn.microsoft.com/windows/win32/api/minidumpapiset/nf-minidumpapiset-minidumpwritedump) | None found |
| Debugging | Own port `DBGMSGPORT`, own `ptrace`. `posixsscom.dll` is the Windows end of that port | [`DebugActiveProcess`](https://learn.microsoft.com/windows/win32/api/debugapi/nf-debugapi-debugactiveprocess), for Windows debuggers | `ptrace` between POSIX programs |
| Starting Win32 programs | `CreateProcessAsUserW`, or `CreateProcessW` in `posix.exe` | The same | None found |
| Kernel driver | `NtLoadDriver` for `psxdrv.sys` | [Not needed](#what-this-means-for-pif), as far as this study shows | The decision is deferred |

## Limits of the last three sections

- One build of one release, x64 server code. The x86 client was not read for these subjects. For Windows 11, only the parts named above
  were read.
- The tables cover the needs that the code shows. They are not a list of all calls, and most rows were not tested.
- The documentation was searched on 2026-12-31. A page that exists proves neither equal behaviour nor sufficient rights.
- The native names in the tables above are still exported on the Windows 11 host, build 26300 (OBSERVED on 2026-12-31).
  **None was called.** An export proves nothing about use outside a subsystem.
