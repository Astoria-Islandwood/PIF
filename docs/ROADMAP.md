# Roadmap

Every milestone must contribute directly to restoring POSIX application support on
Windows NT. The scope limits in [VISION.md](VISION.md) apply to all of them: no Android, Linux
binary compatibility, virtualization, containers or unrelated operating-system
personalities, unless the project owner explicitly expands the scope.

| Milestone | Goal | State |
| --- | --- | --- |
| M0 | Establish the historical research baseline | Accepted by the owner on 2026-12-29, with the ABI and `struct stat` studies |
| M1 | Reconstruct the Interix/SUA architecture | [Report](milestones/M1-REPORT.md) complete, accepted on 2026-12-31 |
| M2 | Find how modern Windows can register PIF as an environment subsystem and start POSIX programs | Started on 2026-12-31. See [direction](#direction-for-m2) |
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

When all milestones are done, two known limits are [checked again](PROGRESS.md#check-again-after-all-milestones).

Long-term deliverables: PIF Runtime, POSIX SDK, Subsystem Server, Development
Tools, Terminal Integration, Compatibility Test Suite and Architecture Documentation.

## Direction for M2

From Codex's review after M1, passed on by the owner on 2026-12-31. It follows the [vision](VISION.md#objectives).

- The primary target stays a genuine NT POSIX environment subsystem. SUA on Windows 8 is the reference.
- M2 examines two questions on Windows 11: how PIF can be **registered**, and how Windows can **start** a POSIX program through it.
- If a way is blocked, M2 records the exact place and the builds that were checked. One blocked way says nothing about another.
- A runtime or a launcher of PIF's own can be an intermediate milestone. It does not replace the target.
- Only the owner can change the final goal.
- M2 first reads code and changes nothing. A real test of registration changes the configuration of the Session Manager. That is not
  allowed on the host or on the reference VM, so it needs a disposable Windows 11 machine and the owner's approval.

Whether PIF appears in the list of Windows features is a question of installation (M14).
