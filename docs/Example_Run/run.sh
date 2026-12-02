#!/usr/bin/env bash
set -euo pipefail

# Optional overrides via environment variables:
#   PIPELINE           Local path or GitHub repo (default: ../../Cut_And_Run_Analysis)
#   PIPELINE_REVISION  Git tag/branch/commit passed to Nextflow via -r (e.g., v0.1.0)
#   PROFILE            Nextflow profile(s) (default: docker,arm64)
#
# Examples:
#   ./run.sh
#   ./run.sh --no-resume
#   PIPELINE="DanHUMassMed/Cut_And_Run_Analysis" PIPELINE_REVISION="v0.1.0" ./run.sh
#   PIPELINE="DanHUMassMed/Cut_And_Run_Analysis" ./run.sh -r v0.1.0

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

PIPELINE="${PIPELINE:-../../Cut_And_Run_Analysis}"
PIPELINE_REVISION="${PIPELINE_REVISION:-}"
PROFILE="${PROFILE:-docker,arm64}"

email="$(sed -nE "s/^[[:space:]]*email[[:space:]]*=[[:space:]]*[\"']([^\"']+)[\"'].*/\1/p" config/experiment.config | head -n 1)"

CMD=(nextflow -c config/experiment.config run "${PIPELINE}" -profile "${PROFILE}")
if [[ -n "${PIPELINE_REVISION}" ]]; then
    CMD+=(-r "${PIPELINE_REVISION}")
fi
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
