# Response to the M1 reviews

## Step 1: kernel driver

2026-12-29. Author: Claude. Reviewed: the working tree over `a75c30a`. The owner passed on Codex's review as text and
approved its recommendations. All five findings were checked against the files and the private listings, and all are correct.
Two of them needed more than the requested correction. The corrections are ready for Codex to verify.

| ID | Severity | Correction | Check and result |
| --- | --- | --- | --- |
| M1-DRV-01 | High | The runner ([`runner.sh`](../../tests/compat/lib/runner.sh), called by [`run.sh`](../../tests/compat/sua-open-file-state/run.sh)) stops on failed preparation and does not run a failed build. A result needs exit status 0, the right pointer width, the last line, and 43 observations on both sides. The runner and the PowerShell job return 1 on any failure, missing result or timeout. | The three requested cases are self-tests in the runner. As whole jobs on the VM, no compiler, two 32-bit builds, an empty record and one wrong line each gave exit code 1. |
| M1-DRV-02 | Medium | The probe checks each `F_GETFL` result before the bit test. Only `ENOENT` counts as an absent name. Other errors are reported with their number. | Two fault builds make these calls really fail on SUA. The record then shows `error:9` and `error:20` in exactly the dependent lines. |
| M1-DRV-03 | Medium | Q3 is reworded: the role is answered, the list of operations is partial. The study now has a table of operations that need the record, use it if present, or do not use it. The text on reads of length 0 is corrected. | Each row was read again in the code. **Addition:** the fallback to the server exists only if the *file* handle is missing. If only the driver handle is missing, a direct `read` or `write` fails with `EBADF`. |
| M1-DRV-04 | Medium | The claim that the file handle makes the difference harmless is removed. The study now says that it found no requirement for a driver, describes how a server could keep control of protected values, and leaves protection and crashes open. | **Addition:** the client's driver handle is read-only only as `open` supplies it. After `F_DUPFD` on a descriptor open for writing, and in three other server paths, it has read and write access. So the boundary in SUA is weaker than both the study and the review said. The [outside view](../../tests/compat/sua-fork/README.md) showed both values. Since M1-FORK-05 it also shows which descriptor has which. |
| M1-DRV-05 | Low | The probe records that the first descriptor is below 256. The routes are marked INFERRED and the times OBSERVED. | Final run on the VM: both architectures pass with 43 observations. The ratio given here at first, 1.4 to 1.7, was wrong. See M1-DRV-06. |

**Baseline.** As recommended, both timestamp quirks stay part of the recorded reference, ADR-001 stays Proposed, and the
driver decision is deferred.

**Found while correcting.** In SUA's `ksh`, `stop` is a predefined alias, so a function with that name is a syntax error. A
`diff` command is not installed. The first version of the new runner hit both. The job correctly reported failure each time.

## Step 2: messages and `fork`

2026-12-29. Author: Claude. Reviewed: the working tree over `a75c30a`. The owner passed on Codex's review as text and asked for
the corrections. All seven findings were checked against the code, the private listings and the logs, and all are correct. The
corrections are ready for Codex to verify. Codex found DRV-01 to DRV-04 addressed.

