/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    SUBWORKFLOW: PEAK_CALLING
    Step c (MACS2 / HOMER peak calling with optional IgG control pairing)
    Step d (Replicate peak merging & master target peak set generation)
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

include { MACS2_CALLPEAK            } from '../../../modules/local/macs2/callpeak/main'
include { HOMER_FINDPEAKS           } from '../../../modules/local/homer/findpeaks/main'
include { SEACR_CALLPEAK            } from '../../../modules/local/seacr/callpeak/main'
include { EPIC2_CALLPEAK            } from '../../../modules/local/epic2/callpeak/main'
include { BEDTOOLS_FILTER_PEAKS     } from '../../../modules/local/bedtools/filter_peaks/main'
include { BEDTOOLS_MERGE_REPLICATES } from '../../../modules/local/bedtools/merge_replicates/main'
include { BEDTOOLS_MERGE_MASTER     } from '../../../modules/local/bedtools/merge_master/main'
include { isControlTarget           } from '../../../lib/utils'

workflow PEAK_CALLING {

    take:
    ch_bam_bai                   // channel: [ val(meta), path(bam), path(bai) ]
    ch_tagdirs                   // channel: [ val(meta), path(tagdir) ]
    ch_existing_sample_peaks     // channel: [ val(meta), path(peaks_bed) ]
    ch_existing_replicated_peaks // channel: [ val(meta), path(replicated_peaks_bed) ]
    ch_existing_master_peaks     // channel: [ val(meta), path(master_peaks_bed) ]

    main:
    //
    // Pair target samples with optional IgG controls (when params.use_igg_control = true)
    //
    def ch_bam_split = ch_bam_bai.branch { meta, _bam, _bai ->
        control: isControlTarget(meta)
        target:  true
    }

    def ch_control_bam_by_id = ch_bam_split.control
        .map { meta, bam, bai -> [ meta.id, bam, bai ] }

    def ch_macs2_input
    if (params.use_igg_control) {
        def ch_target_bam_branched = ch_bam_split.target.branch { meta, bam, bai ->
            with_ctrl: meta.control_id != null
                return [ meta.control_id, meta, bam, bai ]
            no_ctrl: true
                return [ meta, bam, bai, [], [] ]
        }

        def ch_paired_bam = ch_target_bam_branched.with_ctrl
            .combine(ch_control_bam_by_id, by: 0)
            .map { _ctrl_id, meta, bam, bai, ctrl_bam, ctrl_bai ->
                [ meta, bam, bai, ctrl_bam, ctrl_bai ]
            }

        ch_macs2_input = ch_paired_bam.mix(ch_target_bam_branched.no_ctrl)
    } else {
        ch_macs2_input = ch_bam_split.target
            .map { meta, bam, bai -> [ meta, bam, bai, [], [] ] }
    }

    def ch_tagdir_split = ch_tagdirs.branch { meta, _tagdir ->
        control: isControlTarget(meta)
        target:  true
    }

    def ch_control_tagdir_by_id = ch_tagdir_split.control
        .map { meta, tagdir -> [ meta.id, tagdir ] }

    def ch_homer_input
    if (params.use_igg_control) {
        def ch_target_tagdir_branched = ch_tagdir_split.target.branch { meta, tagdir ->
            with_ctrl: meta.control_id != null
                return [ meta.control_id, meta, tagdir ]
            no_ctrl: true
                return [ meta, tagdir, [] ]
        }

        def ch_paired_tagdir = ch_target_tagdir_branched.with_ctrl
            .combine(ch_control_tagdir_by_id, by: 0)
            .map { _ctrl_id, meta, tagdir, ctrl_tagdir ->
                [ meta, tagdir, ctrl_tagdir ]
            }

        ch_homer_input = ch_paired_tagdir.mix(ch_target_tagdir_branched.no_ctrl)
    } else {
        ch_homer_input = ch_tagdir_split.target
            .map { meta, tagdir -> [ meta, tagdir, [] ] }
    }

    //
    // Step c (1): Calling peaks with MACS2
    //
    def ch_macs2_peaks = channel.empty()
    if (params.run_macs2_callpeak) {
        MACS2_CALLPEAK(ch_macs2_input)
        ch_macs2_peaks = MACS2_CALLPEAK.out.merge_ready_bed
    }

    //
    // Step c (2): Calling peaks with HOMER
    //
    def ch_homer_peaks = channel.empty()
    if (params.run_homer_findpeaks) {
        HOMER_FINDPEAKS(ch_homer_input)
        ch_homer_peaks = HOMER_FINDPEAKS.out.merge_ready_bed
    }

    //
    // Step c (3): Calling peaks with SEACR
    //
    def ch_seacr_peaks = channel.empty()
    if (params.run_seacr_callpeak) {
        def chrom_sizes_seacr = file(params.chrom_sizes, checkIfExists: true)
        SEACR_CALLPEAK(ch_macs2_input, chrom_sizes_seacr)
        ch_seacr_peaks = SEACR_CALLPEAK.out.merge_ready_bed
    }

    //
    // Step c (4): Calling peaks with epic2
    //
    def ch_epic2_peaks = channel.empty()
    if (params.run_epic2_callpeak) {
        def chrom_sizes_epic2 = file(params.chrom_sizes, checkIfExists: true)
        EPIC2_CALLPEAK(ch_macs2_input, chrom_sizes_epic2)
        ch_epic2_peaks = EPIC2_CALLPEAK.out.merge_ready_bed
    }

    //
    // Select active per-sample peaks for Step d (MACS2, HOMER, SEACR, epic2, or pre-existing)
    //
    def valid_callers = ['macs2', 'homer', 'seacr', 'epic2']
    if (!(params.active_peak_caller in valid_callers)) {
        error("Invalid params.active_peak_caller='${params.active_peak_caller}'. Must be one of: ${valid_callers.join(', ')}.")
    }

    def caller_config = [
        macs2: [ enabled: params.run_macs2_callpeak,  peaks: ch_macs2_peaks, toggle: 'run_macs2_callpeak'  ],
        homer: [ enabled: params.run_homer_findpeaks, peaks: ch_homer_peaks, toggle: 'run_homer_findpeaks' ],
        seacr: [ enabled: params.run_seacr_callpeak,  peaks: ch_seacr_peaks, toggle: 'run_seacr_callpeak'  ],
        epic2: [ enabled: params.run_epic2_callpeak,  peaks: ch_epic2_peaks, toggle: 'run_epic2_callpeak'  ]
    ]
    def any_caller_enabled = caller_config.values().any { cfg -> cfg.enabled }
    def selected_caller    = caller_config[params.active_peak_caller]

    def ch_active_sample_peaks = ch_existing_sample_peaks
    if (selected_caller.enabled) {
        ch_active_sample_peaks = selected_caller.peaks
    } else if (any_caller_enabled) {
        def enabled_names = caller_config.findAll { _k, cfg -> cfg.enabled }.keySet().sort().join(', ')
        error("params.active_peak_caller is '${params.active_peak_caller}', but params.${selected_caller.toggle} is false while other peak caller(s) are enabled (${enabled_names}). Enable ${selected_caller.toggle}, switch active_peak_caller, or disable all callers to use pre-existing peaks.")
    }

    //
    // Step c (3): Optional chrM + blacklist filtering before replicate/master merging
    //
    def ch_filter_stats = channel.empty()
    if (params.run_filter_peaks) {
        def ch_blacklist = params.blacklist_bed
            ? file(params.blacklist_bed, checkIfExists: true)
            : []
        BEDTOOLS_FILTER_PEAKS(
            ch_active_sample_peaks,
            ch_blacklist,
            params.filter_chrm
        )
        ch_active_sample_peaks = BEDTOOLS_FILTER_PEAKS.out.bed
        ch_filter_stats        = BEDTOOLS_FILTER_PEAKS.out.stats
    }

    //
    // Step d (1): Merging replicate peak files per condition using bedtools
    //
    def ch_replicated_peaks = ch_existing_replicated_peaks
    def ch_replicated_peaks_meta = channel.empty()
    if (params.run_merge_replicate_peaks) {
        def ch_grouped_condition_peaks = ch_active_sample_peaks
            .filter { meta, _bed -> !isControlTarget(meta) }
            .map { meta, bed ->
                [ [ id: meta.condition, condition: meta.condition, target: meta.target, peak_mode: meta.peak_mode ], bed ]
            }
            .groupTuple(by: 0)
            .map { meta, beds ->
                def n_reps = beds instanceof List ? beds.size() : 1
                def requested_min = params.min_replicate_overlap as int
                def effective_min = Math.min(n_reps, requested_min)
                if (effective_min < requested_min) {
                    log.warn("[PEAK_CALLING] Condition '${meta.condition}' (target: ${meta.target}) has ${n_reps} replicate(s) (< min_replicate_overlap=${requested_min}); relaxing effective_min_overlap to ${effective_min}. Replicate reproducibility filtering is weakened or bypassed.")
                }
                [ meta, beds ]
            }

        BEDTOOLS_MERGE_REPLICATES(
            ch_grouped_condition_peaks,
            params.min_replicate_overlap
        )
        ch_replicated_peaks = BEDTOOLS_MERGE_REPLICATES.out.bed
        ch_replicated_peaks_meta = BEDTOOLS_MERGE_REPLICATES.out.metadata
    }

    //
    // Step d (2): Inclusive master peak set per target/histone mark across conditions
    //
    def ch_master_peaks = ch_existing_master_peaks
    if (params.run_merge_master_peaks) {
        def ch_source_for_master = params.run_merge_replicate_peaks
            ? ch_replicated_peaks
            : ch_replicated_peaks.mix(ch_active_sample_peaks)

        def ch_grouped_target_beds = ch_source_for_master
            .filter { meta, _bed -> !isControlTarget(meta) }
            .map { meta, bed ->
                [ [ id: meta.target, target: meta.target, peak_mode: meta.peak_mode ], bed ]
            }
            .groupTuple(by: 0)

        BEDTOOLS_MERGE_MASTER(ch_grouped_target_beds)
        ch_master_peaks = BEDTOOLS_MERGE_MASTER.out.bed
    }

    emit:
    macs2_peaks           = ch_macs2_peaks
    homer_peaks           = ch_homer_peaks
    seacr_peaks           = ch_seacr_peaks
    epic2_peaks           = ch_epic2_peaks
    active_sample_peaks   = ch_active_sample_peaks
    filter_stats          = ch_filter_stats
    replicated_peaks      = ch_replicated_peaks
    replicated_peaks_meta = ch_replicated_peaks_meta
    master_peaks          = ch_master_peaks
}
