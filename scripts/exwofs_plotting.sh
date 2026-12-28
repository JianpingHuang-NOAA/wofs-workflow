#!/bin/bash

set -euo pipefail

echo "===== EXWOFS_PLOTTING START ====="
echo "Start: $(date -u)"

: "${HOMEwofs:?ERROR: HOMEwofs is required}"
: "${DATA:?ERROR: DATA is required}"
: "${PLOT_CYCLE:?ERROR: PLOT_CYCLE is required}"
: "${PLOT_CONFIG:?ERROR: PLOT_CONFIG is required}"
: "${PLOT_POSTPATH:?ERROR: PLOT_POSTPATH is required}"
: "${PLOT_IMAGE_DIR:?ERROR: PLOT_IMAGE_DIR is required}"
: "${POST_INSTALL:?ERROR: POST_INSTALL is required}"
: "${WOFS_PYTHON:?ERROR: WOFS_PYTHON is required}"
: "${PLOT_NPROC:?ERROR: PLOT_NPROC is required}"

if [[ ! "$PLOT_CYCLE" =~ ^[0-9]{10}(00|30)$ ]]; then
    echo "ERROR: Invalid plotting cycle: $PLOT_CYCLE" >&2
    exit 2
fi

if [[ ! "$PLOT_NPROC" =~ ^[1-9][0-9]*$ ]]; then
    echo "ERROR: Invalid PLOT_NPROC: $PLOT_NPROC" >&2
    exit 2
fi

if [[ -n "${SLURM_CPUS_PER_TASK:-}" ]] &&
   (( PLOT_NPROC > SLURM_CPUS_PER_TASK )); then
    echo "ERROR: Plot workers exceed allocated CPUs" >&2
    exit 2
fi

if [[ ! -s "$PLOT_CONFIG" ]]; then
    echo "ERROR: Missing runtime configuration: $PLOT_CONFIG" >&2
    exit 1
fi

if [[ ! -x "$WOFS_PYTHON" ]]; then
    echo "ERROR: Python is not executable: $WOFS_PYTHON" >&2
    exit 1
fi

if [[ ! -d "$POST_INSTALL/wofs" ]]; then
    echo "ERROR: Invalid POST installation: $POST_INSTALL" >&2
    exit 1
fi

if [[ ! -d "$DATA" ]]; then
    echo "ERROR: Missing DATA directory: $DATA" >&2
    exit 1
fi

export PYTHONPATH="$POST_INSTALL"
export MPLBACKEND=Agg
export PYTHONNOUSERSITE=1
export PYTHONUNBUFFERED=1

export TZ=UTC

export OMP_NUM_THREADS=1
export OPENBLAS_NUM_THREADS=1
export MKL_NUM_THREADS=1
export NUMEXPR_NUM_THREADS=1

export PLOT_HHMM="${PLOT_CYCLE:8:4}"

mkdir -p "$PLOT_IMAGE_DIR/$PLOT_HHMM"

DRIVER_RECEIPT="$DATA/plotting_driver_complete.txt"

# Remove any stale driver completion marker.
rm -f "$DRIVER_RECEIPT"

echo "===== PLOTTING RUNTIME SETTINGS ====="

echo "Cycle: $PLOT_CYCLE"
echo "Initialization: $PLOT_HHMM"
echo "Python: $WOFS_PYTHON"
echo "POST_INSTALL: $POST_INSTALL"
echo "Configuration: $PLOT_CONFIG"
echo "POST working directory: $PLOT_POSTPATH"
echo "Image directory: $PLOT_IMAGE_DIR"
echo "Workers: $PLOT_NPROC"

"$WOFS_PYTHON" --version

cd "$POST_INSTALL"

echo "===== EXECUTE NATIVE WOFS PLOTTING ====="

"$WOFS_PYTHON" -m wofs.scripts.run_post \
    "$PLOT_CONFIG" \
    --init "$PLOT_HHMM" \
    --steps plots \
    --nproc "$PLOT_NPROC" \
    --ninit 1

echo "===== NATIVE PLOTTING DRIVER COMPLETED ====="

PNG_COUNT=$(find "$PLOT_IMAGE_DIR/$PLOT_HHMM" \
    -type f -name '*.png' -printf '.' | wc -c)

DOMAIN_COUNT=$(find "$PLOT_IMAGE_DIR" \
    -maxdepth 1 -type f -name '*.png' -printf '.' | wc -c)

echo "Cycle PNG count: $PNG_COUNT"
echo "Domain PNG count: $DOMAIN_COUNT"

if (( PNG_COUNT == 0 )); then
    echo "ERROR: No cycle PNG files generated" >&2
    exit 1
fi

{
    echo "status=PASS"
    echo "cycle=$PLOT_CYCLE"
    echo "job_id=${SLURM_JOB_ID:-interactive}"
    echo "cycle_png_count=$PNG_COUNT"
    echo "domain_png_count=$DOMAIN_COUNT"
    echo "completed_at=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
} > "${DRIVER_RECEIPT}.tmp"

mv -f "${DRIVER_RECEIPT}.tmp" "$DRIVER_RECEIPT"

echo "Driver receipt: $DRIVER_RECEIPT"

echo "End: $(date -u)"
echo "EXWOFS_PLOTTING_COMPLETE"
