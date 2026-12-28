# M0 evidence matrix

[Review](../../reviews/M0-REVIEW.md) · [Experiments](RESEARCH-LOG.md) · [Research
questions](OPEN-QUESTIONS.md)

**CONFIRMED** denotes documentation or an independently repeatable check. **OBSERVED** applies to a particular
installation or artifact. **INFERRED** identifies a supported interpretation. **HYPOTHESIS** describes a
proposed mechanism. **UNKNOWN** identifies missing evidence. **CONTRADICTED** identifies a claim that
conflicts with the evidence. Historical claims are bounded by release and publication. Unless indicated, local
observations concern Windows 8 Enterprise x64 build 9200 with the SUA SDK, targeting x86 and amd64. The links
to T1–T9 give local inputs, procedures and limitations.

## Seven historical subjects

| Subject | Evidence and classification | Applicability and limit |
| --- | --- | --- |
| Original Windows NT POSIX | CONFIRMED historically. Walli describes Microsoft's early POSIX.1 subsystem and the limits that motivated Softway's work. [1997 paper §§2.6, 4](https://www.usenix.org/legacy/publications/library/proceedings/usenix-nt97/full_papers/walli/walli.pdf) | NT before the 1997 paper. Earliest shipping build and the exact certification record remain UNKNOWN in this review. |
| OpenNT | CONFIRMED historically. The first utilities shipped in March 1996. The 1997 paper describes the server, session manager, client, LPC, shared memory, first-use default and configurable boot startup. [Walli §§2.6 and 4.1–4.4](https://www.usenix.org/legacy/publications/library/proceedings/usenix-nt97/full_papers/walli/walli.pdf) | NT-era product. The early utilities and later replacement subsystem describe different points in its development. |
| Interix | CONFIRMED historically. Walli dates the Interix 2.1 rebranding to June 1998. Microsoft announced the Softway asset acquisition on September 17, 1999. [Walli retrospective](https://www.usenix.org/legacy/event/usenix01/invitedtalks/walli.pdf) · [Microsoft announcement](https://news.microsoft.com/source/1999/09/17/microsoft-acquires-softway-systems-to-strengthen-future-customer-interoperability-solutions/) | Product lineage. Binary interchangeability across releases remains UNKNOWN. |
| Windows Services for UNIX 3.0 | CONTRADICTED for the 1999 release in R3. Microsoft announced release to manufacturing on May 8, 2002 and described the integration of Interix. [Microsoft SFU 3.0 announcement](https://news.microsoft.com/source/2002/05/08/microsoft-services-for-unix-3-0-microsofts-comprehensive-unix-integration-solution-released-to-manufacturing/) | The announcement gives an expected retail window. The precise retail date remains UNKNOWN. |
| Windows Services for UNIX 3.5 | CONFIRMED historically. On January 15, 2004 Microsoft announced availability and described enhanced Interix and multithreading support. [Microsoft SFU 3.5 announcement](https://news.microsoft.com/source/2004/01/15/microsofts-newest-version-of-windows-services-for-unix-is-now-available-free-of-charge/) | Product-level evidence. Thread and signal behaviour on 3.5 remains unmeasured. |
| SUA | CONFIRMED for package and architecture support. Microsoft describes mixed bitness on Server 2008 R2 and lists the SDK for Windows 8 Enterprise and Server 2012. T1–T3 establish the local build and execution results. [Server overview](https://learn.microsoft.com/en-us/previous-versions/windows/it-pro/windows-server-2008-r2-and-2008/cc771470(v=ws.11)) · [Windows 8 SDK](https://www.microsoft.com/en-us/download/details.aspx?id=35512) | Microsoft documents removal on [Server 2012 R2](https://learn.microsoft.com/en-us/previous-versions/windows/it-pro/windows-server-2012-r2-and-2012/dn303411(v=ws.11)). The exact client removal boundary needs a client-specific source. |
| NT environment subsystems | CONFIRMED historically. Environment clients use personality-specific APIs over NT services. Microsoft assigns value 7 to POSIX CUI. T1 and T3 add parentage, registration and actual reference execution. [Sysinternals](https://learn.microsoft.com/en-us/sysinternals/resources/inside-native-applications) · [PE format](https://learn.microsoft.com/en-us/windows/win32/debug/pe-format) | The [ReactOS session-manager client](https://doxygen.reactos.org/d4/d39/smclient_8c.html) is a design reference for the registration question only. T7 leaves Windows 11 execution UNKNOWN. |

## Windows 8 reference evidence

| Claim | Class | Source and reproduction | Limit |
| --- | --- | --- | --- |
| Inventory identity | OBSERVED | [T1–T2](RESEARCH-LOG.md#t1-inventory-and-startup). Compare 12 hashes on the guest, in private storage and in the published table. Match machine, subsystem, version and exports by path. | The three unreadable paths remain unclassified. Header counting has the [T8 limitation](RESEARCH-LOG.md#t8-inventory-boundaries). |
| Required startup | OBSERVED | [T1](RESEARCH-LOG.md#t1-inventory-and-startup). The AMD64 package appends Posix. Registry, process parent and boot-relative timestamp agree. | The launcher's exact internal decision sequence remains UNKNOWN. |
| Session manager | CONFIRMED for its documented launch function | Installed `SUA/usr/share/man/cat1w/psxrun.1w`, NAME and DESCRIPTION, and [T3](RESEARCH-LOG.md#t3-fresh-builds-and-positive-controls). The command starts an SUA process without a controlling terminal. | Server handshake and debugger use remain UNKNOWN. |
| Earlier component names | CONFIRMED historically | Microsoft's [2007 component file tables](https://learn.microsoft.com/en-us/security-updates/securitybulletins/2007/ms07-053) name the session launcher, driver, alternate client and communication DLL. | File listings give provenance. Windows 8 responsibilities require version-specific evidence. |
| Process creation and transport | OBSERVED for imports, HYPOTHESIS for mechanism | [T2–T3](RESEARCH-LOG.md#t2-binary-and-evidence-checks). The client imports cloning, classic port and section calls. The server and launchers also import ALPC calls. The sample exercised child creation. | A successful child and available exports do not identify the executed branch or a shared section. |
| Driver role | OBSERVED for state, UNKNOWN for necessity | [T1–T2](RESEARCH-LOG.md#t1-inventory-and-startup). Demand-start file-system driver running, device and security imports present. | A per-operation dependency needs a caller, request and result. |
| LP64 | OBSERVED for the default amd64 C build | [T6](RESEARCH-LOG.md#t6-data-model). Compare widths, range, formatting and library machine types with native MSVC. [Microsoft LLP64](https://learn.microsoft.com/en-us/windows/win32/winprog64/abstract-data-models) | Conversions, full struct layout, C++ and the historical ABI need separate tests. |
| Host build | OBSERVED on Windows 11 x64 | [T7](RESEARCH-LOG.md#t7-host-format-check). Both x64 linkers wrote 7 and the listed exports were present. | Functional native dispatch remains UNKNOWN. |

## POSIX comparison for Q7

The reviewer checked the function descriptions, return values and errors in [The Open Group Base
Specifications, Issue 8](https://pubs.opengroup.org/onlinepubs/9799919799/). This is a modern comparison for
the historical installation. For each row the observed platform is Windows 8 SUA x86 and amd64 in
[T3](RESEARCH-LOG.md#t3-fresh-builds-and-positive-controls). Error numbers and localized strings belong to the
reference build. Compare the symbolic error and return value first.

| Probe condition | OBSERVED on SUA | CONFIRMED requirement or remaining gap |
| --- | --- | --- |
| Missing leaf with existing parent | Both calls returned -1 and ENOENT | [open](https://pubs.opengroup.org/onlinepubs/9799919799/functions/open.html) without creation and [stat](https://pubs.opengroup.org/onlinepubs/9799919799/functions/stat.html) agree. |
| Existing file, exclusive create | -1 and EEXIST | [open](https://pubs.opengroup.org/onlinepubs/9799919799/functions/open.html) with both flags agrees. Atomicity under contention remains UNKNOWN. |
| Write-only descriptor, invalidated descriptor | Read, second close and subsequent write returned -1 and EBADF | [read](https://pubs.opengroup.org/onlinepubs/9799919799/functions/read.html), [close](https://pubs.opengroup.org/onlinepubs/9799919799/functions/close.html) and [write](https://pubs.opengroup.org/onlinepubs/9799919799/functions/write.html) agree given successful initial close and no reuse. |
| Pipe without readers, SIGPIPE ignored | -1 and EPIPE | [write](https://pubs.opengroup.org/onlinepubs/9799919799/functions/write.html) and [signal](https://pubs.opengroup.org/onlinepubs/9799919799/functions/signal.html) agree. Ignoring the signal prevents checking its delivery. |
| Regular file and pipe | Nine file bytes and three pipe bytes round-tripped. Both EOF reads returned zero. | [pipe](https://pubs.opengroup.org/onlinepubs/9799919799/functions/pipe.html) and [read](https://pubs.opengroup.org/onlinepubs/9799919799/functions/read.html) cover these states. Partial transfers, interruption and concurrent access remain UNKNOWN. |
| File metadata | Regular file with mode 0644, length 9, one link. Directory identified. | [stat](https://pubs.opengroup.org/onlinepubs/9799919799/functions/stat.html) agrees on the tested properties. Creating 0644 under 022 cannot distinguish an ignored [umask](https://pubs.opengroup.org/onlinepubs/9799919799/functions/umask.html). Try 0666 under 022 and 077. |
| Identity and environment | System name recorded. Stable PID, child reports parent relationship and distinct PID. Real and effective IDs equal here. Set and unset lookups matched. | [uname](https://pubs.opengroup.org/onlinepubs/9799919799/functions/uname.html), [getpid](https://pubs.opengroup.org/onlinepubs/9799919799/functions/getpid.html), [getppid](https://pubs.opengroup.org/onlinepubs/9799919799/functions/getppid.html), [fork](https://pubs.opengroup.org/onlinepubs/9799919799/functions/fork.html), [getuid](https://pubs.opengroup.org/onlinepubs/9799919799/functions/getuid.html) and [getenv](https://pubs.opengroup.org/onlinepubs/9799919799/functions/getenv.html) support these narrow comparisons. Credentials may differ elsewhere. |

All seven deliberate failures agree on the tested preconditions. The sentinel case in
[T4](RESEARCH-LOG.md#t4-fixture-collision) changed those preconditions. The results cover the historical
reference only. PIF behaviour and standards conformance remain UNKNOWN.
