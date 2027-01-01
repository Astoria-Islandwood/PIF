# Test plan: registration of a PIF server on Windows 11

M2, step 9. Date: 2027-01-01, revised on the same day after three reviews. **This is a plan. Nothing in it was run, and no setting was changed.** It needs the owner's approval and a
disposable Windows 11 machine. The background is in [SUBSYSTEM-ENTRY.md](SUBSYSTEM-ENTRY.md#registration).

"Static" means OBSERVED in the code of one build. Every prediction below is INFERRED from such code.

## Question

Can the Session Manager of Windows 11 start a PIF server under its own name, register it, **and keep it**?

**The answer is open.** The code shows what Windows asks for. Only the test shows what happens.

## What the code says now

The check for this plan found two things that the study of step 1 had missed. Both hold for `smss.exe` 10.0.26100.10248 on the host.

| List | What the code does with the server | Expected for PIF |
| --- | --- | --- |
| `Optional` | Starts it, waits for its registration, and then **asks for its end, although the wait succeeded**. It also removes the record (static, assembly code). In Windows 8, the server stays at this place (static) | Ready for a moment, then gone |
| `Required` | Asks for a **protected process** (static). Microsoft [documents](https://learn.microsoft.com/windows/win32/procthread/process-creation-flags) that such a program needs a special signature, which is not available for programs of others | Refused before it runs |

**So the prediction for this build is no, in both lists (INFERRED).** Until now the project expected that `Optional` could work.

The step in `Optional` looks like an error in Windows (INFERRED). This list is empty on the host, so Windows does not normally come here. An error in our reading is possible too.
**That is why the test is still useful.** The final goal does not change. If the answer is no, one way is blocked at a known place in a known build.

Three more points from the code decide how the test must be built:

- **A failed callback looks like a good one (static).** The Session Manager connects back to the port of the server. If this fails, it notes the error, but still marks the server as ready and wakes the waiting thread.
  So the requester can get success, and the server can end with status 0, without a completed callback.
- **Two waits have no time limit (static):** the wait for the server to accept the callback, and the wait for its reply to message 3.
- **One handle is closed twice (static).** Between the two closes, the Session Manager opens other handles, and Windows can give one of them the same number. Then the second close hits a handle that is still needed (INFERRED).
  So after R4 the Session Manager may be damaged until the next restart, and a second try in the same run of Windows is not a clean repetition.

## Machine

| Point | Requirement |
| --- | --- |
| Kind | A new virtual machine, used only for this. Never the host, never the Windows 8 VM |
| Program | VMware Workstation 26.0.1, already on the host |
| Size | At least 4 GB of memory, two processors, 64 GB of disk, TPM 2.0 and Secure Boot ([documented](https://learn.microsoft.com/windows/whats-new/windows-11-requirements#virtual-machine-support)) |
| Memory of the host | 14.7 GB in total. The Windows 8 VM should be shut down by the owner while this machine runs |
| Disk of the host | 60 GB free on `C:`, 175 GB on `D:`. So the machine belongs on `D:` |
| Windows | Build 26300.10253, see [below](#a-matching-build). **The downloads and the licence are the owner's decision** |
| Protection | All protections stay on. No test signing, no disabled signature checks |
| Accounts | One administrator and one ordinary user, made for the test. The owner types the passwords |
| Network | Off during the tests. Files come through a read-only shared folder |

The same machine can later serve two other open questions: the value [`Debugger`](SUBSYSTEM-ENTRY.md#the-value-debugger) and the
[exception port](SUBSYSTEM-ENTRY.md#tested-faults) with system rights. Each needs its own plan and approval.

### A matching build

The host runs Windows 11 version 26H2, build 26300.10253. Checked on Microsoft's pages on 2027-01-01, without a download:

- 26H2 is a normal public version, and 26300.10253 is its [latest build](https://learn.microsoft.com/windows/release-health/windows11-release-information).
- Microsoft offers an installation image (ISO) of [26H2](https://www.microsoft.com/software-download/windows11). The page does not name its build, so it may be older.
- Build 26300.10253 comes with the update [KB5143899](https://support.microsoft.com/help/5143899) of 2026-12-11. It can probably also be had as a separate file, for an installation without a network. This has to be confirmed before a download.

**So a matching machine looks possible (INFERRED).** Only the hash of `smss.exe` on the finished machine decides it. Images that others have built are not used.

## Before the first change

1. Record the build, and the version and SHA-256 of `smss.exe`, `ntdll.dll` and `ntoskrnl.exe`.
2. Compare `smss.exe` with the host. **If it is another file, stop.** Copy it to the private folder, read the same places, and write new predictions. The predictions below hold only for
   the same file.
3. Save all values of the key `SubSystems` as they are.
4. Copy the programs, create the scheduled task [described below](#how-the-requester-gets-into-session-0), shut the machine down, and take **snapshot A**. It has no entry for PIF.

## Programs to write

They are written after approval, as original code in `tests/native/`. **On the host they are only built, never run.** Every run that talks to a Session Manager, and every control that needs special rights, happens on the
test machine.

| Program | Task |
| --- | --- |
| Server | Native program (subsystem 1) that uses only `ntdll.dll`. It makes its port, connects to the Session Manager as the server for image type 7, and accepts the connection that comes back. It writes each step to its own file **before and after** it takes it, directly to the disk. It answers message 3 at once with **a refusal number of its own**. It always ends itself after 30 seconds, with a status of its own |
| Requester | Sends message 4 for a name, and then, if asked, message 3 with a suspended program of subsystem 7, which it ends afterwards. Records its process number, **session, account and whether it is elevated**, and for each step the exact status and time. It sends from a second thread and reports "no reply" after 60 seconds |
| Helper | Starts the server by hand with a native call and can end it at once |
| Observer | Reads the kernel's own events, see below |

The server has three variants. Message 4 carries only a name, so each variant has **its own name, whose registry value holds the command line with the variant**:

| Name | Variant |
| --- | --- |
| `PIF` | Normal |
| `PIFQUIET` | Never connects to the Session Manager |
| `PIFNOPORT` | Connects, but names a port that does not exist, so that the callback fails at once |
| `Posix` | Normal. Only for the name check in R10 |

No variant leaves a callback unanswered, because the Session Manager would wait for ever.

### The observer

A program that waits for the server and then opens it can come too late. So the observer never opens the server. It records events of Windows, from before the request until after the end:

| Source | What it gives |
| --- | --- |
| `Microsoft-Windows-Kernel-Process` | Start and end of each process, with process number, **creation time**, parent, session, image name and **exit code** |
| `Microsoft-Windows-Kernel-Audit-API-Calls`, event 2 | A process asks for the end of another one: number and creation time of the target. The caller should be the process in the header of the event (**C2a must show this**) |

The host describes both in this form (OBSERVED; only the descriptions were read). That they report everything needed is a prediction, and C2 tests it.

One trial is one recording with its own number. All parts must name the same process: the process number and creation time in the start event, in the end event, and in the file of the server if there is one.

**A recording is complete** if Windows reports no lost events, the requester's own start and end are in it, and every server that started also has an end. In the controls, the helper takes the place of the requester.

| What is seen about the start | Result |
| --- | --- |
| Complete recording with a start event | **Started** |
| Complete recording, no start event, no file of a server, **and** an error as the exact status of a known step | **Refused.** This is a real result, whether it was predicted or not. The step and the status are recorded |
| No start event, but the requester got success or no reply, or there is a file of a server | **Inconclusive.** Something is missing, and nothing explains it |
| The recording is not complete | **Inconclusive** |

A trial is also inconclusive if more than one server starts for one request, or if the requester had another session or account than the case demands. **An inconclusive trial never counts for or against a prediction.**

### The order of events

The requester, the server and the recording use the same clock, the performance counter of Windows. Each trial notes the order of these events: request to end the server, reply to message 4, message 3 sent, message 3 received, reply to message 3, end of the server. If two times
are too close to decide, the order is "not shown".

**The reply can come before the server is gone.** The Session Manager asks for the end, removes the record, and only then replies (static). Such a request [only starts the end](https://learn.microsoft.com/windows/win32/api/processthreadsapi/nf-processthreadsapi-terminateprocess) of
another process (documented). So a server that still exists at the moment of the reply is **expected**, if the request to end it came before.

## What is scored

There is no single sign for "registered". Each point gets its own result: yes, no or not shown.

| Point | Yes only if |
| --- | --- |
| **1. Started by the Session Manager** | The start event names the first Session Manager as the parent |
| **2. Callback completed** | The server received a connection request from the Session Manager, and its accept call returned success. If its file ends between the two, the result is "arrived, completion not shown" |
| **3. Server ended** | The end event has the same process number and creation time. The exit code is recorded |
| **4. Ended by the Session Manager** | The request to end it comes from the process of the Session Manager. If this event is missing, **who ended it stays UNKNOWN** |
| **5. Later handoff reached the server** | Message 3 is in the file of the server, **and** the requester got the refusal number of the server. With only one of the two, the result is "arrived, answer not shown" or "not shown" |

- The success of the connecting call, the success of message 4 and exit code 0 are recorded, but **none of them proves a registration**, alone or together. R11 is there to show why.
- **Point 5 proves that the server could be reached at that moment, and no more.** What happens to the server later is reported separately, from points 3 and 4 and the order of events.
- **"Registered" is only claimed with point 5. "Kept" is only claimed if the server then also ends by itself** after its 30 seconds, with its own status and without a request from outside. It holds for this time only.
- With points 1 to 4 and without point 5, the report says: "the Session Manager connected back and then ended the server".

## Cases

The predictions are fixed before the run. A difference is explained before anything is corrected.

### Controls

| Case | Setup | Predicted result |
| --- | --- | --- |
| C1 | Server started by the helper, as administrator | Runs 30 seconds and ends with its own status. Nobody connects back |
| **C2a** | The helper starts the server and ends it **at once** with status 0, without waiting for a sign of it | Start, end, exit code 0 and the helper as the caller are all recorded, **in 20 of 20 trials**. The file of the server may be missing |
| **C2b** | The server ends itself as its first step, with its own status | Start, end and this status are recorded in 20 of 20 trials. No other process asks for the end |
| C3 | The server by `CreateProcess`, with and without the flag for a protected process | With: error 577 (invalid signature). Without: error 129 (wrong subsystem), as [tested on the host](SUBSYSTEM-ENTRY.md#tested-start) for another native program |

**R4 is not run before the start, the end and the exit code were recorded in all trials of C2a and C2b.** If only the caller is missing in C2a, R4 may run, but point 4 is then always "not shown".

**C3 does not replace a test of `Required`.** It only shows how `CreateProcess` treats our program with its own flag. The Session Manager uses another call and asks for a certain level of protection. Error 577 is a prediction. Any other number is recorded as it is.

### Registration

| Case | Requester | Setup | Predicted result |
| --- | --- | --- | --- |
| R1 | LocalSystem, session 0 | No entry. Message 4 for `PIF` | `0xC0000034` as the reply, no server |
| R2 | LocalSystem, session 0 | The four entries are made, **no restart yet**. Message 4 for `PIF` | Still `0xC0000034`. The lists are read only at the start of Windows |
| R3 | None | Restart | Windows starts normally. **After the sign-in**, no server runs, and there is no file of a server. All values and both lists are in the registry as they were written |
| **R4** | **LocalSystem, session 0** | **Message 4 for `PIF`** | **Points 1 to 4 yes: the server starts in session 0, the Session Manager connects back and ends it with exit code 0. The requester gets success** |
| R5 | **The same process as in R4** | Message 3, directly after the reply of R4 | Point 5 no. `0xC00000FE`: no server of this type in session 0. This holds even if the server has not quite ended, because its record is already removed |
| R6 | As R4 | R4 and R5 a second time, **without** a restart | The same, if the second close did no harm. Any other result is recorded and not counted against R4 |
| R7 | LocalSystem, session 0 | Message 4 for `PIFQUIET` | No callback. The server ends by itself after 30 seconds with its own status. Only then the requester gets `0xC0000001` |
| R8 | Administrator, elevated, in the user's session | Message 4 for `PIF` | The server runs in session 0, but nobody connects back. It ends by itself, and the requester gets `0xC0000001`. The Session Manager notes the server under the session of the requester, but looks for it in the session where it runs |
| R9 | Ordinary user | Message 4 for `PIF` | `0xC0000022` **already when the connection is opened**. Message 4 is never sent, and no server starts. The same number as a reply to message 4 would be another result |
| R10 | LocalSystem, session 0 | Message 4 for `Posix`, then for `PIF` in the same run of Windows | `Posix`: `0xC0000034`, no server. `PIF`: starts as in R4. So only this one name was dropped, and the list itself was read |
| **R11** | LocalSystem, session 0 | Message 4 for `PIFNOPORT` | **Point 2 no, but points 1, 3 and 4 yes, with exit code 0, and the requester gets success.** So success and exit code 0 do not prove a callback |

**Session of R5.** The Session Manager looks for the server in the session of the process that asks (static). R4 notes the server under session 0, so R5 must come from session 0 too. From another session, `0xC00000FE` would say nothing. No case here makes the same lookup
succeed, so R5 supports R4 only together with the end event.

**Limit of R3.** R3 only shows that Windows still starts and that no server is left. A server that started and ended during the start of Windows could be missed. Its file would show it, but a missing file proves nothing, because the disk may not have been ready for writing. A recording of the start of Windows would need
one more change of the registry, so it is not planned. By the code, a server from `Optional` starts only after message 4 (static).

**`Required` is not tested.** The expected result is a Windows that does not start. Nothing in this plan replaces that test.

### How the requester gets into session 0

Through a **scheduled task** with the name `PIF-Test`. It runs as LocalSystem, only on demand, and starts the requester with the case that is written in a file. An elevated administrator creates it before snapshot A. It needs no password and no service. The
requester records its session and account, so a wrong one is noticed.

### Start and end of each repetition

| Cases | Repetitions | Starting state |
| --- | --- | --- |
| C1, C3 | 3 each | One run of Windows from snapshot A |
| C2a, C2b | 20 each | As C1 |
| R1 | 3 | Snapshot A |
| R2, R3 | 1 each | Snapshot A, in this order. Then the machine is shut down, and **snapshot B** is taken. It has the four entries |
| **R4 with R5** | **10** | **Each one from snapshot B with a new start of Windows** |
| R6 | 3 | Directly after an R4 with R5 that went as predicted |
| R7, R8, R9 | 3 each | Snapshot B. The three trials of a case may share one run of Windows |
| R10, R11 | 3 each | Each one from snapshot B with a new start of Windows |

**Before each trial:** no server and no program of a former trial runs, there is no file of a server that the trials do not explain, and the recording is on. **After each trial:** wait for the end of the server and of the requester, stop the recording, check it for lost events, and copy the files out. Then go back to the snapshot, where the table asks for a
new start.

### When to stop

The Session Manager is critical to Windows. **After any of these, no case is repeated and no new case is started before the cause is explained:**

- The requester reports "no reply" after 60 seconds.
- In R4, R6, R10 (`PIF`) or R11, a server still runs **5 seconds after the reply**. A server that ends earlier is not a reason to stop, if the request to end it was recorded before the reply. If that request is missing or came later, the trial is finished, and then the work stops. One exception: if C2a has already shown that such requests are not recorded, an end within the 5 seconds with exit code 0 is enough to go on. Point 4 and the order then stay "not shown". A request that **is** recorded after the reply always stops the work. The 5 seconds are chosen, not taken from the code.
- Point 5 is yes in any trial. This is a reason to look closely, not a failure.
- Any server still runs after 40 seconds.
- Windows stops, restarts, does not start, or does not let a user sign in.

Nobody ends a server from outside. It ends itself after 30 seconds at the latest. R5 is always sent directly after the reply, and does not wait for the 5 seconds.

Then: save the files and the recording if possible, note the stop code, and go back to the snapshot. An inconclusive trial alone is no reason to stop. After two in one case, the observer is repaired first.

## What each result means

| Result of R4 and R5 | Meaning | Next |
| --- | --- | --- |
| Points 1 to 4 yes, 5 no with `0xC00000FE`. The request to end the server came before the reply | The Session Manager does not keep a server from `Optional` on this build | Record the place and the build. Go on with the `Debugger` value and the exception port on the same machine |
| Point 5 yes, and the server ends by itself after 30 seconds | The reading was wrong. **The Session Manager can register a PIF server, and kept it for this time** | Test a second server, the end of the server, and a full handoff |
| Point 5 yes, but the server then ends early | **It was registered and could be reached, and was not kept.** Point 4 says who ended it, if this was recorded. The reading was wrong about the order | Read the path again with the order of events |
| The server ends by itself after 30 seconds, point 5 no | It was not ended, but it was not reached either. Not decided | Read the path of message 3 again |
| The server ends, but the caller is not recorded | The server did not stay. Who ended it is UNKNOWN | If C2a recorded the caller: repair the observer and repeat. If C2a has already shown that callers are not recorded: go on under the exception in [When to stop](#when-to-stop), and point 4 stays "not shown" |
| The callback does not arrive, or its completion is not shown | The end of the server says nothing about a registered server | Compare with R11, and find the cause in the files first |
| **Refused**: complete recording, no start, a known error | The Session Manager did not start this server. This says nothing about what follows a registration | Find the cause by the step and the status |
| The server starts, but ends with an error of its own | Says nothing about the registration | Find the cause in its file |
| **Inconclusive** | Nothing, also not that the server did not start | Repair the observer |
| Windows stops or hangs | Possible, see above | See [When to stop](#when-to-stop) |

No result says anything about another build, about `CreateProcess`, about `Required`, or about a server that runs without a registration.

## Afterwards

Save files, recordings and hashes in the private folder. Go back to snapshot A, and compare the key `SubSystems` and the hashes with the record. Then remove the task and the folder, if the owner keeps the machine.

## Needed from the owner

1. Approval of this plan.
2. The machine: approval to download the Windows 11 image and, if needed, the update, each with its exact name, source and size. Also the licence, and the installation with the owner's own passwords.
3. Approval of exactly these changes on that machine, and nowhere else:
   - the four values `PIF`, `PIFQUIET`, `PIFNOPORT` and `Posix`, and their names in the list `Optional`,
   - one scheduled task `PIF-Test`, which runs as LocalSystem,
   - event recordings, each of which ends with its trial,
   - one folder `C:\PIF-Test` for programs and results,
   - one ordinary test user, restarts and snapshots.

## Open points

- Whether the finished machine has the same `smss.exe`. Likely with the same build, but only the hash decides.
- Whether older or newer builds also end the server. UNKNOWN. Only this file and the one of Windows 8 were read.
- Whether an unsigned native program may start from the Session Manager in the list `Optional`. No check was found on the path, but it was not searched completely.
- Which handle the second close hits, and what this does. UNKNOWN until the test. For this reason R4 always starts with a new Windows.
- Whether the kernel reports every request to end a process. `NtTerminateProcess` contains the call (static), but its conditions were not all read. C2a tests the case that is needed.
