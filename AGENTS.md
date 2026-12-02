# AGENTS.md — `Cut_And_Run_Analysis`

Project-specific rules, invariants, and intentional SDLC harness for Antigravity and CLI agents working in this repository.

## 1. Project Overview & Work Modes

- **Pipeline:** `cutandrun` — modular Nextflow DSL2 (`>=25.10.4`) downstream CUT&RUN peak analysis pipeline (peak calling with MACS2/HOMER, replicate & master peak merging, annotation, differential analysis, deepTools metapeaks/QC, motif discovery with HOMER/MEME STREME, and Python summary plots), consuming upstream outputs from `Cut_And_Run_Nextflow`.
- **Separation of code and experiment state:** This repo is read-only pipeline code. Experiment runs live in external directories copied from `docs/Example_Run/` and pass `-c config/experiment.config`. Never re-add `includeConfig "${launchDir}/config/experiment.config"` to `nextflow.config`.
- **Work Mode Boundary (Prototyping vs. Production):**
  - *Exploration / Prototyping* (`Peak_Count_by_Chromosome.sh`, `Signal_Check_on_chrX.sh`, scratch scripts, spike branches): fast iteration, minimal ceremony.
  - *Production Pipeline* (`main.nf`, `workflows/`, `subworkflows/local/`, `modules/local/`, `conf/`, `lib/`, `bin/`, `docs/Example_Run/`): full Agentic Engineering discipline — explicit spec/intent, deterministic verification, and human approval.

## 2. Intentional SDLC Protocol

1. **Specify & Align (before multi-file or behavioral changes):** State the goal, edge cases, acceptance criteria, and files to touch. Confirm architectural or scientific trade-offs before editing.
2. **Implement within Guardrails:** Follow all runtime, DSL2, bioinformatics, and container invariants below.
3. **Verify (Output + Trajectory):** Run all applicable deterministic checks (Section 6) and verify external dependencies (container tags, Bioconda versions, CLI flags) against live sources—never guess or fabricate them. Report exact commands and outcomes.
4. **Review & Sync:** Use `seqera ai` or `code-reviewer` for first-pass review on substantial changes (saving dated reports such as `review-YYYY-MM-DD.md`), keep `README.md` and `docs/Example_Run/` in sync, and present concise diffs + evidence for human sign-off.
5. **Harness Maintenance:** Treat this file as versioned code. Whenever a recurring failure mode or pipeline/tool gotcha is caught, add a concise 1-line guardrail here so it never repeats.

### Human vs. Agent Ownership
- **Requires explicit human approval:** Biological/statistical defaults (`macs2_*`, `homer_*`, `min_replicate_overlap`, `diff_contrasts`, blacklist/chrM filtering, normalization, motif parameters), DAG/architecture changes, persistent Wave `--freeze` builds, new external dependencies.
- **Autonomous execution (once scoped):** Isolated bug fixes, linting/formatting, config verification, doc/script sync, read-only audits.

## 3. Runtime, Publishing & Config Invariants

- **Explicit experiment config only:** Never `includeConfig` `${launchDir}/config/experiment.config` in `nextflow.config`; always pass `-c config/experiment.config`. Derive default input globs lazily in `main.nf` (`params.input_bam ?: ...`) so experiment overrides are never clobbered.
- **Never read `publishDir` inside the DAG:** Do not read pre-existing peak/annotation/differential files back from `${params.outdir}`. Reuse prior run artifacts only via explicit `params.reuse_from` (default `null`) or Nextflow `-resume`.
- **Resource & retry policy:** Keep `maxRetries = 2` and explicit `resourceLimits` in `conf/base.config`. Preserve attempt-scaled `cpus`, `memory`, and `time`.
- **Docker & container portability:** Keep `docker.runOptions = '-u $(id -u):$(id -g)'` (with `--platform=linux/amd64` only in `emulate_amd64`). Never add manual `-v` bind mounts on `params.*` (they expand to `-v 'null:null'` when unset and break Singularity/cloud executors).
- **No `conda` execution profile:** `modules/local/*/environment.yml` files exist as 1:1 specifications for Wave container builds.

## 4. Pipeline, DSL2, Python & Container Guardrails

- **Strict module isolation:** Processes under `modules/local/` must **never** read `params.*` directly. Pass tool options via `task.ext.args` / `task.ext.args2` / `task.ext.args3` in `conf/modules.config` or explicit `input:` channels.
- **Fail fast on inputs & toggles:** All `params.run_*` toggles default to `false` in `nextflow.config` (enable desired steps explicitly in `experiment.config`). Validate samplesheet, contrasts, and required reference files with `checkIfExists: true` before execution.
- **No deprecated Nextflow syntax:** Declare explicit closure parameters (`{ item -> ... }`) instead of implicit `it`, and prefix unused closure parameters with `_` so `nextflow lint .` stays at 0 errors and 0 warnings.
- **Permanent container URIs only:** Use `community.wave.seqera.io/library/...` (Docker + Singularity) or verified `quay.io/biocontainers` + `depot.galaxyproject.org/singularity` URIs. Never commit ephemeral `wave.seqera.io/wt/<token>/...` URLs.
- **Python `bin/` scripts:** Parse tabular outputs (e.g., HOMER differential/annotation tables) by header name rather than fragile column positions, fail loudly on missing required dependencies (e.g., `pysam`), and never silently fall back from FDR to raw p-values without explicit labeling.
- **Shell script portability:** Scripts in `docs/Example_Run/` must work on Bash 3.2+ under `set -euo pipefail` (guard empty array/`"$@"` expansions with `if [[ $# -gt 0 ]]`).

## 5. Dynamic Skill & Tool Routing

Load specialized procedures on demand rather than duplicating them here:

| Task | Skill / Tool |
| :--- | :--- |
| Nextflow best-practices & bioinformatics audit | `seqera-cli-agent` (`seqera ai --headless "..."`) |
| Building / updating containers & `environment.yml` | `wave-container-freeze` (`.agents/skills/wave-container-freeze`) |
| Adding or refactoring a DSL2 module | `add-nextflow-module` (`.agents/skills/add-nextflow-module`) |
| Multi-file feature / refactor planning | `spec-driven-development` (or `/plan`) |
| Pre-merge code review | `code-review-and-quality` / `code-reviewer` subagent |
| Root-cause debugging | `debugging-and-error-recovery` |
| High-stakes / irreversible logic check | `doubt-driven-development` |
| Commit message formatting | `git-commit-formatter` |

## 6. Definition of Done (Required Verification)

Run all applicable checks before completing changes and report exact commands + outcomes:
- **Nextflow syntax & lint:** `nextflow lint .` (0 errors, 0 warnings).
- **Config resolution** (after editing `nextflow.config` or `conf/*.config`): `nextflow config -flat` across default and affected profiles (`-profile docker`, `-profile singularity`, `-profile docker,arm64`).
- **Shell scripts** (after editing `docs/Example_Run/*.sh` or root helper scripts): `/bin/bash -n <script>`.
- **Containers / packages:** Verify HTTP 200 on Quay.io / Galaxy depot or `succeeded: true` on Wave build status.
