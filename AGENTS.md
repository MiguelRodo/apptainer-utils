# Maintaining Apptainer launches

- Keep the subcommands and installed `apptainer-*` names on the same code path. Preserve argument boundaries, exit status and ordinary behavior for unlabelled SIFs.
- The launcher discovers images and binds storage. The image configures R paths and the project chooses its restore policy. Native shell setup belongs to setupmjr. Do not add host-wide R exports or run a package restore implicitly.
- Only the exact versioned storage label enables automatic scratch binding. Respect caller settings, existing binds and opt-out. Keep scratch private and executable. Never hide the baked `/renv/cache` or share project libraries across incompatible environments.
- Exercise launcher changes with `bash test.sh`. For runtime changes, follow the three-SIF test in the README and verify cache reuse, namespace loading and unchanged locks. Record whether tests used real SIFs, simulated commands or a cluster.
- `docs/guide.qmd` includes the README. Update that source and the shorter `docs/index.qmd` as appropriate, then run `quarto render docs`.
