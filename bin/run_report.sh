#!/usr/bin/env bash
# Install the report builder's dependencies into the (otherwise bare) container
# at runtime, then render the report. Kept as a standalone script so main.nf does
# not have to embed (and escape) a large shell block.
#
# Args:  $1 = wf-clone-validation outputs dir
#        $2 = sample sheet (or the NO_SAMPLE_SHEET stub)
#        $3 = reference FASTA (or the NO_REFERENCE stub)
# Env:   QUARTO_VERSION, REPORT_TITLE, EXPECTED_IDENTITY, EXPECTED_COVERAGE, BASE_URL
set -euo pipefail

OUTPUTS="$1"
SAMPLE_SHEET="${2:-}"
REFERENCE="${3:-}"

export DEBIAN_FRONTEND=noninteractive
export HOME="$PWD"                 # quarto/jupyter need a writable HOME
export XDG_CACHE_HOME="$PWD/.cache"

# Nextflow stages inputs as symlinks. render_report.py uses Path(__file__).resolve()
# and Quarto writes its output next to the .qmd, so if these remain symlinks the
# report lands next to the *original* sources instead of in this task dir.
# Dereference them into real local files first.
for f in render_report.py clone-validation-report.qmd; do
    if [ -L "$f" ]; then cp -L "$f" "$f.real" && mv -f "$f.real" "$f"; fi
done

echo ">> installing system + python dependencies" >&2
apt-get update -qq
apt-get install -y -qq --no-install-recommends curl ca-certificates >/dev/null

pip install --no-cache-dir --quiet \
    pandas numpy plotly biopython pysam \
    jupyter nbclient nbformat ipykernel papermill

# Quarto's jupyter engine resolves "jupyter: python3" against a registered kernel.
python3 -m ipykernel install --user --name python3 --display-name "Python 3" \
    >/dev/null 2>&1 || true

echo ">> installing quarto" >&2
arch="$(dpkg --print-architecture)"             # amd64 | arm64
qv="${QUARTO_VERSION:-1.6.40}"
deb_url="https://github.com/quarto-dev/quarto-cli/releases/download/v${qv}/quarto-${qv}-linux-${arch}.deb"
if ! curl -fsSL -o /tmp/quarto.deb "$deb_url"; then
    echo ">> quarto ${qv} not available for ${arch}; using latest release" >&2
    qv="$(curl -fsSL https://api.github.com/repos/quarto-dev/quarto-cli/releases/latest \
          | grep '"tag_name"' | head -1 | cut -d'"' -f4 | sed 's/^v//')"
    curl -fsSL -o /tmp/quarto.deb \
        "https://github.com/quarto-dev/quarto-cli/releases/download/v${qv}/quarto-${qv}-linux-${arch}.deb"
fi
apt-get install -y -qq /tmp/quarto.deb >/dev/null

export QUARTO_PYTHON="$(command -v python3)"

# --- assemble render arguments --------------------------------------------------
args=( "$OUTPUTS" )
args+=( --title "${REPORT_TITLE:-Clone Validation Run}" )
args+=( --expected-identity "${EXPECTED_IDENTITY:-99}" )
args+=( --expected-coverage "${EXPECTED_COVERAGE:-95}" )
if [ -n "$SAMPLE_SHEET" ] && [ "$(basename "$SAMPLE_SHEET")" != "NO_SAMPLE_SHEET" ]; then
    args+=( --sample-sheet "$SAMPLE_SHEET" )
fi
if [ -n "$REFERENCE" ] && [ "$(basename "$REFERENCE")" != "NO_REFERENCE" ]; then
    args+=( --reference-fasta "$REFERENCE" )
fi
if [ -n "${BASE_URL:-}" ]; then
    args+=( --base-url "$BASE_URL" )
fi

echo ">> rendering: render_report.py ${args[*]}" >&2
python3 render_report.py "${args[@]}"
