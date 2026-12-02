#!/usr/bin/env bash
set -euo pipefail

# Stage a writable local HOMER wrapper directory pointing at a Nextflow-staged
# homer_dir (data/ + config.txt) so HOMER Perl scripts work without -v/-B bind
# mounts on local Docker, Singularity, HPC, and cloud executors.
#
# Usage:
#   setup_staged_homer.sh <staged_homer_dir> <target_dir>

if [[ $# -ne 2 ]]; then
    echo "Usage: setup_staged_homer.sh <staged_homer_dir> <target_dir>" >&2
    exit 1
fi

STAGED_HOMER="$(cd "$1" && pwd)"
TARGET_DIR="$2"
mkdir -p "${TARGET_DIR}/bin"
TARGET_ABS="$(cd "${TARGET_DIR}" && pwd)"

HOMER_SRC="/opt/conda/share/homer"
if [[ ! -d "${HOMER_SRC}/bin" ]]; then
    echo "ERROR: Expected HOMER installation at ${HOMER_SRC}/bin" >&2
    exit 1
fi

ln -sfn "${STAGED_HOMER}/data" "${TARGET_ABS}/data"
ln -sfn "${STAGED_HOMER}/config.txt" "${TARGET_ABS}/config.txt"

for sub in motifs cpp update; do
    if [[ -e "${HOMER_SRC}/${sub}" ]]; then
        ln -sfn "${HOMER_SRC}/${sub}" "${TARGET_ABS}/${sub}"
    fi
done

for f in "${HOMER_SRC}"/bin/*; do
    base="$(basename "$f")"
    case "${base}" in
        *.pl|*.pm)
            sed "s|${HOMER_SRC}|${TARGET_ABS}|g" "$f" > "${TARGET_ABS}/bin/${base}"
            chmod +x "${TARGET_ABS}/bin/${base}"
            ;;
        *)
            ln -sfn "$f" "${TARGET_ABS}/bin/${base}"
            ;;
    esac
done
