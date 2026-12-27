# Vision

Windows NT was designed to host several operating-system personalities as peer environment
subsystems. The POSIX personality evolved through OpenNT, Interix and SUA, and was then
discontinued. PIF aims to preserve how it worked and to build an independent successor.

## Objectives

- Restore the NT operating-system personality concept.
- Support recompiling portable UNIX source code for Windows.
- Reimplement the POSIX runtime as original, maintainable code with a modern SDK.
- Investigate genuine NT environment-subsystem integration.
- Preserve the architectural knowledge of the discontinued technologies.

The primary ambition is a genuine NT environment subsystem. A conventional user-mode
runtime may be an intermediate, independent deliverable. If the native route is blocked, the
blocking evidence is documented and the owner decides; the objective is not dropped silently.

## Scope

Research is limited to seven subjects:

1. Original Windows NT POSIX subsystem
2. Softway Systems OpenNT
3. Interix
4. Windows Services for UNIX 3.0
5. Windows Services for UNIX 3.5
6. Subsystem for UNIX-based Applications (SUA)
7. Windows NT environment subsystems

Out of scope, including as comparative studies: Project Astoria, Project Islandwood, WSL,
WSA, Pico processes and providers, Megler, Android and its components, Linux ELF or
system-call compatibility, Linux kernel integration, virtualization-based or container-based
compatibility, CPU emulation or translation, and SFU networking or administration products.

The Windows 8 virtual machine is allowed only as a historical reference and test environment.
Any expansion requires explicit approval from the project owner.

## Separate claims

Success in one of these does not establish success in another:

- POSIX API compatibility
- POSIX source compatibility (the primary compatibility objective)
- Historical Interix ABI compatibility (a separate question, to be settled by experiment)
- Native NT environment-subsystem integration
- POSIX standards conformance

## Priorities

1. Correctness
2. POSIX compatibility
3. Native Windows NT integration
4. Maintainability
5. Performance
6. Historical compatibility
7. Portability across supported Windows architectures
