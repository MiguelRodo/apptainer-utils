# Maintaining Apptainer launches

- Keep the subcommands and installed `apptainer-*` names on the same code path. Preserve argument boundaries, exit status and ordinary behavior for unlabelled SIFs.
- The launcher discovers images and binds storage. The image configures R paths and the project chooses its restore policy. Native shell setup belongs to setupmjr. Do not add host-wide R exports or run a package restore implicitly.
- Only the exact versioned storage label enables automatic scratch binding. Respect caller settings, existing binds and opt-out. Keep scratch private and executable. Never hide the baked `/renv/cache` or share project libraries across incompatible environments.
- Consume only unchanged `R_PACKAGES_AUTO_<variable>` defaults for version 1 in the shared launch path. Only the site or setupmjr assigning a default can mark it. Never infer intent from a path.
- Exercise launcher changes with `bash test.sh`. For runtime changes, follow the three-SIF test in the README and verify cache reuse, namespace loading and unchanged locks. Record whether tests used real SIFs, simulated commands or a cluster.
- `docs/guide.qmd` includes the README. Update that source and the shorter `docs/index.qmd` as appropriate, then run `quarto render docs`.

## Coding and review

For coding and code review, read `.agents/skills/ponytail/SKILL.md` and use full mode by default. Use ultra only when explicitly requested. Repository-specific requirements for correctness, reproducibility, security and validation take precedence.

## Engineering principles

Optimise for operational simplicity, reliability, reproducibility and
recoverability. Assume capable coding agents will maintain the
implementation. Additional implementation complexity is acceptable when
it demonstrably improves these properties or reduces human intervention.
Prefer the simplest design that achieves those outcomes. Avoid unnecessary
coupling, dependencies and failure modes. Preserve deliberate safeguards
unless they are redundant, obsolete or better addressed by a simpler design.

Keep scientific assumptions, statistical methods, data transformations
and analytical decisions transparent, independently testable and
understandable to human researchers.
