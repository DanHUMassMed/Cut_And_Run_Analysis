process EPIC2_CALLPEAK {
    tag "${meta.id}"
    label 'process_medium'

    conda "${moduleDir}/environment.yml"

    container {
        if (workflow.containerEngine in ['singularity', 'apptainer'] &&
            !task.ext.singularity_pull_docker_container) {

            return 'https://depot.galaxyproject.org/singularity/epic2:0.0.54--py312hdcc493e_0'
        }

        return task.arch == 'arm64'
            ? 'community.wave.seqera.io/library/epic2:0.0.54--aaf85862e15039db'
            : 'quay.io/biocontainers/epic2:0.0.54--py312hdcc493e_0'
    }

    input:
    tuple val(meta), path(bam), path(bai), path(control_bam), path(control_bai)
    path chrom_sizes

    output:
    tuple val(meta), path("${prefix}_epic2_peaks.tsv"), emit: peak
    tuple val(meta), path("${prefix}_epic2_merge_ready_peaks.bed"), emit: merge_ready_bed
    tuple val("${task.process}"), val('epic2'), eval("epic2 --version | sed 's/epic2 //'"), emit: versions_epic2, topic: versions

    script:
    def args = task.ext.args ?: ''
    prefix = task.ext.prefix ?: "${meta.id}"
    def control_arg = control_bam ? "--control ${control_bam}" : ''
    """
    epic2 \\
        --treatment ${bam} \\
        ${control_arg} \\
        --chromsizes ${chrom_sizes} \\
        ${args} \\
        --output ${prefix}_epic2_peaks.tsv

    awk 'BEGIN{OFS="\\t"} !/^#/ && !/^Chromosome/ && NF>=3 {print \$1, \$2, \$3}' "${prefix}_epic2_peaks.tsv" | \\
        LC_ALL=C sort -k1,1 -k2,2n > "${prefix}_epic2_merge_ready_peaks.bed"
    """

    stub:
    prefix = task.ext.prefix ?: "${meta.id}"
    """
    touch ${prefix}_epic2_peaks.tsv
    touch ${prefix}_epic2_merge_ready_peaks.bed
    """
}
