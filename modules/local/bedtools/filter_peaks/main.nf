process BEDTOOLS_FILTER_PEAKS {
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
    tuple val(meta), path(peaks_bed)
    path blacklist_bed
    val filter_chrm

    output:
    tuple val(meta), path("${prefix}_filtered_peaks.bed"), emit: bed
    tuple val(meta), path("${prefix}_filter_stats.tsv"),   emit: stats
    tuple val("${task.process}"), val('bedtools'), eval("bedtools --version | sed -e 's/bedtools v//g'"), emit: versions_bedtools, topic: versions

    script:
    def args           = task.ext.args ?: ''
    prefix             = task.ext.prefix ?: "${meta.id}"
    def do_chrm        = filter_chrm ? 'true' : 'false'
    def has_blacklist  = blacklist_bed ? 'true' : 'false'
    def blacklist_name = blacklist_bed ? blacklist_bed.getName() : 'none'
    """
    n_input=\$(wc -l < "${peaks_bed}" | tr -d ' ')

    if [ "${do_chrm}" = "true" ]; then
        awk 'BEGIN{FS=OFS="\\t"} \$1 != "chrM" && \$1 != "MT" && \$1 != "MtDNA"' "${peaks_bed}" > step1_chrm.bed
    else
        cp "${peaks_bed}" step1_chrm.bed
    fi

    n_after_chrm=\$(wc -l < step1_chrm.bed | tr -d ' ')

    if [ "${has_blacklist}" = "true" ] && [ -s step1_chrm.bed ] && [ -s "${blacklist_bed}" ]; then
        bedtools intersect -v -a step1_chrm.bed -b "${blacklist_bed}" ${args} > "${prefix}_filtered_peaks.bed"
    else
        cp step1_chrm.bed "${prefix}_filtered_peaks.bed"
    fi

    rm -f step1_chrm.bed

    n_output=\$(wc -l < "${prefix}_filtered_peaks.bed" | tr -d ' ')
    n_removed=\$(( n_input - n_output ))

    printf 'sample_id\\ttarget\\tinput_peaks\\tafter_chrm_filter\\toutput_peaks\\tremoved_total\\tfilter_chrm\\tblacklist_file\\n' > "${prefix}_filter_stats.tsv"
    printf '%s\\t%s\\t%s\\t%s\\t%s\\t%s\\t%s\\t%s\\n' \\
        '${meta.id}' '${meta.target}' "\${n_input}" "\${n_after_chrm}" "\${n_output}" "\${n_removed}" '${do_chrm}' '${blacklist_name}' \\
        >> "${prefix}_filter_stats.tsv"
    """

    stub:
    prefix             = task.ext.prefix ?: "${meta.id}"
    def do_chrm        = filter_chrm ? 'true' : 'false'
    def blacklist_name = blacklist_bed ? blacklist_bed.getName() : 'none'
    """
    touch "${prefix}_filtered_peaks.bed"
    printf 'sample_id\\ttarget\\tinput_peaks\\tafter_chrm_filter\\toutput_peaks\\tremoved_total\\tfilter_chrm\\tblacklist_file\\n' > "${prefix}_filter_stats.tsv"
    printf '%s\\t%s\\t0\\t0\\t0\\t0\\t%s\\t%s\\n' \\
        '${meta.id}' '${meta.target}' '${do_chrm}' '${blacklist_name}' \\
        >> "${prefix}_filter_stats.tsv"
    """
}
