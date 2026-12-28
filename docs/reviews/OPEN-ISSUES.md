# Open issues

All entries originate in [M0](M0-REVIEW.md#7-implementation-findings). The reproduction record uses
[T1–T9](../research/codex/RESEARCH-LOG.md). Each issue is OPEN at the reviewed revision.

| ID | Severity | State | Evidence and impact | Required correction and verification |
| --- | --- | --- | --- | --- |
| M0-01 | P1 | OPEN | [Probe lines 27–28, 137–160, 210](../../tests/reference/posix_probe.c#L137). T4 deleted a pre-existing sentinel. A second file changed the results and consumed an extra descriptor. | Use a unique private NTFS directory and exclusive creation. Remove only owned files. Test existing sentinels and concurrent runs. |
| M0-02 | P2 | OPEN | [Probe lines 225–245](../../tests/reference/posix_probe.c#L225). T5 reached the watchdog on a failed write. Endpoint closure failures can also invalidate the following reads and writes. | Check transfer and close prerequisites, abort dependent operations, release owned endpoints. Repeat fault injection with a deadline. |
| M0-03 | P2 | OPEN | [Reference instructions lines 17–30](../../tests/reference/README.md#L17). T3 found that both builds fail in the documented non-login shell with its initial search path. | Document a complete shell environment, isolated work directory, completion check and comparison against the correct fixture. Verify from a fresh launch on both architectures. |
| M0-04 | P2 | OPEN | [Architecture lines 44–64](../ARCHITECTURE.md#L44) and [components lines 38–50](../research/interix/COMPONENTS.md#L38). T2 and T3 show distinct application and library dependencies. The transport table combines evidence from different endpoints. | Separate direct imports, observed launch behaviour and hypotheses. Identify a matched pair of endpoints before attributing ALPC to normal application traffic. |
| M0-05 | P3 | OPEN | [Components line 43](../research/interix/COMPONENTS.md#L43). T2 found 31 driver imports against 32 in the table. | Count entries up to the zero thunk. Reconcile the table with two independent counts. |
| M0-06 | P3 | OPEN | [Inventory lines 23–41, 94–98](../../tools/inventory/Get-SuaInventory.ps1#L23). T8 counted three malformed files as POSIX images. | Validate declared header extent and magic before counting. Test malformed and genuine PE32 and PE32+ inputs. |

The [M0 report](M0-REVIEW.md#7-implementation-findings) gives reproduction steps, expected outcomes and
regression checks. The owner decides acceptance. Each correction needs an independent rerun.
