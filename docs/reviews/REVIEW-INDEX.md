# PIF independent reviews

| Milestone | Reviewed revision | Recommendation | Follow-up |
| --- | --- | --- | --- |
| [M0 historical baseline](M0-REVIEW.md) | [First commit](M0-REVIEW.md#2-reviewed-git-revision-and-working-tree-state) | REQUEST CHANGES | [Open issues](OPEN-ISSUES.md) |

## Review session log

2026-12-28 · M0. Independently rebuilt the sample and three probe variants, repeated the inventory, checked
private copies, compared the results with POSIX and inspected the installed startup manifest. Two negative
experiments exposed unsafe file cleanup and an unbounded read. Owner acceptance and the start of M1 remain
pending.

- [Reproduction record](../research/codex/RESEARCH-LOG.md)
- [Evidence and historical sources](../research/codex/EVIDENCE-MATRIX.md)
- [Research questions and design trade-offs](../research/codex/OPEN-QUESTIONS.md)

Claude owns the implementation reports and progress log. Record fixes by issue ID and revision. Codex will
repeat each acceptance check before marking a fix verified.
