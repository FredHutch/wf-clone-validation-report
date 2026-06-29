#!/usr/bin/env python3
"""
Headless renderer for the wf-clone-validation Quarto report.

Renders clone-validation-report.qmd to a single self-contained HTML file by
shelling out to `quarto render`. No interactive preview required.

Usage
-----
    ./render_report.py OUTPUTS_DIR [options]

    OUTPUTS_DIR   Path (relative is fine) to the folder containing the
                  wf-clone-validation outputs (sample_status.txt, *.final.fastq,
                  plannotate.json, ...).

Options
-------
    --base-url URL    Base URL where the IGV assets (BAM/FASTA/etc.) are hosted.
                      Leave unset/blank to use relative paths, in which case the
                      rendered report must be served over HTTP for the IGV embeds
                      to load (the tables/plots work when opened directly).
    --title STR       Report title.
    --reference-fasta PATH_OR_URL
                      Full plasmid reference for the second ("aligned to
                      reference") IGV view. Path or URL.
    --sample-sheet PATH
                      Run sample_sheet.csv; used to resolve per-sample
                      `full_reference` for the reference IGV view.
    --expected-identity N / --expected-coverage N
                      Thresholds shown in the report header.
    --no-igv          Disable the IGV section entirely.
    -o, --output NAME Output HTML filename (default: clone-validation-report.html).

Examples
--------
    ./render_report.py ./output
    ./render_report.py ../runs/batch7 --title "Batch 7" \
        --base-url https://dxxxx.cloudfront.net/batch7
"""

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
QMD = HERE / "clone-validation-report.qmd"


def main() -> int:
    ap = argparse.ArgumentParser(
        description="Render the wf-clone-validation Quarto report headless.",
        formatter_class=argparse.ArgumentDefaultsHelpFormatter,
    )
    ap.add_argument("outputs",
                    help="Relative or absolute path to the folder of "
                         "wf-clone-validation outputs.")
    ap.add_argument("--base-url", default="",
                    help="Base URL hosting the IGV assets. Blank = relative paths.")
    ap.add_argument("--title", default="Clone Validation Run")
    ap.add_argument("--reference-fasta", default="")
    ap.add_argument("--sample-sheet", default="")
    ap.add_argument("--expected-identity", type=float, default=99)
    ap.add_argument("--expected-coverage", type=float, default=95)
    ap.add_argument("--no-igv", action="store_true",
                    help="Disable the IGV browser section.")
    ap.add_argument("-o", "--output", default="clone-validation-report.html",
                    help="Output HTML filename (no directory component).")
    args = ap.parse_args()

    # --- sanity checks --------------------------------------------------------
    if shutil.which("quarto") is None:
        sys.exit("Error: `quarto` not found on PATH. Install from "
                 "https://quarto.org/docs/get-started/")
    if not QMD.exists():
        sys.exit(f"Error: report template not found next to script: {QMD}")

    # Resolve the outputs dir to an ABSOLUTE path. The user may pass a path
    # relative to their shell's CWD, but Quarto executes the document with the
    # .qmd's directory as the working dir, so a bare relative path would be
    # resolved against the wrong base. Absolutizing here makes it unambiguous.
    out_dir = Path(args.outputs).resolve()
    if not out_dir.is_dir():
        sys.exit(f"Error: outputs folder not found: {out_dir}")

    if os.sep in args.output or (os.altsep and os.altsep in args.output):
        sys.exit("Error: --output must be a filename only, not a path. "
                 "Quarto writes it next to the .qmd.")

    # --- build params (JSON is valid YAML, so this doubles as the params file) -
    params = {
        "out_dir": str(out_dir),
        "run_title": args.title,
        "igv_base_url": args.base_url,
        "reference_fasta": args.reference_fasta,
        "sample_sheet": args.sample_sheet,
        "expected_identity": args.expected_identity,
        "expected_coverage": args.expected_coverage,
        "igv_enabled": not args.no_igv,
    }

    tmp = tempfile.NamedTemporaryFile("w", suffix=".yml", delete=False)
    try:
        json.dump(params, tmp)
        tmp.close()
        cmd = ["quarto", "render", str(QMD),
               "--to", "html",
               "--output", args.output,
               "--execute-params", tmp.name]
        print("Running:", " ".join(cmd), flush=True)
        subprocess.run(cmd, check=True)
    except subprocess.CalledProcessError as e:
        return e.returncode
    finally:
        os.unlink(tmp.name)

    html = QMD.with_name(args.output)
    print(f"\nRendered: {html}")
    if not args.base_url:
        print("IGV uses relative paths — serve the report directory over HTTP "
              "to view the browser embeds, e.g.:")
        print(f"    (cd {QMD.parent} && python -m http.server 8000)")
        print(f"    then open http://localhost:8000/{args.output}")
    else:
        print("IGV assets point at your base URL; sync the contents of "
              f"{QMD.parent / '_assets' / 'igv'} to {args.base_url}")
        print("(ensure that host sends CORS + byte-range headers).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
