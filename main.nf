#!/usr/bin/env nextflow
/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    CUT&RUN Downstream Peak Analysis Pipeline
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

include { CUTANDRUN } from './workflows/cutandrun'
include {
    loadAndValidateSamplesheet
    validateDiffContrasts
} from './lib/samplesheet'
include {
    resolveInputFiles
    resolveConditionFiles
    resolveTargetFiles
    resolveContrastFiles
} from './lib/resolvefiles'

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    MAIN WORKFLOW Entrypoint
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

workflow {

    main:
    if (!params.experiment || !params.input_dir) {
        error("params.experiment and params.input_dir do not have defaults and must be set via -c config/experiment.config.")
    }

    def any_step_enabled = [
        params.run_macs2_callpeak,
        params.run_homer_findpeaks,
        params.run_seacr_callpeak,
        params.run_epic2_callpeak,
        params.run_filter_peaks,
        params.run_merge_replicate_peaks,
        params.run_merge_master_peaks,
        params.run_homer_annotatepeaks,
        params.run_homer_diffpeaks,
        params.run_deeptools_metapeak,
        params.run_homer_findmotifs,
        params.run_meme_streme,
        params.run_summary_plots
    ].any()

    if (!any_step_enabled) {
        error("All run_* step toggles are false. Enable at least one step in config/experiment.config or on the command line.")
    }

    // Derive default upstream input globs lazily so experiment.config overrides are never clobbered
    def input_bam_glob              = params.input_bam              ?: "${params.input_dir}/05_mapq_filter/*_mapqfilter.bam"
    def input_tagdirs_glob          = params.input_tagdirs          ?: "${params.input_dir}/07_homer/tag_dir/*"
    def input_bigwig_glob           = params.input_bigwig           ?: "${params.input_dir}/${params.active_bigwig_dir}/*.bw"
    def input_trimmomatic_logs_glob = params.input_trimmomatic_logs ?: "${params.input_dir}/01_trim/*_trimmomatic.log"
    def input_bowtie2_logs_glob     = params.input_bowtie2_logs     ?: "${params.input_dir}/03_align/*_bowtie2.log"
    def input_picard_dup_glob       = params.input_picard_dup       ?: "${params.input_dir}/04_dedup/*_dup.txt"
    def input_bam_stats_glob        = params.input_bam_stats        ?: "${params.input_dir}/06_bam_stats/*"

    // Never implicitly read from params.outdir (publishDir). Only reuse prior outputs when
    // params.reuse_from or an explicit params.input_* override is provided.
    def reuse_root                  = params.reuse_from ? params.reuse_from.toString().replaceAll(/\/+$/, '') : null
    def input_sample_peaks_glob     = params.input_sample_peaks     ?: (reuse_root ? "${reuse_root}/09_peaks/${params.active_peak_caller}/*_${params.active_peak_caller}_merge_ready_peaks.bed" : null)
    def input_replicated_peaks_glob = params.input_replicated_peaks ?: (reuse_root ? "${reuse_root}/10_merged_peaks/${params.active_peak_caller}/replicates/*_replicated_peaks.bed" : null)
    def input_peaks_bed_glob        = params.input_peaks_bed        ?: (reuse_root ? "${reuse_root}/10_merged_peaks/${params.active_peak_caller}/master/*_master_peaks.bed" : null)
    def input_annotated_peaks_glob  = params.input_annotated_peaks  ?: (reuse_root ? "${reuse_root}/11_peak_quantification/*_annotated_peaks.txt" : null)
    def input_diff_peaks_glob       = params.input_diff_peaks       ?: (reuse_root ? "${reuse_root}/12_differential_peaks/*_differential_peaks.txt" : null)

    log.info """\
    ========================================================================
     C U T & R U N   P E A K   A N A L Y S I S   P I P E L I N E
    ========================================================================
     experiment                 : ${params.experiment}
     input_dir                  : ${params.input_dir}
     input_bam                  : ${input_bam_glob}
     input_tagdirs              : ${input_tagdirs_glob}
     input_bigwig               : ${input_bigwig_glob}
     reuse_from                 : ${reuse_root ?: 'none (use -resume for cached steps)'}
     outdir                     : ${params.outdir}
     samplesheet                : ${params.samplesheet}
     ----------------------------------------------------------------------
     Active Step Toggles:
       macs2_callpeak           : ${params.run_macs2_callpeak}
       homer_findpeaks          : ${params.run_homer_findpeaks}
       seacr_callpeak           : ${params.run_seacr_callpeak}
       epic2_callpeak           : ${params.run_epic2_callpeak}
       filter_peaks             : ${params.run_filter_peaks} (filter_chrm=${params.filter_chrm}, blacklist=${params.blacklist_bed ?: 'none'})
       merge_replicate_peaks    : ${params.run_merge_replicate_peaks}
       merge_master_peaks       : ${params.run_merge_master_peaks}
       homer_annotatepeaks      : ${params.run_homer_annotatepeaks}
       homer_diffpeaks          : ${params.run_homer_diffpeaks}
       deeptools_metapeak       : ${params.run_deeptools_metapeak}
       homer_findmotifs         : ${params.run_homer_findmotifs}
       meme_streme              : ${params.run_meme_streme}
       summary_plots            : ${params.run_summary_plots}
    ========================================================================
    """.stripIndent()

    //
    // Validate samplesheet.csv and differential contrasts upfront
    //
    def experiment_config = "${launchDir}/config/experiment.config"
    def sheet_ctx         = loadAndValidateSamplesheet(params.samplesheet)
    def contrast_map      = validateDiffContrasts(
        params.diff_contrasts,
        sheet_ctx,
        experiment_config,
        [
            run_diffpeaks      : params.run_homer_diffpeaks,
            allow_unreplicated : params.allow_unreplicated_diff
        ]
    )

    // Warn when IgG control subtraction is enabled on a sheet with mixed controlled/uncontrolled samples
    if (params.use_igg_control && sheet_ctx.referenced_control_ids && sheet_ctx.samples_without_control) {
        log.warn "params.use_igg_control is true, but ${sheet_ctx.samples_without_control.size()} experimental sample(s) have no control_id and will run control-free: ${sheet_ctx.samples_without_control.sort().join(', ')}"
    }

    // Resolve all samples listed in samplesheet.csv (including IgG controls if present)
    // so QC and reporting are independent of peak-calling config toggles like use_igg_control.
    def expected_all_ids = sheet_ctx.all_sample_ids

    //
    // Resolve indexed BAMs from upstream input_dir
    //
    def ch_bam_bai = resolveInputFiles(
        input_bam_glob,
        sheet_ctx,
        ['_mapqfilter.bam'],
        [
            skipEmpty           : true,
            label               : 'BAM file',
            requireBai          : true,
            errorOnUnrecognized : true,
            expectedIds         : expected_all_ids
        ]
    )

    //
    // Resolve HOMER Tag Directories from upstream input_dir
    //
    def ch_tagdirs = resolveInputFiles(
        input_tagdirs_glob,
        sheet_ctx,
        ['_tagdir'],
        [
            type                : 'dir',
            label               : 'HOMER tag directory',
            errorOnUnrecognized : true,
            expectedIds         : expected_all_ids
        ]
    )

    //
    // Resolve BigWig files from upstream input_dir
    //
    def ch_bigwig = resolveInputFiles(
        input_bigwig_glob,
        sheet_ctx,
        ['.bw', '.bigWig'],
        [
            skipEmpty           : true,
            label               : 'BigWig file',
            errorOnUnrecognized : true,
            expectedIds         : expected_all_ids
        ]
    )

    //
    // Resolve optional upstream QC logs (graceful fallback if absent on older upstream runs)
    //
    def upstream_trimmomatic_logs = files(input_trimmomatic_logs_glob, checkIfExists: false)
    def upstream_bowtie2_logs     = files(input_bowtie2_logs_glob, checkIfExists: false)
    def upstream_picard_dups      = files(input_picard_dup_glob, checkIfExists: false)
    def upstream_bam_stats        = files(input_bam_stats_glob, checkIfExists: false)

    //
    // Resolve pre-existing per-sample peak files (only when reuse_from or input_sample_peaks is set)
    //
    def ch_existing_sample_peaks = input_sample_peaks_glob
        ? resolveInputFiles(
            input_sample_peaks_glob,
            sheet_ctx,
            [
                '_filtered_peaks.bed',
                '_macs2_merge_ready_peaks.bed',
                '_homer_merge_ready_peaks.bed',
                '_seacr_merge_ready_peaks.bed',
                '_epic2_merge_ready_peaks.bed',
                '_merge_ready_peaks.bed',
                '_peaks.narrowPeak',
                '_peaks.broadPeak',
                '_peaks.bed',
                '.narrowPeak',
                '.broadPeak',
                '.bed'
            ],
            [label: 'pre-existing sample peak file']
        )
        : channel.empty()

    //
    // Resolve pre-existing condition-merged replicate peaks
    //
    def ch_existing_replicated_peaks = input_replicated_peaks_glob
        ? resolveConditionFiles(
            input_replicated_peaks_glob,
            sheet_ctx,
            ['_replicated_peaks.bed', '.bed'],
            [label: 'pre-existing replicated peak file']
        )
        : channel.empty()

    //
    // Resolve pre-existing master peak files per target
    //
    def ch_existing_master_peaks = input_peaks_bed_glob
        ? resolveTargetFiles(
            input_peaks_bed_glob,
            sheet_ctx,
            ['_master_peaks.bed', '.bed'],
            [label: 'pre-existing master peak file']
        )
        : channel.empty()

    //
    // Resolve pre-existing annotated peak tables
    //
    def ch_existing_annotated_peaks = input_annotated_peaks_glob
        ? resolveTargetFiles(
            input_annotated_peaks_glob,
            sheet_ctx,
            ['_annotated_peaks.txt', '.txt'],
            [label: 'pre-existing annotated peak table']
        )
        : channel.empty()

    //
    // Resolve pre-existing differential peak tables
    //
    def ch_existing_diff_peaks = input_diff_peaks_glob
        ? resolveContrastFiles(
            input_diff_peaks_glob,
            contrast_map,
            sheet_ctx,
            ['_differential_peaks.txt', '.txt'],
            [label: 'pre-existing differential peak table']
        )
        : channel.empty()

    //
    // WORKFLOW: Run CUTANDRUN
    //
    CUTANDRUN(
        ch_bam_bai,
        ch_tagdirs,
        ch_bigwig,
        ch_existing_sample_peaks,
        ch_existing_replicated_peaks,
        ch_existing_master_peaks,
        ch_existing_annotated_peaks,
        ch_existing_diff_peaks,
        upstream_trimmomatic_logs,
        upstream_bowtie2_logs,
        upstream_picard_dups,
        upstream_bam_stats
    )

    onComplete:
    if (workflow.success) {
        log.info "\nPipeline execution completed successfully! Results available in: ${params.outdir}\n"
    } else {
        log.warn "\nPipeline execution completed with errors. Check the logs for details.\n"
    }
}
