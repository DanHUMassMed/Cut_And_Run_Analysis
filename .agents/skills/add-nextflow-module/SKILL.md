---
name: add-nextflow-module
description: >-
  End-to-end checklist for adding or refactoring a DSL2 module in Cut_And_Run_Analysis.
  Use whenever creating a new process under modules/local/, changing module inputs/outputs,
  or modifying publish paths and step toggles.
---

# Add / Refactor Nextflow DSL2 Module (`Cut_And_Run_Analysis`)

## 1. Specify Before Coding
State the process name, subworkflow owner (`peak_calling`, `peak_annotation_and_diff`, `motif_discovery`, or `qc_and_plots`), inputs/outputs, step toggle (`params.run_<step>`), optional `params.reuse_from` fallback behavior, published directory under `${params.outdir}` (`09_peaks`–`15_summary_plots`), and container strategy. Confirm with the user before editing.

## 2. Create / Update the Module (`modules/local/<tool>/<subtool>/`)
- `environment.yml`: Pin exact `conda-forge` / `bioconda` package versions matching the container 1:1.
- `main.nf`:
  - Set `tag "${meta.id}"` and appropriate resource `label` (`process_single`, `process_low`, `process_medium`, `process_high`).
  - **Never read `params.*` inside the process.** Use `task.ext.args`, `task.ext.args2`, `task.ext.args3`, `task.ext.prefix`, or explicit `input:` channels.
  - Use explicit closure parameters (never implicit `it`) and prefix unused parameters with `_`.
  - Emit tool version(s) dynamically to the `versions` topic channel (`topic: versions`).
  - Include a `stub:` block that creates every declared output file/directory.
- If the module calls a Python helper under `bin/`, make it executable (`chmod +x`), parse tables by header name, and fail loudly on missing dependencies.

## 3. Configure Module & Publishing (`conf/modules.config`)
- Wire `ext.args` / `ext.args2` / `ext.args3` from `params.*` closures (using explicit closure parameters).
- Set `publishDir` using `mode: params.publish_dir_mode` and exclude `versions.yml`.

## 4. Wire Parameters, Validation & DAG
- `nextflow.config`: Declare `run_<step> = false` and any tool parameters in `params {}`.
- `main.nf`:
  - Add `params.run_<step>` to the startup `log.info` banner.
  - Resolve any reusable fallback inputs only when `params.reuse_from` is explicitly set (never read from `${params.outdir}`).
- `subworkflows/local/<subworkflow>/main.nf` and `workflows/cutandrun.nf`: Import the module, wire channels, and emit outputs.

## 5. Sync Docs & Example Run
- `README.md`: Update Pipeline Overview, Step Toggles, and Output Directory Structure.
- `docs/Example_Run/config/experiment.config`: Add the new `run_<step>` toggle and any new parameters.

## 6. Verification Gate
Run all applicable checks and report exact results:
```bash
nextflow lint .
nextflow config -flat
nextflow config -flat -profile docker
nextflow config -flat -profile singularity
/bin/bash -n docs/Example_Run/run.sh
```
