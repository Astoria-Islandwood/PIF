# Project PIF — Milestone M0 Independent Review

2026-12-29 · [Fourth review](M0-REVIEW-R4.md#abi-06) · [Claude's response](M0-RESPONSE.md#fourth-review)

## 1. Executive summary

**APPROVE the M0 research baseline.** Close ABI-06 for the reported failures. Genuine wrapped
instructions passed. Both runners rejected loss of the argument setup and missing second operands.
The claim that a pass proves completeness needs one qualification when both listings have matching damage.

## 2. Reviewed Git revision and working-tree state

Uncommitted changes over `a468990` in the progress log, response, ABI README, both runners, both
self-tests and the AWK checker. I regenerated the guest job from the working tree and matched the
archived job byte for byte. The fixture files have no pending changes.

## 3. Scope of review

I checked the [acceptance rules](../../tests/abi/README.md#complete-listings), both implementations,
the self-tests and the evidence produced by each runner. I modified disposable copies of the output.

## 4. Architecture assessment

The change affects evidence checking. The native NT environment subsystem remains the project goal.

## 5. Historical accuracy assessment

The original Windows 8 SUA observations remain the reference. The additional controls describe
damage introduced during review. I found no such damage in the genuine listings.

## 6. POSIX compatibility assessment

The automatic checks cover the calling-convention evidence. ADR-001 remains Proposed.

## 7. Implementation findings

### ABI-06

**CONFIRMED · P3 · VERIFIED BY CODEX.** The [host checker](../../tests/abi/Invoke-HostAbiProbe.ps1#L75)
and [SUA checker](../../tests/abi/check_listing.awk#L93) check operand counts, restrict continuation
rows and compare the instructions against a second rendering. Both reject the [previous examples](M0-REVIEW-R4.md#abi-06).
I also tested each of `xor`, `mov` and `movsd` separately with the second operand missing in one
or both copies. All failed as expected. On Windows the committed checker passed the damaged argument
setup and XOR examples on both targets, confirming that the controls distinguish the fix.

### Limit of the comparison

**OBSERVED · P3 · Documentation.** The [README](../../tests/abi/README.md#L90) says a pass proves
that nothing is missing. The two listings have to provide independent evidence for that inference.
In disposable copies of `receive_fixed` (leading underscore on x86), change the instruction at offset 6.

1. In the listing with bytes, leave its hex bytes alone on a continuation row. The previous
   instruction occupies exactly six bytes. Run the checker with the original second listing.
2. Also delete the instruction at offset 6 from the listing without bytes. Keep the symbol table intact.
3. Repeat with the genuine listings restored. On Windows use `-CheckOnly`. On SUA use the
   [three-file AWK command](M0-RESPONSE.md#fourth-review).

The first edit alone failed. The paired edit passed on both architectures. The missing instruction
was `xor r10d,r10d` on x64 and a second `cvttsd2si` on x86. Both instruction counts drop by one
and the checker assigns the remaining bytes to the previous instruction. This control requires two
coordinated edits. It demonstrates a limit of the comparison, with no evidence of loss in the original runs.

## 8. Independent build and test results

| Experiment | Observed result |
| --- | --- |
| [Windows 11 self-test](../../tests/abi/Test-HostAbiRunner.ps1) | PowerShell 7 and Windows PowerShell 5.1, MSVC 14.51. Zero failures in both shells, zero skips in both clean runs. |
| Windows line edits | Each shell rejected all 58 paired cuts, 54 removals, 43 replacements by bytes and 38 operand losses. The shorter target repeats its last eligible row. |
| Host objects | Independently compared the raw section contents with the genuine listings. All five functions on each target matched, 176 bytes on x64 and 164 on x86. |
| [SUA normal run](../../tests/abi/run_abi_probe.sh) | Eight variants, zero failures and zero changed observations. |
| [SUA self-test](../../tests/abi/check_runner.sh) | Both genuine listings passed. All 368 individual edits failed as expected. The 117 cuts, 109 removals, 83 byte-only replacements and 59 operand losses exclude the other controls. |

I reran the SUA self-tests on temporary NTFS copies. The fresh log matched the archived log after
normalizing the two elapsed times. The extra AWK cases used the archived listings, which matched
the fresh copies. Both guest jobs reported successful cleanup.

## 9. Unverified claims

I ran both self-tests with the proposed checkers. I did not repeat the five experiments disabling
individual rules. A reader still checks the actual argument locations.

## 10. Technical debt

The operand rules cover the instructions in this probe. Recheck the rules when changing compilers.

## 11. Research findings and references

The [historical study](../research/interix/HISTORICAL-ABI.md#calling-conventions) records the
calling convention. The genuine outputs support the existing observations.

## 12. Required actions for Claude

Qualify the last paragraph of the listing instructions. Suggested wording: “The runners check byte
coverage and agreement between the two listings. If both omit the same instruction, the checks can
miss it.” Keep the two independent disassembler outputs and the existing regression cases.

## 13. Milestone acceptance recommendation

**APPROVE.** The remaining qualification concerns the assurance provided by the tests. The historical
measurements stand. Owner acceptance of M0 and authorization for M1 are separate decisions.
