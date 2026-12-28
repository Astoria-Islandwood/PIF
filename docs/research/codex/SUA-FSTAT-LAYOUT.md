# SUA fstat layout on Windows 8

Independent review of the M0 ABI experiment, 2026-12-28. Scope is the ordinary file path on the
[inventoried build](../interix/COMPONENTS.md#L84). The [historical type measurements](../interix/HISTORICAL-ABI.md#structures)
give names to fields. The machine instructions give offsets and widths. The [21-byte experiment](M0-R3-LOG.md#r3-3-file-layout-and-type-identity)
checks which field the caller actually reads.

## Evidence

**OBSERVED.** On the private Windows 8 copies, REA with IDA Pro identified the x64 PSXLIBC export
`fstat` as a jump through the imported `__fstat`. The x64 psxdll entry exports both names and passes
the caller's output pointer to `_psxDllStat`. On the successful path after `PsxCall`, the client
populates the application's record. I also checked the x86 client independently.

| Build | Structure size / alignment | Owner ID offset / width | File size offset / width |
| --- | ---: | ---: | ---: |
| SUA x86 | 132 / 4 | 20 / 4 | 28 / 4 |
| SUA x64 ordinary | 232 / 8 | 28 / 4 | 40 / 8 |
| x64 caller with rewriting disabled | 132 / 4 | 20 / 4 | 28 / 4 |

All quantities are bytes. The last row describes the caller's interpretation. It still used the x64 library.
For independent reproduction, verify the [component hashes](../interix/COMPONENTS.md#L84), open the private
copies with the IDA provider and inspect these module-relative addresses in hexadecimal.

| Module | Entry or helper RVA | Owner write RVA | Size write RVA |
| --- | --- | --- | --- |
| System32 PSXLIBC.DLL | 4C49E | Forwarded through import | Forwarded through import |
| System32 psxdll.dll | 5E94, 5A48 | 5BE8 | 5C22 |
| SysWOW64 psxdll.dll | 5EDD, 5A88 | 5C8C | 5CA0 |

**CONFIRMED for the tested path.** Both client helpers obtained size data at byte 64 of their respective
intermediate records. The x64 client wrote eight bytes at 40 and the x86 client wrote four at 28.
The x64 owner write used four bytes at 28. The [caller](../../../tests/abi/abi_library.c) deliberately built
with [rewriting disabled](../../../tests/abi/run_abi_probe.sh#L137) selected that same position as its size.
The actual size remained 21 at byte 40. A separate check used a file created by the guest account.
The owner's ID can differ from the caller's ID on other files.

**UNKNOWN.** The complete private record, the meaning and initialization of every reserved field, other
SDK releases, all file kinds and all overflow paths. The measured offsets do not establish a universal
NT file-information format or a requirement to duplicate the original transport.

## Recommendation for the owner and Claude

Preserve the ordinary SUA application contract as the historical reference. Keep the deliberately
mismatched build as a diagnostic. Use the ordinary wrapper when rebuilding the reference program.
Check `long`, `off_t`, structure size, alignment and offsets before linking. An x64 machine tag alone
cannot select a compatible layout. Packing cannot change the width of `off_t`.

For the eventual PIF implementation, specify each supported caller layout independently and convert
the result into that layout in the client. Resolve the file owner's identity according to the agreed
mapping. Check representability before publishing the result. Verify unknown fields against the SDK
and behavior before freezing a public header. The advisor's example omits most of the 232-byte record.

Use a known 21-byte file, a second file of another length with the same owner, a file owned by a
different account where available, and a sparse file larger than the signed 32-bit range. Measure
the reference result and error behavior for each profile before adopting an overflow rule. Check the
bytes surrounding the destination. Repeat separately for each public entry point. Keep the modern
time-width and compiler decisions in [ADR-001](../../decisions/ADR-001-DATA-MODEL.md).
