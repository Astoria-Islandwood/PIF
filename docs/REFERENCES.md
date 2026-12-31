# References

"Read" states how far the source was actually consulted, as of 2026-12-31.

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
| R10 | [POSIX.1-2024](https://pubs.opengroup.org/onlinepubs/9799919799/) | M0.4 calls: by the M0 reviewer. Type widths and programming environments: read directly |
| R11 | [ReactOS](https://github.com/reactos/reactos), as an architectural reference only | Not yet |
| R12 | [REA](https://github.com/morluto/rea) | Installed tool used; repository not read |
| R13 | Microsoft, [SFU 3.0 released to manufacturing](https://news.microsoft.com/source/2002/05/08/microsoft-services-for-unix-3-0-microsofts-comprehensive-unix-integration-solution-released-to-manufacturing/), 8 May 2002 | Via a summary |
| R14 | Microsoft, [Features removed or deprecated in Windows Server 2012 R2](https://learn.microsoft.com/en-us/previous-versions/windows/it-pro/windows-server-2012-r2-and-2012/dn303411(v=ws.11)) | Via a summary |
| R15 | Microsoft, [x64 calling convention](https://learn.microsoft.com/en-us/cpp/build/x64-calling-convention) | Via a summary |
| R16 | Microsoft, [Abstract data models](https://learn.microsoft.com/en-us/windows/win32/winprog64/abstract-data-models) | Via a summary |
| R17 | Microsoft, [System settings: Optional subsystems](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/system-settings-optional-subsystems) | Excerpt |
| R18 | Microsoft, [Security options, policy CSP](https://learn.microsoft.com/windows/client-management/mdm/policy-csp-localpoliciessecurityoptions) | Entry on case insensitivity |
| R19 | Microsoft, [Security bulletin MS04-020](https://learn.microsoft.com/security-updates/securitybulletins/2004/ms04-020) | Parts on the POSIX subsystem |
| R20 | Microsoft, [Mapping Posix Identifiers](https://learn.microsoft.com/windows/win32/secmgmt/mapping-posix-identifiers) | Excerpt |

The pages for single Windows functions are linked where they are used, in [DEPENDENCIES.md](research/interix/DEPENDENCIES.md).

R3 is a community-edited wiki hosted by Microsoft, so it carries less weight than R1 or R4.

## Contradictions between sources

| Topic | Conflict | Status |
| --- | --- | --- |
| SFU 3.0 release | R3 says 1999; R8 says May 2002 | Resolved: May 2002. R13 is the primary source. 1999 is the year of the Softway acquisition |
| First NT release with POSIX support | R3 says "since Windows NT 4.0", but also that NT 3.5 was certified under FIPS 151-2 | R3 contradicts itself; the certification implies support before 4.0 |

R14 states that SUA was deprecated in Windows Server 2012 and removed in Windows Server 2012 R2. It does not
mention client editions. For the removal in Windows 8.1 there are only R3, R7 and R9, which are not primary
sources.
