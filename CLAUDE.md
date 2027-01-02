# Project PIF: working instructions

PIF researches, preserves and independently reimplements the Windows NT POSIX
environment subsystem and its successors (OpenNT, Interix, SUA). The goal is native
POSIX application support on modern Windows NT.

Start each session by reading [docs/PROGRESS.md](docs/PROGRESS.md). It holds the current
state, blockers and next tasks. Update it at the end of every significant session.

## Scope: only these seven subjects

1. Original Windows NT POSIX subsystem
2. Softway Systems OpenNT
3. Interix
4. Windows Services for UNIX 3.0
5. Windows Services for UNIX 3.5
6. Subsystem for UNIX-based Applications (SUA)
7. Windows NT environment subsystems

Excluded, including for comparison: Project Astoria, Project Islandwood, WSL 1 and 2, WSA,
Pico processes and providers, Megler, Android/AOSP/ART/Bionic, Linux ELF or system-call
compatibility, Linux kernel integration, virtualization or containers as a compatibility
method, CPU emulation or translation, and SFU networking or administration products.

Expanding the scope needs explicit approval from the project owner. The primary ambition is
a genuine NT environment subsystem. A user-mode runtime is an intermediate deliverable, and
must not silently replace that ambition.

Keep these claims separate; success in one proves nothing about another: POSIX API
compatibility, source compatibility, Interix ABI compatibility, native subsystem
integration, standards conformance.

Priorities, in order: correctness, POSIX compatibility, native NT integration,
maintainability, performance, historical compatibility, portability.

## Hard rules

- The Windows 8 VM is the behavioural reference. Use read-only inspection and ordinary
  application-level tests only. Do not change its SUA installation, boot configuration,
  system files, kernel settings or Session Manager configuration.
- No experimental drivers and no disabling of platform protections, on the VM or the host.
- Never commit Microsoft binaries, SDK files, decompiler output, proprietary symbols or
  credentials. Private material belongs in `D:\Projects\PIF-Research\`.
- Write original code from observed behaviour and interface contracts. Do not translate
  decompiled functions, and do not claim clean-room development.
- Never invent undocumented APIs, structures, signatures or version compatibility.
- Label significant findings CONFIRMED, OBSERVED, INFERRED, HYPOTHESIS or UNKNOWN.
- Do not push to GitHub or choose a licence without the owner's approval.
- Do not install or require Ghidra. Use REA with IDA Pro.
- Everything in the repository is written in English.

## Working here

- D: is exFAT and records no file ownership, so Git needs `-c safe.directory=D:/Projects/PIF`
  on each command unless the owner adds the exception globally.
- Filesystem-semantics tests must run on an NTFS volume, never on D:. See decision 0002.
- Connection details for the VM, and the tool for reaching it, are in
  `D:\Projects\PIF-Research\notes\ENVIRONMENT.local.md`. With the owner's explicit permission,
  an agent may use the owner-designated password file to sign in to the reference VM.
  Never display, log, copy to another file or commit the password.
- On the VM, work on copies in a temporary directory and remove them afterwards.
- `tools/inventory/Get-SuaInventory.ps1` runs on the VM and must stay compatible with
  PowerShell 3.0.
- `tests/reference/` must stay strict C89 so the historical SUA compilers accept it.
- New runtime code uses C++17 or later, CMake and MSVC, and every feature has tests.
