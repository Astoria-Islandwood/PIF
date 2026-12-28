# Historical `struct stat` behaviour of SUA x64

This test records what `stat`, `lstat` and `fstat` give a 64-bit program on the Windows 8 SUA, **including results that
are wrong**. The expectations describe the historical reference. They are not a proposal for PIF's modern interface, and
they say nothing about POSIX conformance. The [study](../../../docs/research/interix/SUA-X64-STAT-LAYOUT.md) has the evidence.

## Expected behaviour

| ID | Expectation |
| --- | --- |
| STAT-LAYOUT | The structure has 232 bytes. The calls write bytes 0–3, 8–35, 40–59 and 64–87, and nothing else |
| STAT-DATE | Each of the three times is a signed 32-bit number. From 0 to 2³² - 1 seconds after 1970 it holds the low 32 bits, so it is negative from 2³¹. Outside that range it is 0. The call succeeds |
| STAT-SIZE | `st_size` is the exact length |
| STAT-BLOCKS | `st_blocks` is `((length mod 2³² + 511) mod 2³²) / 512`, rounded down, whatever the space in use. The call succeeds |
| STAT-REQUEST | If the request fails, the result is -1 with the listed `errno`, and no byte of the structure changes |
| STAT-FAULT | If the destination becomes inaccessible within the first 88 bytes, the result is -1 with `errno` 14. The fields before the first one that does not fit, in the client's order, have been written |
| STAT-TAIL | Inaccessible memory from byte 88 on has no effect |

The order of the fields is mode, inode, links, owner, group, size, three times, block size, blocks, attributes,
information, device, special device.

STAT-FAULT and STAT-TAIL describe an invalid buffer in this one implementation. Whether PIF should copy them is open.

## Files

| File | Purpose |
| --- | --- |
| `stat2.c` | The probe. Prints the result, `errno` and changed bytes of every single call |
| `run.sh` | Builds it with SUA's `cc`, once with the static and once with the shared C library, and runs both |
| `make_job.py` | Packs both into one PowerShell script, which creates the test files on NTFS and removes them |
| `audit.py` | Holds the expectations and compares a result with them |

## Run

1. On the host: `python make_job.py job.ps1`.
2. On the reference VM, run `job.ps1` in PowerShell and save its output as `result.txt`. It takes a few seconds. It needs the
   SUA SDK, Visual Studio 2012 and 20 GiB of free space on an NTFS volume. Two files reserve 4 GiB each for that time.
3. On the host: `python audit.py result.txt --self-test`. Only `failures=0` together with `not rejected=0` is a pass.

Results contain numeric owner and file identifiers of the machine, so they are not stored here.
