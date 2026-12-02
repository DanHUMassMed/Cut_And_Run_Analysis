#!/usr/bin/env bash
set -euo pipefail

RESUME_ARGS=("-resume")
if [[ $# -gt 0 ]]; then
    if [[ "$1" == "false" || "$1" == "--no-resume" ]]; then
        RESUME_ARGS=()
        shift
    elif [[ "$1" == "true" || "$1" == "--resume" ]]; then
        RESUME_ARGS=("-resume")
        shift
    fi
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "${SCRIPT_DIR}"

email="$(sed -nE "s/^[[:space:]]*email[[:space:]]*=[[:space:]]*[\"']([^\"']+)[\"'].*/\1/p" config/experiment.config | head -n 1)"

CMD=(nextflow -c config/experiment.config run ../../Cut_And_Run_Analysis -profile docker,arm64)
if [[ ${#RESUME_ARGS[@]} -gt 0 ]]; then
    CMD+=("${RESUME_ARGS[@]}")
fi
if [[ -n "${email}" ]]; then
    CMD+=(-N "${email}")
fi
if [[ $# -gt 0 ]]; then
    CMD+=("$@")
fi

"${CMD[@]}"
