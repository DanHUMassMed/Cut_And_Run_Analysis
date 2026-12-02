# Cut_And_Run_Analysis

Modular **Nextflow DSL2** (`>=25.10.4`) downstream CUT&RUN peak analysis pipeline consuming BAMs, HOMER tag directories, BigWigs, and QC logs produced by `Cut_And_Run_Nextflow`.

## Pipeline Overview

| Stage | Subworkflow | Processes | Output Directory |
| :--- | :--- | :--- | :--- |
| **Peak Calling** | `PEAK_CALLING` | `MACS2_CALLPEAK`, `HOMER_FINDPEAKS`, `SEACR_CALLPEAK`, `EPIC2_CALLPEAK`, `BEDTOOLS_FILTER_PEAKS` | `09_peaks/{macs2,homer,seacr,epic2}` (+ `filtered/`) |
| **Peak Merging** | `PEAK_CALLING` | `BEDTOOLS_MERGE_REPLICATES`, `BEDTOOLS_MERGE_MASTER` | `10_merged_peaks/<caller>/{replicates,master}` |
| **Annotation & Diff** | `PEAK_ANNOTATION_AND_DIFF` | `HOMER_ANNOTATEPEAKS`, `HOMER_GETDIFFERENTIALPEAKS` | `11_peak_quantification`, `12_differential_peaks` |
| **Metapeak & Gene Plots** | `QC_AND_PLOTS` | `DEEPTOOLS_METAPEAK`, `UTIL_PREPARE_GENE_BED`, `DEEPTOOLS_GENE_METAPLOT` | `13_metapeak_plots` |
| **Motif Discovery** | `MOTIF_DISCOVERY` | `HOMER_FINDMOTIFSGENOME`, `MEME_STREME` | `14_motifs/{homer,meme_streme}` |
| **Summary & QC Plots** | `QC_AND_PLOTS` | `PLOT_PEAK_COUNTS`, `PLOT_ANNOTATED_SUMMARY`, `PLOT_DIFFERENTIAL_VOLCANO_MA`, `DEEPTOOLS_PLOTFINGERPRINT`, `DEEPTOOLS_BIGWIG_QC`, `PLOT_FRIP_AND_DEPTH` | `15_summary_plots` |

## Quick Start

This repository contains **read-only pipeline code**. Experiment runs live in external directories copied from `docs/Example_Run/` and pass experiment settings explicitly via `-c config/experiment.config`.

1. Copy `docs/Example_Run/` to a new experiment directory outside this repo.
2. Edit `config/samplesheet.csv` and `config/experiment.config` (set `experiment`, `input_dir`, `outdir`, and enable desired `run_*` toggles).
3. Launch the pipeline:
   ```bash
   ./run.sh
   # or pinned to a git release tag:
   PIPELINE="DanHUMassMed/Cut_And_Run_Analysis" PIPELINE_REVISION="v0.1.0" ./run.sh
   # or directly:
   nextflow -c config/experiment.config run DanHUMassMed/Cut_And_Run_Analysis -r v0.1.0 -profile docker,arm64 -resume
   ```

## Step Toggles

All `run_*` toggles default to `false` in `nextflow.config`. Enable the steps you need in `config/experiment.config`:

- `run_macs2_callpeak`
- `run_homer_findpeaks`
- `run_seacr_callpeak`
- `run_epic2_callpeak`
- `run_filter_peaks`
- `run_merge_replicate_peaks`
- `run_merge_master_peaks`
- `run_homer_annotatepeaks`
- `run_homer_diffpeaks`
- `run_deeptools_metapeak`
- `run_homer_findmotifs`
- `run_meme_streme`
- `run_summary_plots`

To reuse peaks/tables from a previous run directory rather than Nextflow `-resume`, set `params.reuse_from = '/path/to/previous/results'` explicitly (the pipeline never reads back from `${params.outdir}`).

## Repository Structure

```text
Cut_And_Run_Analysis/
├── AGENTS.md                 # Agentic Engineering rules & invariants
├── .agents/skills/           # Repo-local dynamic skills (wave-container-freeze, add-nextflow-module)
├── main.nf                   # Entrypoint, lazy glob derivation, validation
├── nextflow.config           # Global defaults, container profiles, reporting
├── conf/                     # base.config (resources/retries) & modules.config (ext.args/publishDir)
├── workflows/                # Top-level CUTANDRUN workflow
├── subworkflows/local/       # peak_calling, peak_annotation_and_diff, motif_discovery, qc_and_plots
├── modules/local/            # Isolated DSL2 tool modules + 1:1 environment.yml specs
├── lib/                      # Samplesheet, contrast, and input resolution helpers
├── bin/                      # Python plotting & utility scripts
├── assets/homer_ce11/        # Bundled C. elegans ce11 HOMER genome & motif assets
└── docs/                     # User guide, presentation, metromap, and Example_Run template
```

## Documentation & Verification

- Detailed usage: `docs/USERS_GUIDE.md`
- Standard verification checks:
  ```bash
  nextflow lint .
  nextflow config -flat
  nextflow config -flat -profile docker
  nextflow config -flat -profile singularity
  /bin/bash -n docs/Example_Run/run.sh
  ```
