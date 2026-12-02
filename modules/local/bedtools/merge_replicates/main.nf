process BEDTOOLS_MERGE_REPLICATES {
    tag "${meta.id}"
    label 'process_single'

    conda "${moduleDir}/environment.yml"

    container {
        if (workflow.containerEngine in ['singularity', 'apptainer'] &&
            !task.ext.singularity_pull_docker_container) {

            return 'https://community-cr-prod.seqera.io/docker/registry/v2/blobs/sha256/52/52d3fbb86c48b8c39a989733ca97bfd84cf665a9ab279be7cfbbb36f5a53c46a/data'
        }

        return task.arch == 'arm64'
            ? 'community.wave.seqera.io/library/bedtools:2.31.1--75125a2043340431'
            : 'community.wave.seqera.io/library/bedtools:2.31.1--897920cd303d6413'
    }

    input:
    tuple val(meta), path(beds)
    val min_overlap

    output:
    tuple val(meta), path("${prefix}_replicated_peaks.bed"),      emit: bed
    tuple val(meta), path("${prefix}_replicated_peaks.meta.tsv"), emit: metadata
    tuple val("${task.process}"), val('bedtools'), eval("bedtools --version | sed -e 's/bedtools v//g'"), emit: versions_bedtools, topic: versions


    script:
    def args = task.ext.args ?: ''
    prefix = task.ext.prefix ?: "${meta.id}"
    def bed_list = beds instanceof List ? beds : [beds]
    def n_replicates = bed_list.size()
    def requested_min = min_overlap as int
    def effective_min = n_replicates < requested_min ? n_replicates : requested_min
    def relaxed = effective_min < requested_min
    """
    awk 'BEGIN{OFS="\\t"} NF>=3 {print \$1, \$2, \$3, FILENAME}' ${beds} > combined_unmerged.bed

    if [ -s combined_unmerged.bed ]; then
        bedtools sort -i combined_unmerged.bed | \\
            bedtools merge -i stdin -c 4 -o count_distinct ${args} | \\
            awk -v min_rep=${effective_min} 'BEGIN{OFS="\\t"} \$4 >= min_rep {print \$1, \$2, \$3}' > ${prefix}_replicated_peaks.bed
    else
        touch ${prefix}_replicated_peaks.bed
    fi

    n_peaks=\$(wc -l < ${prefix}_replicated_peaks.bed | tr -d ' ')
    printf 'condition\\ttarget\\tpeak_mode\\tn_replicates\\trequested_min_overlap\\teffective_min_overlap\\toverlap_relaxed\\tn_replicated_peaks\\n' > ${prefix}_replicated_peaks.meta.tsv
    printf '%s\\t%s\\t%s\\t%s\\t%s\\t%s\\t%s\\t%s\\n' \\
        '${meta.condition}' '${meta.target}' '${meta.peak_mode}' '${n_replicates}' '${requested_min}' '${effective_min}' '${relaxed}' "\${n_peaks}" \\
        >> ${prefix}_replicated_peaks.meta.tsv
    """

    stub:
    prefix = task.ext.prefix ?: "${meta.id}"
    def bed_list = beds instanceof List ? beds : [beds]
    def n_replicates = bed_list.size()
    def requested_min = min_overlap as int
    def effective_min = n_replicates < requested_min ? n_replicates : requested_min
    def relaxed = effective_min < requested_min
    """
    touch ${prefix}_replicated_peaks.bed
    printf 'condition\\ttarget\\tpeak_mode\\tn_replicates\\trequested_min_overlap\\teffective_min_overlap\\toverlap_relaxed\\tn_replicated_peaks\\n' > ${prefix}_replicated_peaks.meta.tsv
    printf '%s\\t%s\\t%s\\t%s\\t%s\\t%s\\t%s\\t0\\n' \\
        '${meta.condition}' '${meta.target}' '${meta.peak_mode}' '${n_replicates}' '${requested_min}' '${effective_min}' '${relaxed}' \\
        >> ${prefix}_replicated_peaks.meta.tsv
    """
}

