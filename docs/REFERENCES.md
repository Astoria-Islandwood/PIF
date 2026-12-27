# References

"Read" states how far the source was actually consulted, as of 2026-12-28.

| ID | Source | Read |
| --- | --- | --- |
| R1 | S. Walli, *OPENNT: UNIX Application Portability to Windows NT via an Alternative Environment Subsystem*, USENIX NT 1997. [PDF](https://www.usenix.org/legacy/publications/library/proceedings/usenix-nt97/full_papers/walli/walli.pdf) | Section 4 in full; rest by keyword search |
| R2 | Microsoft, [PE Format](https://learn.microsoft.com/windows/win32/debug/pe-format) | Subsystem field and values |
| R3 | TechNet Wiki archive, [POSIX and UNIX Support in Windows](https://learn.microsoft.com/en-us/archive/technet-wiki/10224.posix-and-unix-support-in-windows) | In full, except figures |
| R4 | Microsoft, [SUA Overview, Windows Server 2008 R2](https://learn.microsoft.com/en-us/previous-versions/windows/it-pro/windows-server-2008-r2-and-2008/cc771470(v=ws.11)) | In full |
| R5 | Microsoft, [/SUBSYSTEM linker option](https://learn.microsoft.com/cpp/build/reference/subsystem-specify-subsystem) | Excerpt |
| R6 | Microsoft, [Utilities and SDK for SUA, Windows 8](https://www.microsoft.com/en-us/download/details.aspx?id=35512) | Search summary only |
| R7 | ret2, [Subsystem POSIX experiment, 2017](https://blog.ret2.io/2017/09/20/subsystem-posix/) | Via a summary |
| R8 | Wikipedia, [Interix](https://en.wikipedia.org/wiki/Interix) | Via a summary |
| R9 | Wikipedia, [Windows Services for UNIX](https://en.wikipedia.org/wiki/Windows_Services_for_UNIX) | Via a summary |
| R10 | [POSIX.1-2024](https://pubs.opengroup.org/onlinepubs/9799919799/) | Not yet |
| R11 | [ReactOS](https://github.com/reactos/reactos), as an architectural reference only | Not yet |
| R12 | [REA](https://github.com/morluto/rea) | Installed tool used; repository not read |

R3 is a community-edited wiki hosted by Microsoft, so it carries less weight than R1 or R4.

## Contradictions between sources

| Topic | Conflict | Status |
| --- | --- | --- |
| SFU 3.0 release | R3 says 1999; R8 says May 2002 | Unresolved. 1999 is also the year R3 and R8 give for the Softway acquisition, so R3 may have merged the two |
| First NT release with POSIX support | R3 says "since Windows NT 4.0", but also that NT 3.5 was certified under FIPS 151-2 | R3 contradicts itself; the certification implies support before 4.0 |

R3, R7 and R9 agree that SUA was removed in Windows 8.1. R3 cites a Microsoft page for this
that has not been read.
