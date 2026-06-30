#!/usr/bin/env nextflow
// Nextflow wrapper around the wf-clone-validation Quarto report builder.
// Runs in a bare public container, installs the report's dependencies at
// runtime (see bin/run_report.sh), renders the report, and publishes the
// HTML + IGV assets to params.outdir.

nextflow.enable.dsl = 2

def helpMessage() {
    log.info """
    wf-clone-validation-report
    ==========================
    Quarto summary report (with embedded IGV.js) for EPI2ME Labs
    wf-clone-validation outputs.

    Usage:
      nextflow run main.nf --outputs <dir> --outdir <dir> [options]

    Required:
      --outputs            Folder of wf-clone-validation outputs to summarise.
      --outdir             Directory to publish the report into. [${params.outdir}]

    Optional:
      --sample_sheet       sample_sheet.csv; resolves per-sample full_reference
                           for the 'aligned to reference' IGV view.
      --reference_fasta    Full reference FASTA (path) for the reference IGV view.
      --title              Report title. [${params.title}]
      --base_url           Base URL hosting IGV assets; blank = relative paths.
      --expected_identity  Identity threshold shown in the header. [${params.expected_identity}]
      --expected_coverage  Coverage threshold shown in the header. [${params.expected_coverage}]
      --container          Docker image to run in. [${params.container}]
      --quarto_version     Quarto version installed at runtime. [${params.quarto_version}]
      --help               Show this message.
    """.stripIndent()
}

process BUILD_REPORT {
    tag "clone-validation-report"
    container params.container
    publishDir params.outdir, mode: 'copy', overwrite: true

    input:
    path outputs
    path qmd
    path render_py
    path sample_sheet
    path reference_fasta

    output:
    path "clone-validation-report.html", emit: report
    path "clone-validation-igv.html",    emit: igv_page
    path "_assets",                       emit: assets

    script:
    """
    export QUARTO_VERSION='${params.quarto_version}'
    export REPORT_TITLE='${params.title}'
    export EXPECTED_IDENTITY='${params.expected_identity}'
    export EXPECTED_COVERAGE='${params.expected_coverage}'
    export BASE_URL='${params.base_url}'
    run_report.sh "${outputs}" "${sample_sheet}" "${reference_fasta}"
    """
}

workflow {
    if (params.help) {
        helpMessage()
        return
    }
    if (!params.outputs) {
        helpMessage()
        error "Missing required parameter: --outputs"
    }

    outputs_ch = Channel.fromPath(params.outputs, type: 'dir', checkIfExists: true)
    qmd        = file("${projectDir}/clone-validation-report.qmd", checkIfExists: true)
    render_py  = file("${projectDir}/render_report.py", checkIfExists: true)
    sheet      = params.sample_sheet    ? file(params.sample_sheet, checkIfExists: true)
                                        : file("${projectDir}/assets/NO_SAMPLE_SHEET")
    reference  = params.reference_fasta ? file(params.reference_fasta, checkIfExists: true)
                                        : file("${projectDir}/assets/NO_REFERENCE")

    BUILD_REPORT(outputs_ch, qmd, render_py, sheet, reference)
}
