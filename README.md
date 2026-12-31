# Project PIF

**Bringing back the lost treasure of Windows NT.**

PIF researches, preserves and independently reimplements the historical Windows NT POSIX
environment subsystem and its successors: OpenNT, Interix and the Subsystem for UNIX-based
Applications (SUA). The goal is a genuine POSIX environment subsystem for modern Windows NT:
Windows recognizes a POSIX program and starts it through PIF, as Windows 8 did through SUA.

**Status:** milestones M0, the research baseline, and M1, the architecture study, are complete and accepted. There is no runtime to use yet.
See [progress](docs/PROGRESS.md) and the [M0 report](docs/milestones/M0-REPORT.md).

| Document | Contents |
| --- | --- |
| [Vision](docs/VISION.md) | Purpose, scope and priorities |
| [Roadmap](docs/ROADMAP.md) | Milestones M0 to M14 |
| [Architecture](docs/ARCHITECTURE.md) | What is known about the original, and the candidates for PIF |
| [Windows 11 study](docs/research/windows11/SUBSYSTEM-ENTRY.md) | How Windows 11 registers subsystems and starts programs |
| [Environment](docs/ENVIRONMENT.md) | Verified host and reference environment |
| [Decisions](docs/DECISIONS.md) | Decision log |
| [Data model proposal](docs/decisions/ADR-001-DATA-MODEL.md) | ADR-001, not yet accepted |
| [References](docs/REFERENCES.md) | Sources and how far each has been read |
| [Research questions](docs/research/QUESTIONS.md) | Open question register |

No licence has been chosen, so no permission to reuse this code is granted yet.

This repository contains no Microsoft binaries, SDK files or decompiled code. PIF is not
affiliated with or endorsed by Microsoft.
