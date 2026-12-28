# M0 reproduction record

2026-12-28 · [Review](../../reviews/M0-REVIEW.md) · [Claim matrix](EVIDENCE-MATRIX.md)

The reviewer used the existing authenticated link. All guest builds, reports and negative cases used
disposable directories on NTFS. Each job removed its own directory. The session was closed after the tests.
Raw results remain in the private link queue under the reviewer job names. Times in those filenames vary. The
archived inventory, build transcripts and reference components are separate evidence. Keep both sets private.

Local evidence identifiers in the private result queue use the prefix below, a timestamp and the result
extension. Inspect the inner build and run status in each transcript. The SSH helper reports the outer script
status independently.

| Check | Private result prefixes |
| --- | --- |
| T1 | `codexinv`, `codexcheck`, `codexmetainfo`, `codexmanifest` |
| T3 | `codexcmp`, `codexowner`, `codexdoc` |
| T4 | `codexfixture` |
| T5 | `codexpipe` |
| T6 | `codexabi`, `codexneg` |
| Q2 | `codexman` |

## T1. Inventory and startup

**PASSED · OBSERVED** on Windows 8 Enterprise x64 build 9200, PowerShell 3.0 x64. Run the
[inventory](../../../tools/inventory/Get-SuaInventory.ps1) with its default pattern and a fresh temporary JSON
path. Compare sorted component hashes with the [inventory table](../interix/COMPONENTS.md) and the private
JSON. All 12 match. The installed SUA feature was enabled. Both the live and archived walks counted 347
subsystem-7 paths with three classification errors and zero traversal errors. A path count can include several
names for one underlying file.

Read `Win32_OperatingSystem.LastBootUpTime` and `Win32_Process` for the server and its parent. The time
difference was about eight seconds. The parent was Session Manager and the server ran in session 0. Query the
driver with `Win32_SystemDriver`. It was running with demand start. The historical process list also records
the session-0 daemons. No driver operation was requested.

**Q11 · OBSERVED** in the live AMD64 SUA component manifest, version 6.2.9200.16384. The servicing instruction
appends `Posix` to the `Required` multi-string. The live list contains it. The following read-only check
distinguishes the installation instruction from the current value. Run in 64-bit PowerShell on the reference
system. Record the component identity, value type, operation and value together. See the private manifest and
metadata job results.

```powershell
$dir = Join-Path $env:SystemRoot 'WinSxS\Manifests'
$pattern = 'amd64_subsystem-for-unix-based-applications_*.manifest'
foreach ($file in Get-ChildItem -LiteralPath $dir -Filter $pattern) {
    $xml = New-Object Xml.XmlDocument
    $xml.XmlResolver = $null
    $xml.Load($file.FullName)
    $xml.DocumentElement.assemblyIdentity | Select-Object name,version,processorArchitecture
    $keys = $xml.SelectNodes("//*[local-name()='registryKey']")
    foreach ($key in $keys) {
        if ($key.keyName -like '*Session Manager\SubSystems') {
            $key.SelectNodes("*[local-name()='registryValue']") |
                Select-Object name,valueType,value,operationHint
        }
    }
}
Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\SubSystems' |
    Select-Object Required,Optional,Posix
```

The installed package supplies a direct explanation for the entry. The individual installation history, origin
of `Optional` and defaults on other releases remain UNKNOWN. This result requires no configuration experiment.

## T2. Binary and evidence checks

**PASSED with one discrepancy · OBSERVED.** On Windows 11 x64, parse the private inventory between its raw
JSON markers and compare it as an object with the processed copy. They matched. For each recorded path, remove
the Windows directory prefix, resolve the corresponding file under the private reference root, hash its bytes
and match the specific path in both tables. Check the architecture, subsystem, descriptions, versions, imports
and exports with MSVC `dumpbin /headers /imports /exports`. All 12 hashes, inventory architectures, subsystem
fields and export counts agreed. The two releases of the C library on this machine share the SDK version
across bitness.

