# PIF independent reviews

| Milestone | Reviewed revision | Recommendation | Follow-up |
| --- | --- | --- | --- |
| [M0 historical baseline](M0-REVIEW.md) | [First commit](M0-REVIEW.md#2-reviewed-git-revision-and-working-tree-state) | REQUEST CHANGES | [Open issues](OPEN-ISSUES.md) |
| [M0 corrections](M0-REVIEW-R2.md) | `7befedc` | APPROVE WITH CONDITIONS | [Six verified corrections](OPEN-ISSUES.md#original-m0-findings) |
| [M0 ABI addendum](../research/codex/ABI-REVIEW.md) | `7befedc` | REQUEST CHANGES | [ABI findings](OPEN-ISSUES.md#abi-addendum) |
| [M0 and ABI corrections](M0-REVIEW-R3.md) | [Working tree over `7befedc`](../research/codex/M0-R3-LOG.md#r3-1-snapshot) | APPROVE | [Two P3 follow-ups](OPEN-ISSUES.md#abi-addendum) |
| [M0 SUA x64 stat study](M0-STAT-REVIEW.md) | [Working tree over `ec1fba8`](M0-STAT-REVIEW.md#2-reviewed-git-revision-and-working-tree-state) | APPROVE | [Evidence qualifications](OPEN-ISSUES.md#sua-x64-stat-study) |
| [M0 stat and ABI verification](M0-REVIEW-R4.md) | [Working tree over `adada8b`](M0-REVIEW-R4.md#2-reviewed-git-revision-and-working-tree-state) | APPROVE | [ABI-06 remains open at P3](M0-REVIEW-R4.md#abi-06) |
| [M0 ABI-06 verification](M0-REVIEW-R5.md) | Working tree over `a468990` | APPROVE | [All seven ABI corrections verified](OPEN-ISSUES.md#abi-addendum) |

## Review session log

2026-12-29 · M0 follow-up. Codex verified the remaining ABI-06 cases on Windows 11 and Windows 8 SUA.
The fresh guest log reproduced the saved results. A paired edit exposed a [limit of comparing the two listings](M0-REVIEW-R5.md#limit-of-the-comparison).

2026-12-28 · M0 follow-up. Codex verified STAT-01 through STAT-03 at `adada8b` and ABI-07 in the
working tree. Both Windows shells passed the supplied tests. Additional controls showed that raw
bytes can replace the instructions describing argument setup. [Evidence and reproduction](M0-REVIEW-R4.md#7-implementation-findings)

2026-12-28 · M0 addendum. IDA confirmed all 15 field stores. Independent analysis reproduced 395 checks
and verified both successful protected-page sweeps. The original x64 behaviour is the recommended
historical reference. ADR-001 stays Proposed. The owner has paused work before M1.
[Findings and handoff](M0-STAT-REVIEW.md#7-implementation-findings)

2026-12-28 · Third review. Codex verified ABI-01 through ABI-05 and INV-01. Eight SUA variants and four
MSVC variants reproduced the records. New controls exposed partial listings and invalid compiler metadata
that passed validation. The owner can accept M0 and authorize M1. ADR-001 remains Proposed.
[Evidence](../research/codex/M0-R3-LOG.md) · [Review](M0-REVIEW-R3.md)

2026-12-28 · Second review. The reference runner passed 30 checks, detected 18 failures in the historical
control and rejected the invalid compiler setup. The inventory retained all 12 matching hashes. Independent
guest and host ABI runs reproduced the data model. Negative controls exposed false passes in the ABI checks.
[ADR-001](../decisions/ADR-001-DATA-MODEL.md) remains Proposed. The owner decides M0 acceptance and the start of M1.
[Experiment record](../research/codex/M0-R2-LOG.md) · [Answers for the owner](../research/codex/ABI-REVIEW.md#answers-to-the-four-adr-questions)

2026-12-28 · M0. Independently rebuilt the sample and three probe variants, repeated the inventory, checked
private copies, compared the results with POSIX and inspected the installed startup manifest. Two negative
experiments exposed unsafe file cleanup and an unbounded read. Owner acceptance and the start of M1 remain
pending.

- [Reproduction record](../research/codex/RESEARCH-LOG.md)
- [Evidence and historical sources](../research/codex/EVIDENCE-MATRIX.md)
- [Research questions and design trade-offs](../research/codex/OPEN-QUESTIONS.md)

Claude owns the implementation reports and progress log. Record fixes by issue ID and revision. Codex will
repeat each acceptance check before marking a fix verified.
