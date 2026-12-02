process SEACR_CALLPEAK {
    tag "${meta.id}"
    label 'process_medium'

    conda "${moduleDir}/environment.yml"

    container {
        if (workflow.containerEngine in ['singularity', 'apptainer'] &&
            !task.ext.singularity_pull_docker_container) {

            return 'oras://community.wave.seqera.io/library/seacr_bedtools_samtools:2c2f228676c13650'
        }

        return task.arch == 'arm64'
            ? 'community.wave.seqera.io/library/seacr_bedtools_samtools:abf2bc76adb8af9c'
            : 'community.wave.seqera.io/library/seacr_bedtools_samtools:5fe5e23d9b2169fe'
    }

    input:
    tuple val(meta), path(bam), path(bai), path(control_bam), path(control_bai)
    path chrom_sizes

    output:
    tuple val(meta), path("${prefix}.*.bed"), emit: peak
    tuple val(meta), path("${prefix}_seacr_merge_ready_peaks.bed"), emit: merge_ready_bed
    tuple val("${task.process}"), val('seacr'), val('1.3'), emit: versions_seacr, topic: versions
    tuple val("${task.process}"), val('bedtools'), eval("bedtools --version | sed 's/bedtools v//'"), emit: versions_bedtools, topic: versions
    tuple val("${task.process}"), val('samtools'), eval("samtools --version | head -n 1 | sed 's/samtools //'"), emit: versions_samtools, topic: versions

    script:
    def seacr_threshold = task.ext.args  ?: '0.01'
    def seacr_norm      = task.ext.args2 ?: 'norm'
    def seacr_mode      = task.ext.args3 ?: 'stringent'
    def effective_norm  = control_bam ? seacr_norm : 'non'
    def has_control     = control_bam ? 'true' : 'false'
    prefix = task.ext.prefix ?: "${meta.id}"
    """
    bam_to_bg() {
        local in_bam="\$1"
        local out_bg="\$2"
        samtools sort -n -@ ${task.cpus} -O bam "\${in_bam}" \\
            | bedtools bamtobed -bedpe -i stdin \\
            | awk 'BEGIN{OFS="\\t"} \$1 == \$4 && \$1 != "." { s = (\$2 < \$5 ? \$2 : \$5); e = (\$3 > \$6 ? \$3 : \$6); if (e > s && (e - s) < 1000) print \$1, s, e }' \\
            | LC_ALL=C sort -k1,1 -k2,2n \\
            | bedtools genomecov -bg -i stdin -g ${chrom_sizes} \\
            > "\${out_bg}"
    }

    bam_to_bg "${bam}" "${prefix}.fragments.bedgraph"

    if [ "${has_control}" = "true" ]; then
        bam_to_bg "${control_bam}" "${prefix}.control.bedgraph"
        SEACR_1.3.sh "${prefix}.fragments.bedgraph" "${prefix}.control.bedgraph" ${effective_norm} ${seacr_mode} "${prefix}"
    else
        SEACR_1.3.sh "${prefix}.fragments.bedgraph" ${seacr_threshold} ${effective_norm} ${seacr_mode} "${prefix}"
    fi

    awk 'BEGIN{OFS="\\t"} !/^#/ && !/^track/ && !/^browser/ && NF>=3 {print \$1, \$2, \$3}' "${prefix}.${seacr_mode}.bed" | \\
        LC_ALL=C sort -k1,1 -k2,2n > "${prefix}_seacr_merge_ready_peaks.bed"

    rm -f "${prefix}.fragments.bedgraph" "${prefix}.control.bedgraph"
    """

    stub:
    def seacr_mode = task.ext.args3 ?: 'stringent'
    prefix = task.ext.prefix ?: "${meta.id}"
    """
    touch ${prefix}.${seacr_mode}.bed
    touch ${prefix}_seacr_merge_ready_peaks.bed
    """
}
