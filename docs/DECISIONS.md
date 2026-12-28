# Decision log

Larger decisions have their own file in `decisions/`:

| Record | Status |
| --- | --- |
| [ADR-001: Data model](decisions/ADR-001-DATA-MODEL.md) | Proposed |

"Provisional" means Claude Code made the choice and the project owner has not reviewed it.

## 0001: Keep private research material outside the repository

*2026-12-28. Set by the project owner.*
Reference binaries, IDA databases, traces, raw logs and private notes live in
`D:\Projects\PIF-Research\`. `.gitignore` also blocks binaries and analysis databases.

## 0002: Run filesystem-semantics tests on NTFS only

*2026-12-28. Provisional.*
The repository volume (D:) is exFAT, which has no hard links, ACLs or file ownership. Results
obtained there would describe exFAT rather than PIF or SUA. Tests that involve ownership,
permissions, links or inode numbers must use an NTFS directory, such as one on C:.

## 0003: Add no build system before there is host code to build

*2026-12-28. Provisional.*
M0 produces documentation, a VM-side script and a probe for the historical compiler. None is
built on the host. `CMakeLists.txt` and `CMakePresets.json` arrive with the first host code,
expected in M3.

## 0004: Probes report properties, not identifying values

*2026-12-28. Provisional.*
Reference output may be published. The probe and inventory therefore leave out user names,
host names, product identifiers and environment contents. This also makes runs comparable.
