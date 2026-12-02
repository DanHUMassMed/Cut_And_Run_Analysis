process DEEPTOOLS_METAPEAK {
    tag "${meta.id}"
    label 'process_medium'

    conda "${moduleDir}/environment.yml"

    container {
        if (workflow.containerEngine in ['singularity', 'apptainer'] &&
            !task.ext.singularity_pull_docker_container) {

            return 'https://community-cr-prod.seqera.io/docker/registry/v2/blobs/sha256/ba/ba9641d61acf134c6b989b3af5f25bcd5aadb3faf692a41c00ba4cd25f99032e/data'
        }

        return task.arch == 'arm64'
            ? 'community.wave.seqera.io/library/deeptools:3.5.6--8f196e4fd4d940f7'
            : 'community.wave.seqera.io/library/deeptools:3.5.6--511a2b05870b9ec3'
    }

    input:
    tuple val(meta), path(peaks_bed), path(bigwigs)

    output:
    tuple val(meta), path("${prefix}_matrix.mat.gz"), emit: matrix
    tuple val(meta), path("${prefix}_metapeak_heatmap.pdf"), emit: pdf
    tuple val("${task.process}"), val('deeptools'), eval('computeMatrix --version | sed "s/computeMatrix //g"'), emit: versions_deeptools, topic: versions


    script:
    def matrix_mode = (meta.peak_mode == 'broad') ? 'scale-regions' : 'reference-point'
    def args = task.ext.args ?: ''
    def raw_args2 = task.ext.args2 ?: ''
    def norm_label = (task.ext.norm_label ?: '').toString().replace("'", '')
    def samples_label = (!raw_args2.contains('--samplesLabel') && meta.sample_names)
        ? "--samplesLabel ${meta.sample_names.join(' ')}"
        : (!raw_args2.contains('--samplesLabel') && meta.sample_name ? "--samplesLabel ${meta.sample_name}" : '')
    def plot_title = (!raw_args2.contains('--plotTitle') && norm_label)
        ? "--plotTitle '${meta.id} (${matrix_mode}) | Norm: ${norm_label}'"
        : ''
    def y_axis_label = (!raw_args2.contains('--yAxisLabel') && norm_label)
        ? "--yAxisLabel 'Signal (${norm_label})'"
        : ''
    def args2 = [raw_args2, samples_label, plot_title, y_axis_label].findAll { arg -> arg }.join(' ')
    prefix = task.ext.prefix ?: "${meta.id}"
    """
    computeMatrix ${matrix_mode} \\
        -S ${bigwigs} \\
        -R ${peaks_bed} \\
        ${args} \\
        -p ${task.cpus} \\
        -o ${prefix}_matrix.mat.gz

    plotHeatmap \\
        -m ${prefix}_matrix.mat.gz \\
        ${args2} \\
        -o ${prefix}_metapeak_heatmap.pdf
    """

    stub:
    prefix = task.ext.prefix ?: "${meta.id}"
    """
    echo "" | gzip -c > ${prefix}_matrix.mat.gz
    touch ${prefix}_metapeak_heatmap.pdf
    """
}

