# Roadmap

Every milestone must contribute directly to restoring POSIX application support on
Windows NT. The scope limits in [VISION.md](VISION.md) apply to all of them: no Android, Linux
binary compatibility, virtualization, containers or unrelated operating-system
personalities, unless the project owner explicitly expands the scope.

| Milestone | Goal | State |
| --- | --- | --- |
| M0 | Establish the historical research baseline | Accepted by the owner on 2026-12-29, with the ABI and `struct stat` studies |
| M1 | Reconstruct the Interix/SUA architecture | [Report](milestones/M1-REPORT.md) complete, accepted on 2026-12-31 |
| M2 | Evaluate modern NT environment-subsystem feasibility | Not started |
| M3 | Implement the minimal independent POSIX runtime | Not started; needs architecture review |
| M4 | Filesystem and file descriptor semantics | Not started |
| M5 | Process lifecycle and IPC | Not started |
| M6 | Signals and POSIX threading | Not started |
| M7 | Terminal, TTY and shell compatibility | Not started |
| M8 | POSIX SDK and compiler integration | Not started |
| M9 | Prototype native subsystem integration | Depends on M2 findings |
| M10 | POSIX conformance and performance testing | Not started |
| M11 | Port representative open-source UNIX applications | Not started |
| M12 | Investigate historical Interix executable compatibility | Not started |
| M13 | Evaluate Windows ARM64 support | Not started |
| M14 | Installation, packaging and distribution | Not started |

Long-term deliverables: PIF Runtime, POSIX SDK, Subsystem Server (if feasible), Development
Tools, Terminal Integration, Compatibility Test Suite and Architecture Documentation.