For an independent check, map the import directory RVA to a file offset using the containing section. For each
descriptor use the import lookup table, falling back to the address table when needed. Count nonzero entries
in pointer-sized steps. The driver has one provider and 31 imports. Its 256-byte x64 IAT includes the final
zero slot. Counting every slot gives 32. No delay-import directory was present in the twelve files. Count
function entries and names separately in the export directory. This checks metadata only. [Microsoft PE
format](https://learn.microsoft.com/en-us/windows/win32/debug/pe-format)

## T3. Fresh builds and positive controls

**PASSED · OBSERVED** on the T1 machine with the SUA SDK and VS 2012. Use a new, empty, private NTFS directory
for each run. Copy the [probe](../../../tests/reference/posix_probe.c) with LF line endings. Use a distinct
output for each build. A non-login shell launched by the documented Windows launcher needs the SUA tools on
its path. In the [reference instructions](../../../tests/reference/README.md), prepend `/bin:/usr/bin` to the
inherited path after adding the compiler directories. Verify `whence cc` and the selected compiler before
starting. Set the environment variable shown there and unset the second variable queried by the probe. Keep
the directory empty of probe fixtures.

1. For the direct x86 build, use the sample project's x86 C flags, startup entry, C library and client import
   archive on the probe source. For the wrapper builds use `cc -m x86` and `cc -m amd64` with their matching
   compiler paths.
2. Wait for the script's completion marker after output closes. Read the PE signature at the offset stored at
   0x3c, machine at PE+4 and subsystem at PE+92. Check imports for the two wrapper builds.
3. Compare the ordered lines with [x86](../../../tests/reference/expected/win8-sua-6.2-x86.txt) and
   [amd64](../../../tests/reference/expected/win8-sua-6.2-amd64.txt) after normalizing line endings and the
   terminal newline. Preserve repeated lines and their order. Compare the seven error records separately by
   symbolic constant using the probe's own mapping.
4. Copy the owner's sample source, build command and runner into their own temporary directory. Build Release
   first, then invoke the Release run action. The run action alone expects a previously built executable.

| Build | Machine | Subsystem | Exit | Exact records |
| --- | --- | --- | --- | --- |
| VS 2012 direct x86 | 0x014c | 7 | 0 | 59/59 |
| SUA cc x86 | 0x014c | 7 | 0 | 59/59 |
| SUA cc amd64 | 0x8664 | 7 | 0 | 59/59 |

The two wrapper images directly imported `PSXDLL.dll`. The owner's sample passed all eight named operations
including the child-to-parent byte transfer and wait. The x86 linker emitted a CRT initialization warning. The
smoke tests did not assess initializer coverage. Both the Korn shell and a simple C shell command ran. The
clean non-login launch initially failed to locate `cc` on both targets (127). Both succeeded after adding the
SUA paths. See the private comparison, owner and documentation runs. The archived v2 x86 transcript also
contains two complete exact matches and the archived amd64 transcript contains one.

The following focused replay assumes the private empty NTFS work area described above and a fresh Korn shell.
Put the two expected files outside the work area. Check completion and exit status before comparing output.

```sh
VC="/dev/fs/C/Program Files (x86)/Microsoft Visual Studio 11.0"
export PATH="$VC/VC/bin:$VC/Common7/IDE:/bin:/usr/bin:$PATH"
export C89_COMPILER="$VC/VC/bin/cl.exe"
whence cc || exit 1
unset PIF_PROBE_NEVER_SET
export PIF_PROBE=expected
cc -m x86 -o cc_x86 posix_probe.c || exit 1
./cc_x86 > cc_x86.txt || exit 1
export PATH="$VC/VC/bin/x86_amd64:$PATH"
export C89_COMPILER="$VC/VC/bin/x86_amd64/cl.exe"
cc -m amd64 -o cc_amd64 posix_probe.c || exit 1
./cc_amd64 > cc_amd64.txt || exit 1
```

## T4. Fixture collision

**FAILED · CONTRADICTED** on Windows 8 SUA amd64. In a disposable directory only, seed the two filenames
defined at [lines 27–28](../../../tests/reference/posix_probe.c#L27) with distinct disposable content. Run the
ordinary probe. The first sentinel disappeared. The missing-path open returned descriptor 3, the create
returned 4, the missing-path stat returned success, and the setup failure count and exit code were both zero.
The private fixture run records this. A clean directory is essential until M0-01 is fixed.

## T5. Failed pipe write

**FAILED · OBSERVED** on Windows 8 SUA x86. In a disposable source copy only, replace the first three-byte
pipe write with a simulated failure setting `errno` to `EBADF` and the result to -1. Arm a three-second
`SIGALRM` before it with a handler that calls `_exit(88)`. Leave the read and descriptor order intact. Build
with `cc -m x86`. The watchdog returned 88. The empty pipe retained a writer in the same process. This is a
test of the probe's control flow under fault injection. The original reference runs all completed. See the
private pipe job and the [read rule](https://pubs.opengroup.org/onlinepubs/9799919799/functions/read.html).

## T6. Data model

**PASSED · OBSERVED.** The x64 wrapper build measured 4/8/8 bytes for int, long and pointer. A separate amd64
C program parsed decimal 4294967297 with `strtol`, consumed the input, passed the above-32-bit range checks
and printed the value with `%ld`. The installed wrapper includes a conditional conversion step and a switch to
suppress it. Its source and these results support the default build path. I did not trace the helper in a
running build.

The VS 2012 cross compiler and both installed host x64 MSVC toolsets compiled an assertion requiring a
four-byte long and eight-byte pointer with the wrapper's lower-case data-model macro defined and undefined.
Guest `dumpbin /headers` identified the ordinary startup object and C archive as x86 and the safe startup
object and C library code as AMD64. See the private ABI and negative-control results. Only measured widths and
the specific conversion and formatting case are covered.

## T7. Host format check

**PASSED · OBSERVED** on Windows 11 x64. From temporary NTFS storage compile a freestanding `void entry(void)
{}` with `/c /GS-` and both installed x64 MSVC toolsets. Link with `/NODEFAULTLIB /ENTRY:entry /MACHINE:X64
/SUBSYSTEM:POSIX`. Both linkers emitted value 7 in `dumpbin /headers`. The eight host exports listed in
[Q9](../QUESTIONS.md) were present. No test image was launched on the host. This measures tool and file-format
support. The native launch path is UNKNOWN.

## T8. Inventory boundaries

**FAILED on malformed input · OBSERVED** in 64-bit Windows PowerShell 5.1 on Windows 11 x64, temporary NTFS
root. Reproduce with an empty directory and the inventory's root override. Generate each 158-byte zero-filled
file as follows, with offsets in decimal and integer values little-endian.

| Offset | Width | Value |
| --- | --- | --- |
| 0 | 2 | 0x5a4d |
| 60 | 4 | 64 |
| 64 | 4 | 0x4550 |
| 68 | 2 | 0x8664 |
| 156 | 2 | 7 |

Leave the first file as is. In a second, set offset 88 to 0x20b with width 2. In a third, also set offset 84
to 70 with width 2. All have zero sections. The first two declare zero optional-header bytes. All three
counted as x64 subsystem 7. A plain text control was excluded. No evidence shows that this affected the
reference counts. The host's 32-bit PowerShell policy blocked an independent repeat in that shell.

## T9. Independent checks and limits

**OBSERVED.** Host OS build, installed toolsets, CMake, Git, SSH, SDK directory, IDA installation and the two
volume types agree with the environment inventory. REA answered a read-only configuration request. The
original two decompiler demonstrations lack independent reruns here. On the reference system the feature
state, SDK package, compiler use and shell launches were checked. A separate failed owner project was outside
the successful sample's coverage.

M0 has no host build target. CMake project tests are **NOT APPLICABLE**. Independent reruns of decompilation
and the failed owner project are **NOT TESTED**. The reference population is a single installation. All
comparisons are scoped to the reviewed copies and this machine.
