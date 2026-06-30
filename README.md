# wf-clone-validation summary report

An automated [Quarto](https://quarto.org) report that summarizes the outputs of
the EPI2ME Labs [`wf-clone-validation`](https://github.com/epi2me-labs/wf-clone-validation)
pipeline (plasmid / synthetic-construct validation), with per-sample IGV.js
genome browsers embedded.

## Files

| File | Purpose |
|------|---------|
| `clone-validation-report.qmd` | The report template (Python/Jupyter engine). |
| `render_report.py` | Headless wrapper around `quarto render`. |
| `main.nf` / `nextflow.config` | Nextflow wrapper that runs the builder in a container (see [Running via Nextflow](#running-via-nextflow)). |
| `bin/run_report.sh` | Installs the builder's dependencies at runtime, then renders (used by `main.nf`). |
| `README.md` | This file. |

The report covers: the sample pass/fail table (`sample_status.txt`), assembly
length & quality (`*.assembly_stats.tsv`, `*.final.fastq`), pLannotate
annotations (`plannotate.json`, `*.annotations.bed/.gbk`), located inserts
(`*.insert.fasta`), variants vs. a full reference (`*.full_construct.stats/.bcf`),
and IGV.js browsers per sample. Sections that depend on optional pipeline inputs
(primers, full/insert/host references) are skipped automatically when those
files are absent.

## Requirements

- **Quarto** ≥ 1.4 — https://quarto.org/docs/get-started/
- **Python** ≥ 3.9 with:

  ```bash
  pip install pandas numpy plotly biopython pysam
  ```

  `pysam` is optional: it is used to index FASTA files for IGV and to list
  individual variant calls from `.bcf`. Without it those parts degrade
  gracefully (you'll just get the `bcftools stats` summary, and the IGV
  reference view needs a pre-existing `.fai`). `samtools` on `PATH` is used as a
  fallback for FASTA indexing.

## Quick start

From this directory, pass a path to a folder containing the pipeline outputs:

```bash
./render_report.py ./output
```

That produces `clone-validation-report.html` next to the template, plus an
`_assets/igv/` folder holding the files the IGV browsers load.

> **Viewing the IGV embeds.** By default IGV uses **relative paths**, and
> browsers block the byte-range requests IGV needs over `file://`. So to see the
> genome browsers, serve the directory over HTTP:
>
> ```bash
> python -m http.server 8000
> # then open http://localhost:8000/clone-validation-report.html
> ```
>
> The tables and plots render fine if you just double-click the HTML; only the
> IGV panels need the HTTP server.

## Running via Nextflow

`main.nf` wraps the report builder so you don't have to install Quarto or the
Python stack yourself: it runs in a bare public container (`python:3.12-slim` by
default) and installs everything it needs **at runtime** (see `bin/run_report.sh`
— Quarto, pandas, numpy, plotly, biopython, pysam, jupyter, papermill). Only
Nextflow and a container engine (Docker) are required on the host.

```bash
nextflow run main.nf --outputs ./output --outdir results
```

The rendered `clone-validation-report.html`, the standalone `clone-validation-igv.html`,
and the `_assets/` folder are published to **`--outdir`** (`results/` by default).
Serve that directory over HTTP to view the IGV embeds:

```bash
python -m http.server 8000 --directory results
# then open http://localhost:8000/clone-validation-report.html
```

Parameters (defaults in `nextflow.config`, `params` scope):

| Parameter | Default | Purpose |
|-----------|---------|---------|
| `--outputs` | _(required)_ | Folder of wf-clone-validation outputs to summarise. |
| `--outdir` | `results` | Where the report is published. |
| `--sample_sheet` | _none_ | `sample_sheet.csv`; resolves per-sample `full_reference` for the reference IGV view. |
| `--reference_fasta` | _none_ | Full reference FASTA (path) for the reference IGV view. |
| `--title` | `Clone Validation Run` | Report title. |
| `--base_url` | _(blank)_ | Base URL hosting IGV assets; blank = relative paths. |
| `--expected_identity` | `99` | Identity threshold shown in the header. |
| `--expected_coverage` | `95` | Coverage threshold shown in the header. |
| `--container` | `python:3.12-slim` | Public image the builder runs in. |
| `--quarto_version` | `1.6.40` | Quarto version installed at runtime (falls back to the latest release if unavailable for the architecture). |

`run --help` prints the same list. The container needs network access to fetch
Quarto and the Python packages at runtime.

## Hosting the BAMs elsewhere (`--base-url`)

The BAM/FASTA files can be large or already live on S3/CloudFront. Use
`--base-url` to point IGV at a hosted location instead of relative paths:

```bash
./render_report.py ./output \
    --title "Batch 7" \
    --base-url https://dxxxx.cloudfront.net/batch7
```

Behavior:

- **blank (default)** → all IGV assets are referenced by **relative path**
  (`_assets/igv/...`); serve the report dir over HTTP as above.
- **set** → every IGV asset is referenced as `<base-url>/<filename>`. The files
  are stored **flat** in `_assets/igv/` (alias-prefixed, so names are unique), so
  sync that folder's contents to the base-URL location:

  ```bash
  aws s3 sync _assets/igv s3://your-bucket/batch7/
  ```

  With a base URL set, the HTML is self-contained and portable — it can be
  opened from anywhere. The host must send CORS headers and honor HTTP
  byte-range requests (CloudFront/S3 do by default).

## All options

```text
./render_report.py OUTPUTS_DIR [options]

  OUTPUTS_DIR              Folder containing the wf-clone-validation outputs.
  --base-url URL           Base URL for IGV assets. Blank = relative paths.
  --title STR              Report title.
  --reference-fasta P|URL  Full reference for the "aligned to reference" IGV
                           view (path or URL).
  --sample-sheet PATH      sample_sheet.csv; resolves per-sample full_reference.
  --expected-identity N    Identity threshold shown in the header (default 99).
  --expected-coverage N    Coverage threshold shown in the header (default 95).
  --no-igv                 Disable the IGV section.
  -o, --output NAME        Output HTML filename (default
                           clone-validation-report.html).
```

## IGV views, briefly

The report embeds a **single** IGV.js browser shared across all samples, driven
by a sample/view dropdown (plus Prev/Next). Selecting an entry tears down the
current browser and rebuilds it in place, so only one IGV instance is ever alive
— the page stays responsive whether the run has 4 samples or 400. A **Full
window** link opens the current view in a dedicated full-viewport page in a new
tab (a standalone `clone-validation-igv.html` written next to the report); it has
its own sample/view dropdown and mirrors the view/locus in its URL, so it is
shareable too. Per sample there are up to two views, kept in coherent coordinate
systems:

1. **Assembly + annotations (+ reads)** — the polished assembly (derived from
   `*.final.fastq`) as the genome, with `*.annotations.bed` as a feature track.
   Always available. If a `{alias}.reads.bam` (+ `.bai`) is present, the
   sequencing reads aligned to that assembly are added as a coverage/pileup
   track in the same coordinates — handy for spotting low-coverage regions or
   heterogeneity. The pipeline does not emit this file; generate it by aligning
   the sample's reads to its final assembly, e.g.:

   ```bash
   minimap2 -ax map-ont {alias}.assembly.fasta reads.fastq.gz \
     | samtools sort -o {alias}.reads.bam -
   samtools index {alias}.reads.bam
   ```

   (`{alias}.assembly.fasta` must be the same sequence the report uses — the one
   record in `{alias}.final.fastq`, with the contig named `{alias}`.)
2. **Aligned to reference** — only when a reference is resolvable (via
   `--reference-fasta` or the sample sheet's `full_reference`). Uses the
   reference as the genome and `*.bam` as the alignment track (the assembly
   aligned to the reference, as the pipeline emits it).

The selected sample, view, and locus are mirrored into the URL query string
(`cv_sample`, `cv_view`, `cv_locus`), debounced on pan/zoom. Copy the URL to
share or bookmark a specific sample at a specific position; reopening it restores
that state. The sample is matched by name, so shared links keep working across
re-renders.

## Rendering without the wrapper

The wrapper just calls Quarto; you can render directly if you prefer:

```bash
quarto render clone-validation-report.qmd \
    --to html \
    --execute-params params.yml
```

where `params.yml` (YAML or JSON) sets any of `out_dir`, `run_title`,
`igv_base_url`, `reference_fasta`, `sample_sheet`, `expected_identity`,
`expected_coverage`, `igv_enabled`. Note Quarto runs the document with the
`.qmd`'s directory as the working directory, so prefer an absolute `out_dir`
(the wrapper resolves this for you).