| ID | Severity | Correction | Check and result |
| --- | --- | --- | --- |
| M1-FORK-01 | High | The [probe](../../tests/compat/sua-fork/forkstate.c) waits for each of the 40 children by its ID and requires a normal exit with status 0. Otherwise it names the child and fails. | Self-tests in the runner: one child ends with status 1, or by signal 9. As whole jobs on the VM, both gave exit code 1. |
| M1-FORK-02 | Medium | The [observer](../../tests/compat/sua-fork/observe.ps1) compares each parent ID with the first process, and inspects the handles of all 41 processes. It also asks for the size of each section. The study says that the link between section and mapped region is static. | With made-up data, the grandchild case, a last child without handles, and eight other wrong views are rejected. On the VM, all 41 processes agree. |
| M1-FORK-03 | Medium | Each child reports before it blocks. The observer then takes 10 samples. In each, all 40 children must have a thread that waits for an LPC reply, and the server must have fewer than 40 threads. The conclusion is limited to `read` on a pipe. | 18 threads in all samples, idle and blocked, on x64 and x86. 57 and 40 threads are rejected. **Addition:** not all earlier runs recorded 18 to 18. The last one had 19 for x86. |
| M1-IPC-01 | Medium | The study shows both connect calls, and that the fallback drops the SYSTEM check. The names and types of the five ports are now required. | The 64-bit `ntdll.dll` of the VM exports `NtSecureConnectPort`. Which call ran was not observed. A job that requires a sixth port fails. |
| M1-FORK-04 | Medium | The diagram shows the timer in its own thread, the two outcomes, and parent and child in parallel after the connection. The text gives 250 ms as the default and `EAGAIN` as conditional. | Read again in the code: queue the timer, store the request, resume the child. The handler ends the child only if it is still not connected. |
| M1-DRV-06 | Low | The [table](../research/interix/DEPENDENCIES.md#cost-of-the-server-path) now covers all six complete runs, with median and range, and names the two outliers. The cost of a request for times only is UNKNOWN. | The old range came from two selected runs. The ratios are 1.35 to 4.46. **Addition:** the clock has steps of about 15 ms. |
| M1-DESIGN-01 | Medium | Replacing the transport is a HYPOTHESIS. The study lists what `fork` needs besides the clone. The [dependency table](../research/interix/DEPENDENCIES.md#messages-and-process-creation) separates documented interfaces from what stays open: the calling thread, delivery of faults, and subsystem integration. | The linked pages for local RPC and named pipes give a process ID and name no thread ID. |

Two qualifications from the review are included: a direct transfer of length 0 can return 0 before the missing driver handle
matters, and the old test did not show which descriptor had which access. The second is now tested: 30 children keep only the
descriptor from `open`, 10 only the one from `F_DUPFD`.

**Found while correcting.** The first process has a third driver handle, with access `12019f`. The new observer found it, and the
job failed until the handle got its own expected line. In the control with `fork` in place of `vfork`, the first process has no
such handle (both OBSERVED). That it belongs to the inherited standard output, and that the server supplies it at the first
write, is INFERRED from this control and the code. Corrected after M1-DRV-07.

**Sources of the timing table**, in the private logs: `m1-filestate/run2`, and in `m1-filestate-r2` the runs `run2`, `run3`,
`run5` (first outlier), `final` (second outlier) and `again`. Excluded, because they are not comparable: `m1-filestate/run1`,
which used an older timing loop, and the broken jobs, which used 1,000 calls. `run2` in `m1-filestate-r2` failed as a job
because of a missing `diff` command, after its measurements were complete.

## Step 2: second review

2026-12-29. Author: Claude. The owner passed on Codex's second review of step 2 as text. It verified M1-FORK-01, M1-FORK-04,
M1-IPC-01, M1-DRV-06 and M1-DESIGN-01, and reported three findings. All three were checked against the code and are correct. The
corrections are ready for Codex to verify.

| ID | Severity | Correction | Check and result |
| --- | --- | --- | --- |
| M1-FORK-05 | Medium | The [observer](../../tests/compat/sua-fork/observe.ps1) requires 41 different section objects, each shared with the server. Each child opens a file whose name says which descriptor it still has. The observer finds this name among the child's own handles and compares it with the child's driver access. | Made-up data: two siblings with one section, swapped access, a missing marker and a repeated marker are rejected. On the VM, a copy in which children 0 and 39 swap descriptors but not names keeps all totals at 30 and 10, and fails. |
| M1-FORK-06 | Medium | The observer takes the server's process ID once, stops unless there is exactly one server, and uses this ID for all samples. Each of the ten samples needs 1 to 39 server threads and 40 waiting children. The ten idle samples are checked for the server too. | Made-up data: 0, no value, or 40 threads in one sample, and 39 waiting children in one sample, are rejected. The real sampling function gives 0 for a missing process and for one with another name. On the VM, a copy that loses the server in sample 4 fails. |
| M1-DRV-07 | Low | The explanation with standard output and the first write is marked INFERRED in the [study](../research/interix/DEPENDENCIES.md), the [test](../../tests/compat/sua-fork/README.md) and above. The access mask and the difference between the two runs stay OBSERVED. | All places that name `12019f` were read again. |

**Limits.** The swap and the missing server sample were tested in whole jobs. Two processes with one section cannot be made with an
ordinary program, so that case was tested only with made-up data. The marker name is what the child reports about itself, after
it checked which of the two descriptors is still open.

**Found while correcting.** The server had 17 threads in these runs, not 18 as before. The study now gives the numbers per run.

## Step 2: acceptance

2026-12-29. Codex's third review verified M1-FORK-05, M1-FORK-06 and M1-DRV-07, and recommended accepting step 2. The owner
accepted it and asked for one correction before the commit.

| ID | Severity | Correction | Check and result |
| --- | --- | --- | --- |
| M1-FORK-07 | Low | The observer collects the child numbers from the marker names under both prefixes and requires 0 to 39, each once. Any other set is printed and fails. | Made-up data: number 39 changed to 99, number 00 used again under the other prefix, and a child with two markers are rejected. On the VM, the job passed, and the copies with number 99, with number 00 twice and with swapped descriptors failed. |

## Step 3: first review

2026-12-30. Author: Claude. The owner passed on Codex's review of step 3 as text. It closed M1-FORK-07 and reported six findings.
All six were checked against the code and the logs and are correct.

| ID | Severity | Correction | Check and result |
| --- | --- | --- | --- |
| M1-ROUTE-01 | Medium | The [observer](../../tests/compat/sua-call-route/observe.ps1) identifies a server thread by its ID and start time. If a thread ends or its count goes back, the case is `unclear`. | Made-up data: an ended thread, a reused thread ID, and a count that goes back while another grows are rejected. A copy of the job in which one thread disappears fails on the VM. |
| M1-ROUTE-02 | Medium | The names of the cases are compared, in order, in both expected files and in the output of the program. | Made-up data: a missing, extra, renamed, repeated or moved name is rejected. Two copies of the job, with a repeated name in `expected-routes.txt` and in the output, fail on the VM. |
| M1-RT-01 | Medium | The [study](../research/interix/RUNTIME.md#how-a-function-reaches-the-server) says that the client keeps a copy of the user and group IDs, used by `access`, while the functions that return IDs ask the server every time. The branches for different IDs and `/net` are marked as known from the code only. | Read again in the code. |
| M1-RT-02 | Medium | The classes are described as valid only under their stated exclusions. A second table counts all paths: 365 of the 467 functions have some path to the server, 102 have none. | Counted again without the exclusions. |
| M1-RT-03 | Low | 59 names, not 58. The statements about other users of `psxdllsvr.dll` are limited to what the scans covered. Common source and locale ownership are INFERRED. | Export and import tables compared again. |
| M1-RT-04 | Low | The request before a wait can be skipped by an early return, and tracing adds others. The result for `stat` and `fstat` is an average of thread switches. | Read again in the code. |

## Step 3: second review

2026-12-30. Codex ran the corrected job itself on the VM, where it passed, and reported two findings. Both are correct.

| ID | Severity | Correction | Check and result |
| --- | --- | --- | --- |
| M1-ROUTE-03 | Medium | `expected-routes.txt` may contain only `local` and `server`. Anything else stops the job. In addition, an `unclear` measurement always fails, whatever is expected. | Host: 47 checks in PowerShell 5.1 and 7. VM: the copy from the review, with a missing thread and `getenv unclear`, now fails. It also fails with the check of the file switched off. `getenv unclear` alone fails too. |
| M1-RUNTIME-01 | Low | The [study](../research/interix/RUNTIME.md#which-functions-go-where) names the runs behind its figures and gives totals over 5000 calls. It no longer says that each call caused a switch. | All logs were read again. In the seven passing runs, local cases reach at most 15 and server cases at least 5007. The first two runs alone reach 12. The empty function reaches 15 as well. |

**Re-check.** Codex verified M1-ROUTE-03 and M1-RUNTIME-01, found no remaining blocker and recommended accepting step 3.

## Step 4: first review

2026-12-31. Author: Claude. Reviewed: the working tree over `7b4d275`. The owner passed on Codex's review as text. All five
findings were checked against the files, the private listings and Microsoft's documentation, and all are correct. The corrected
test then passed twice on the VM.

| ID | Severity | Correction | Check and result |
| --- | --- | --- | --- |
| M1-LIFE-01 | High | Before each use, the [observer](../../tests/compat/sua-process-life/observe.ps1) compares the creation time and the full path on the handle it uses, and requires the expected parent. Only the handle for the one case that ends a process has the right to do so. All handles are closed. | Each job first refuses another pair with the same file name, a changed creation time, a wrong parent and a parent that is younger than its child. On the host, each removed check is noticed. On the VM, so are the checks of path and creation time. |
| M1-LIFE-02 | High | Each case reports the signals sent and handled and how the child ended. These lines are compared. A `kill` that fails is not counted. | Host: `handled 0`, `sent 99` and a deleted line are refused. VM: a copy that sends nothing to itself fails with `sent 0 handled 0`. |
| M1-LIFE-03 | Medium | Only 0 counts as "did not run". The [study](../research/interix/PROCESS-MODEL.md#signals) gives the totals and their runs, and calls the sequence static. The claim about most signals is removed. | The observer now also prints what NT says about the wait of the program's thread before and after the signals. In between, the state stays INFERRED. |
| M1-LIFE-04 | Medium | The full `pid_t` is compared. New cases: a group leader that does not lead the session, with and without an orphaned group, Win32 exit codes 300 and `0x4099FF0F`, `exit(15)` seen from outside, and pending signals of the process and of the thread. The order rule names both sets. Labels in other rows were narrowed too. | The five new results inside programs were predicted from the code, and all were right in the first run. A copy with exchanged cases fails in exactly six lines. |
| M1-LIFE-05 | Low | The [table](../research/interix/DEPENDENCIES.md#signals-exec-and-exit) names `QUEUE_USER_APC_FLAGS_SPECIAL_USER_APC` and gives the limits for special APCs only. | Compared with Microsoft's page. The alternative stays untested. |

**Found while correcting.** A Win32 program that itself exits with `0x4099FF0F` looks to its parent like one that `SIGTERM` ended.

## Step 4: second review

2026-12-31. Codex ran the corrected job itself on the VM, where it passed, and recommended closing M1-LIFE-01, 02, 04 and 05. Two
points stayed open.

| ID | Severity | Correction | Check and result |
| --- | --- | --- | --- |
| M1-LIFE-06 | Medium | The two directories were removed 14 seconds after the listing that the review names. The shared [runner](../../tests/compat/lib/job.py) now retries its cleanup for up to 150 seconds, and a directory that stays is a problem of the job. | Host: with a program that runs in the directory for some seconds, the old runner leaves it and the new one removes it. With a limit that is too short, the job reports the directory. VM: three jobs that fail on purpose removed their directories after 61, 27 and 42 seconds. A listing afterwards found none, and no process. All four tests that use the runner passed. |
| M1-LIFE-03 | Medium | The placeholders were filled in while the review ran: the totals are in the [study](../research/interix/PROCESS-MODEL.md#signals), the broken copies in the [test page](../../tests/compat/sua-process-life/README.md). The progress entry with 61 and 16 describes the earlier form of the test and now says so. | Searched for all placeholders: none left. The totals now cover seven runs, with Codex's run and the last one, which widened one range slightly. |

**Found while correcting.** `callroute`, the program of step 3, waited for its observer without a limit. After a failure it would
have kept its directory in use for ever. It now gives up after about 30 seconds.

**Re-check.** Codex verified M1-LIFE-06 from the saved VM results, calculated the ranges of M1-LIFE-03 again from all seven runs,
found no remaining blocker and recommended accepting step 4. The VM runs with the new runner are Claude's.

## Last step: first review

2026-12-31. Author: Claude. Reviewed: the working tree over `900a46c`. The owner passed on Codex's review as text. It confirmed the
main finding on Windows 11 and reported five findings. All five were checked against the files, the VM logs and Microsoft's
documentation, and all are correct.

| ID | Severity | Correction | Check and result |
| --- | --- | --- | --- |
| M1-LAUNCH-01 | Medium | The [observer](../../tests/compat/sua-launch/observe.ps1) reports the recorded NT parent, not a maker. Creation by the server is marked static and the step from `/bin/loginenv` INFERRED. Only `WAIT_TIMEOUT` means "running". Any other result except the end of the process stops the job, and each job first tests this. | Host: the self-test passes in PowerShell 5.1 and 7, and finds the old code. VM: a copy with a handle that may not wait fails with "the wait failed". With the old code and no self-test, the same copy passes, which shows the defect. |
| M1-LAUNCH-02 | Medium | The program reports "leads its process group". SUA has no `getsid`, so the session cannot be read directly. The [study](../research/interix/PROCESS-MODEL.md#launch-from-windows) marks the rule for the end of `posix.exe` as static and names what was measured. | Export list of `psxdll.dll` searched. The corrected test passed twice on the VM, on x64 and x86. |
| M1-DEP-01 | Medium | The [list](../research/interix/DEPENDENCIES.md#dependencies-without-a-supported-interface) has nine entries. The one on waits is removed, because SUA ends only alertable waits and documented functions exist for them. The one on extended attributes is limited to single attributes and names the backup functions. | Compared with Microsoft's pages. The alternatives stay untested. |
| M1-SM-01 | Low | The version of `smss.exe` is 10.0.26100.10248. The comparison is described as exact, with upper and lower case. The result on `CreateProcess` is limited to the 64-bit file. | The fixed version field says 10.0.26100.10248. The first version of the text had used 10.0.26100.1, which PowerShell shows for the installed file. The re-check below explains the number. |
| M1-ARCH-01 | Low | The [architecture](../ARCHITECTURE.md#where-the-boundaries-are) names the exception for each session. The refusal of a second server is limited to the ordinary path, and a connection can fail. | Read again in the code. |

The [M1 report](../milestones/M1-REPORT.md#recommended-next-milestone) now puts passing handles before the more complex probes, as the review advised.

### Last step: re-check

2026-12-31. Codex checked the working tree and the saved VM logs, closed all five findings and recommended accepting M1. It changed each
of the 152 recorded lines, one at a time, and the observer rejected every change. It took the VM results from the saved logs.

It left one minor note: name the file and the tool beside the shorter version number of `smss.exe`.
[Done](../research/interix/DEPENDENCIES.md#windows-11-compared-with-windows-8). The number comes from the language file `smss.exe.mui`, not from
`smss.exe`.

**Acceptance.** The owner accepted M1 on 2026-12-31 and approved the commit and the push. M2 waits for the owner.
